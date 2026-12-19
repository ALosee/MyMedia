import 'package:flutter/widgets.dart';

import '../domain/media.dart';

enum VideoProcessingState { idle, loading, buffering, ready, completed, error }

/// A selectable audio or subtitle track exposed by a [VideoEngine].
class VideoTrackInfo {
  const VideoTrackInfo({
    required this.id,
    this.title,
    this.language,
    this.codec,
    this.channels,
    this.isExternal = false,
    this.bitrate,
    this.sampleRate,
    this.fps,
    this.width,
    this.height,
    this.decoder,
    this.isDefault,
  });

  final String id;
  final String? title;
  final String? language;
  final String? codec;
  final int? channels;
  final bool isExternal;
  final int? bitrate;
  final int? sampleRate;
  final double? fps;
  final int? width;
  final int? height;
  final String? decoder;
  final bool? isDefault;

  String get label {
    final name = title?.trim();
    if (name != null && name.isNotEmpty) return name;
    final lang = language?.trim();
    if (lang != null && lang.isNotEmpty) return lang;
    if (isExternal) return '外挂字幕';
    final parts = <String>[
      if (codec != null && codec!.isNotEmpty) codec!,
      if (channels != null) '${channels}ch',
    ];
    return parts.isEmpty ? '轨道 $id' : parts.join(' · ');
  }
}

class VideoEngineState {
  const VideoEngineState({
    this.processingState = VideoProcessingState.idle,
    this.playing = false,
    this.position = Duration.zero,
    this.duration,
    this.buffered = Duration.zero,
    this.volume = 1,
    this.speed = 1,
    this.width,
    this.height,
    this.pixelFormat,
    this.hwPixelFormat,
    this.videoAspect,
    this.videoRotation,
    this.videoTracks = const [],
    this.videoTrack,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.audioTrack,
    this.subtitleTrack,
    this.audioFormat,
    this.audioSampleRate,
    this.audioChannels,
    this.audioChannelLayout,
    this.audioBitrate,
    this.audioDevice,
    this.error,
  });

  final VideoProcessingState processingState;
  final bool playing;
  final Duration position;
  final Duration? duration;
  final Duration buffered;
  final double volume;
  final double speed;
  final int? width;
  final int? height;
  final String? pixelFormat;
  final String? hwPixelFormat;
  final double? videoAspect;
  final int? videoRotation;
  final List<VideoTrackInfo> videoTracks;
  final VideoTrackInfo? videoTrack;
  final List<VideoTrackInfo> audioTracks;
  final List<VideoTrackInfo> subtitleTracks;
  final VideoTrackInfo? audioTrack;
  final VideoTrackInfo? subtitleTrack;
  final String? audioFormat;
  final int? audioSampleRate;
  final int? audioChannels;
  final String? audioChannelLayout;
  final double? audioBitrate;
  final String? audioDevice;
  final String? error;

  bool get isLoading =>
      processingState == VideoProcessingState.loading ||
      processingState == VideoProcessingState.buffering;

  bool get isComplete => processingState == VideoProcessingState.completed;

  double get progress {
    final total = duration?.inMilliseconds ?? 0;
    if (total <= 0) return 0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }
}

/// Creates a fresh engine for one video session. [hwdec] is a libmpv value
/// (`auto`, `auto-safe`, `no`, ...); null keeps the platform default.
typedef VideoEngineFactory = VideoEngine Function({String? hwdec});

/// Video playback abstraction. UI must never import media_kit directly.
abstract class VideoEngine {
  Stream<VideoEngineState> get state;

  VideoEngineState get current;

  /// Builds the video output surface. The engine owns the underlying
  /// controller; callers can rebuild this widget freely.
  Widget buildSurface();

  Future<void> load(StreamInfo stream, {Duration? startAt});

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  Future<void> setVolume(double volume);

  Future<void> setSpeed(double speed);

  Future<void> setAudioTrack(String id);

  Future<void> setSubtitleTrack(String? id);

  Future<void> dispose();
}
