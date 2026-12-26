import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../domain/media.dart';
import 'video_engine.dart';

/// Bundled CJK fallback font for Android. libass on Android cannot reach the
/// system font provider, so fontconfig only sees what ships in `flutter_assets`.
const _androidSubtitleFont = 'assets/fonts/NotoSansSC-Regular.ttf';
const _androidSubtitleFontName = 'Noto Sans SC';

/// Codecs allowed to use MediaCodec hardware decoding on Android.
///
/// media_kit's Android controller configures libmpv with
/// `hwdec=auto-safe` and `hwdec-codecs=h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1`,
/// which ends up in mpv's `mediacodec-copy` path (MediaCodec ByteBuffer
/// copy-back). mpv's copy-back only understands 8-bit NV12 output; Qualcomm
/// decoders hand back 10-bit (TP10) buffers for 10-bit HEVC/VP9/AV1, which mpv
/// then reads as 8-bit and renders as green garbage. Restricting hardware
/// decoding to 8-bit-only codecs keeps 10-bit videos on the software decoder.
/// Verified on Xiaomi 2509FPN0BC: 10-bit HEVC 1920x800 plays correctly with
/// `hwdec=no` (pixel format yuv420p10) and is garbled with `mediacodec-copy`
/// (reported as nv12).
const _androidHwdecCodecs = 'h264,mpeg4,mpeg2video,vp8';

/// media_kit (libmpv) backed video engine.
///
/// Subtitles are rendered by libmpv/libass (on the video surface) so ASS/SSA
/// styling, positioning and embedded fonts are preserved.
///
/// This is deliberately isolated from the UI: the P0 screen only sees
/// [VideoEngine] / [VideoEngineState] and never imports media_kit.
class MediaKitVideoEngine implements VideoEngine {
  MediaKitVideoEngine({int bufferSize = 64 * 1024 * 1024, String? hwdec})
    : _player = Player(
        configuration: PlayerConfiguration(
          bufferSize: bufferSize,
          libass: true,
          libassAndroidFont: _androidSubtitleFont,
          libassAndroidFontName: _androidSubtitleFontName,
        ),
      ) {
    _videoController = VideoController(
      _player,
      // null keeps media_kit's platform default: `auto` on macOS and
      // `auto-safe` on Android. Forcing `auto-safe` on macOS caused black
      // output with some VideoToolbox configurations.
      configuration: VideoControllerConfiguration(hwdec: hwdec),
    );
    if (Platform.isAndroid) {
      unawaited(_limitAndroidHwdecCodecs());
    }
    _listen();
  }

  /// Overrides media_kit's Android `hwdec-codecs` default with
  /// [_androidHwdecCodecs]. [NativePlayer.setProperty] waits for the video
  /// controller to finish its own `setProperties` call, so this runs after
  /// media_kit has applied its defaults.
  Future<void> _limitAndroidHwdecCodecs() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('hwdec-codecs', _androidHwdecCodecs);
    } catch (error) {
      debugPrint('MediaKitVideoEngine: hwdec-codecs override failed: $error');
    }
  }

  final Player _player;
  late final VideoController _videoController;
  final StreamController<VideoEngineState> _controller =
      StreamController<VideoEngineState>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, AudioTrack> _audioById = {};
  final Map<String, SubtitleTrack> _subtitleById = {};
  bool _disposed = false;

  VideoEngineState _state = const VideoEngineState();

  bool _playing = false;
  bool _loading = false;
  bool _loaded = false;
  bool _buffering = false;
  bool _completed = false;
  Duration _position = Duration.zero;
  Duration? _duration;
  Duration _buffered = Duration.zero;
  double _volume = 1;
  double _speed = 1;
  int? _width;
  int? _height;
  String? _pixelFormat;
  String? _hwPixelFormat;
  double? _videoAspect;
  int? _videoRotation;
  List<VideoTrackInfo> _videoTracks = const [];
  VideoTrackInfo? _videoTrack;
  List<VideoTrackInfo> _audioTracks = const [];
  List<VideoTrackInfo> _subtitleTracks = const [];
  VideoTrackInfo? _audioTrack;
  VideoTrackInfo? _subtitleTrack;
  String? _audioFormat;
  int? _audioSampleRate;
  int? _audioChannels;
  String? _audioChannelLayout;
  double? _audioBitrate;
  String? _audioDevice;
  String? _error;

  @override
  Stream<VideoEngineState> get state => _controller.stream;

  @override
  VideoEngineState get current => _state;

  @override
  Widget buildSurface() {
    return Video(
      controller: _videoController,
      controls: NoVideoControls,
      fit: BoxFit.contain,
      wakelock: true,
      pauseUponEnteringBackgroundMode: true,
      resumeUponEnteringForegroundMode: false,
    );
  }

  @override
  Future<void> load(StreamInfo stream, {Duration? startAt}) async {
    _loading = true;
    _loaded = false;
    _buffering = false;
    _completed = false;
    _playing = false;
    _duration = null;
    _position = startAt ?? Duration.zero;
    _width = null;
    _height = null;
    _pixelFormat = null;
    _hwPixelFormat = null;
    _videoAspect = null;
    _videoRotation = null;
    _videoTracks = const [];
    _videoTrack = null;
    _audioTracks = const [];
    _subtitleTracks = const [];
    _audioTrack = null;
    _subtitleTrack = null;
    _audioFormat = null;
    _audioSampleRate = null;
    _audioChannels = null;
    _audioChannelLayout = null;
    _audioBitrate = null;
    _audioById.clear();
    _subtitleById.clear();
    _error = null;
    _publish();

    try {
      await _player.open(
        Media(
          stream.uri.toString(),
          httpHeaders: stream.headers.isEmpty ? null : stream.headers,
          // Apply the resume position as libmpv's file-local `start` option
          // inside media_kit's on_load hook. Calling seek() right after open()
          // races with file loading and libmpv ends up starting from zero.
          start: startAt != null && startAt > Duration.zero ? startAt : null,
        ),
        play: false,
      );
      _loading = false;
      _loaded = true;
      if (_player.state.duration > Duration.zero) {
        _duration = _player.state.duration;
      }
      _publish();
    } catch (error) {
      _loading = false;
      _loaded = false;
      _error = error.toString();
      _publish();
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    _completed = false;
    await _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) {
    final clamped = volume.clamp(0.0, 1.0);
    _volume = clamped;
    _publish();
    // libmpv uses 0..100 while the UI uses 0..1.
    return _player.setVolume(clamped * 100);
  }

  @override
  Future<void> setSpeed(double speed) {
    _speed = speed;
    _publish();
    return _player.setRate(speed);
  }

  @override
  Future<void> setAudioTrack(String id) async {
    final track = switch (id) {
      'auto' => AudioTrack.auto(),
      'no' => AudioTrack.no(),
      _ => _audioById[id] ?? AudioTrack(id, null, null),
    };
    await _player.setAudioTrack(track);
  }

  @override
  Future<void> setSubtitleTrack(String? id) async {
    if (id == null || id == 'no') {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    final track = _subtitleById[id] ?? SubtitleTrack(id, null, null);
    await _player.setSubtitleTrack(track);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _player.dispose();
    await _controller.close();
  }

  void _listen() {
    _subscriptions.addAll([
      _player.stream.playing.listen((playing) {
        _playing = playing;
        _publish();
      }),
      _player.stream.completed.listen((completed) {
        _completed = completed;
        if (completed) _playing = false;
        _publish();
      }),
      _player.stream.position.listen((position) {
        _position = position;
        _publish();
      }),
      _player.stream.duration.listen((duration) {
        if (duration > Duration.zero) {
          _duration = duration;
          _publish();
        }
      }),
      _player.stream.buffer.listen((buffered) {
        _buffered = buffered;
        _publish();
      }),
      _player.stream.buffering.listen((buffering) {
        _buffering = buffering;
        _publish();
      }),
      _player.stream.volume.listen((volume) {
        _volume = (volume / 100).clamp(0.0, 1.0);
        _publish();
      }),
      _player.stream.rate.listen((rate) {
        _speed = rate;
        _publish();
      }),
      _player.stream.videoParams.listen((params) {
        _width = params.w;
        _height = params.h;
        _pixelFormat = params.pixelformat;
        _hwPixelFormat = params.hwPixelformat;
        _videoAspect = params.aspect;
        _videoRotation = params.rotate;
        _publish();
      }),
      _player.stream.audioParams.listen((params) {
        _audioFormat = params.format;
        _audioSampleRate = params.sampleRate;
        _audioChannels = params.channelCount;
        _audioChannelLayout = params.channels ?? params.hrChannels;
        _publish();
      }),
      _player.stream.audioBitrate.listen((bitrate) {
        _audioBitrate = bitrate;
        _publish();
      }),
      _player.stream.audioDevice.listen((device) {
        final description = device.description.trim();
        _audioDevice = description.isEmpty ? device.name : description;
        _publish();
      }),
      _player.stream.tracks.listen((tracks) {
        _audioById
          ..clear()
          ..addEntries(tracks.audio.map((track) => MapEntry(track.id, track)));
        _subtitleById
          ..clear()
          ..addEntries(
            tracks.subtitle.map((track) => MapEntry(track.id, track)),
          );
        _videoTracks = tracks.video.map(_videoInfo).toList(growable: false);
        _audioTracks = tracks.audio.map(_audioInfo).toList(growable: false);
        _subtitleTracks = tracks.subtitle
            .map(_subtitleInfo)
            .toList(growable: false);
        _publish();
      }),
      _player.stream.track.listen((track) {
        _videoTrack = _videoInfo(track.video);
        _audioTrack = _audioInfo(track.audio);
        _subtitleTrack = _subtitleInfo(track.subtitle);
        _publish();
      }),
      _player.stream.error.listen((error) {
        _error = error;
        _loading = false;
        _playing = false;
        _publish();
      }),
    ]);
  }

  VideoTrackInfo _videoInfo(VideoTrack track) {
    return VideoTrackInfo(
      id: track.id,
      title: switch (track.id) {
        'auto' => '自动',
        'no' => '关闭',
        _ => track.title,
      },
      language: track.language,
      codec: track.codec,
      fps: track.fps,
      bitrate: track.bitrate,
      width: track.w,
      height: track.h,
      decoder: track.decoder,
      isDefault: track.isDefault,
    );
  }

  VideoTrackInfo _audioInfo(AudioTrack track) {
    return VideoTrackInfo(
      id: track.id,
      title: switch (track.id) {
        'auto' => '自动',
        'no' => '关闭',
        _ => track.title,
      },
      language: track.language,
      codec: track.codec,
      channels: track.channelscount ?? track.audiochannels,
      bitrate: track.bitrate,
      sampleRate: track.samplerate,
      decoder: track.decoder,
      isDefault: track.isDefault,
    );
  }

  VideoTrackInfo _subtitleInfo(SubtitleTrack track) {
    return VideoTrackInfo(
      id: track.id,
      title: switch (track.id) {
        'auto' => '自动',
        'no' => '关闭',
        _ => track.title,
      },
      language: track.language,
      codec: track.codec,
      isExternal: track.uri || track.data,
      decoder: track.decoder,
      isDefault: track.isDefault,
    );
  }

  void _publish() {
    _state = VideoEngineState(
      processingState: _processingState,
      playing: _playing,
      position: _position,
      duration: _duration,
      buffered: _buffered,
      volume: _volume,
      speed: _speed,
      width: _width,
      height: _height,
      pixelFormat: _pixelFormat,
      hwPixelFormat: _hwPixelFormat,
      videoAspect: _videoAspect,
      videoRotation: _videoRotation,
      videoTracks: _videoTracks,
      videoTrack: _videoTrack,
      audioTracks: _audioTracks,
      subtitleTracks: _subtitleTracks,
      audioTrack: _audioTrack,
      subtitleTrack: _subtitleTrack,
      audioFormat: _audioFormat,
      audioSampleRate: _audioSampleRate,
      audioChannels: _audioChannels,
      audioChannelLayout: _audioChannelLayout,
      audioBitrate: _audioBitrate,
      audioDevice: _audioDevice,
      error: _error,
    );
    if (!_controller.isClosed) {
      _controller.add(_state);
    }
  }

  VideoProcessingState get _processingState {
    if (_error != null) return VideoProcessingState.error;
    if (_completed) return VideoProcessingState.completed;
    if (_loading) return VideoProcessingState.loading;
    if (_buffering) return VideoProcessingState.buffering;
    if (_loaded) return VideoProcessingState.ready;
    return VideoProcessingState.idle;
  }
}
