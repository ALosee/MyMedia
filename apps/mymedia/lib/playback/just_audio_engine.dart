import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart' as background;
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import '../domain/media.dart';
import '../domain/playback.dart';

class JustAudioEngine implements AudioEngine {
  final StreamController<AudioEngineState> _controller =
      StreamController<AudioEngineState>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  AudioPlayer? _player;
  Future<void>? _initializing;
  AudioEngineState _state = const AudioEngineState();

  @override
  Stream<AudioEngineState> get state => _controller.stream;

  Future<AudioPlayer> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;
    await (_initializing ??= _initialize());
    return _player!;
  }

  Future<void> _initialize() async {
    if (Platform.isWindows || Platform.isLinux) {
      JustAudioMediaKit.ensureInitialized();
    }

    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
      } catch (error) {
        debugPrint('AudioSession configure failed: $error');
      }
    }

    final player = AudioPlayer();
    _player = player;

    _subscriptions.add(
      player.playerStateStream.listen((playerState) {
        final processing = switch (playerState.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        };
        _emit(
          _state.copyWith(
            processingState: processing,
            playing: playerState.playing,
          ),
        );
      }),
    );

    _subscriptions.add(
      player.positionStream.listen((position) {
        _emit(_state.copyWith(position: position));
      }),
    );

    _subscriptions.add(
      player.durationStream.listen((duration) {
        if (duration != null) {
          _emit(_state.copyWith(duration: duration));
        }
      }),
    );

    _subscriptions.add(
      player.bufferedPositionStream.listen((buffered) {
        _emit(_state.copyWith(bufferedPosition: buffered));
      }),
    );

    _subscriptions.add(
      player.playbackEventStream.listen(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          _emit(
            _state.copyWith(
              processingState: AudioProcessingState.error,
              playing: false,
              error: error.toString(),
            ),
          );
        },
      ),
    );
  }

  @override
  Future<void> load(
    StreamInfo stream, {
    Duration? startAt,
    PlaybackMetadata? metadata,
  }) async {
    final player = await _ensurePlayer();
    _emit(
      AudioEngineState(
        processingState: AudioProcessingState.loading,
        duration: null,
        position: startAt ?? Duration.zero,
      ),
    );

    try {
      await player.setAudioSource(
        _sourceFor(stream, metadata),
        initialPosition: startAt,
        preload: true,
      );
      _emit(
        _state.copyWith(
          processingState: AudioProcessingState.ready,
          duration: player.duration,
          position: player.position,
          error: null,
        ),
      );
    } catch (error) {
      _emit(
        AudioEngineState(
          processingState: AudioProcessingState.error,
          error: error.toString(),
        ),
      );
      rethrow;
    }
  }

  AudioSource _sourceFor(StreamInfo stream, PlaybackMetadata? metadata) {
    final tag = metadata == null
        ? null
        : background.MediaItem(
            id: metadata.id,
            title: metadata.title,
            artist: metadata.artist,
            album: metadata.album,
            artUri: metadata.artUri,
          );

    if (stream.isLocalFile) {
      return AudioSource.file(stream.uri.toFilePath(), tag: tag);
    }
    return AudioSource.uri(
      stream.uri,
      headers: stream.headers.isEmpty ? null : stream.headers,
      tag: tag,
    );
  }

  @override
  Future<void> play() async {
    final player = await _ensurePlayer();
    unawaited(player.play());
  }

  @override
  Future<void> pause() async {
    final player = await _ensurePlayer();
    await player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    final player = await _ensurePlayer();
    await player.seek(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    final player = await _ensurePlayer();
    await player.setVolume(volume);
  }

  @override
  Future<void> setSpeed(double speed) async {
    final player = await _ensurePlayer();
    await player.setSpeed(speed);
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _player?.dispose();
    await _controller.close();
  }

  void _emit(AudioEngineState next) {
    _state = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }
}
