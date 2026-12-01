import 'dart:io';

import 'package:audio_service/audio_service.dart' as service;
import 'package:flutter/foundation.dart';

import '../domain/playback.dart';

/// Commands the operating system's media session can send to the app:
/// Android notification buttons, lock screen controls, media keys and the
/// macOS Now Playing widget.
abstract interface class MediaCommandTarget {
  Future<void> mediaPlay();

  Future<void> mediaPause();

  Future<void> mediaNext();

  Future<void> mediaPrevious();

  Future<void> mediaSeek(Duration position);

  Future<void> mediaStop();
}

/// Publishes "now playing" metadata and play state to the OS, and forwards
/// the OS controls back to the app.
abstract class MediaSession {
  void attach(MediaCommandTarget? target);

  void startTrack(PlaybackMetadata metadata);

  void updateDuration(Duration? duration);

  void updatePlayback(AudioEngineState state);

  Future<void> stop();

  Future<void> dispose();
}

/// Creates the session for the current platform.
///
/// Android, iOS and macOS go through `audio_service` (which implements the
/// Android notification, lock screen and the macOS Now Playing widget);
/// Windows/Linux have no integration yet.
Future<MediaSession> createMediaSession() async {
  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    try {
      final handler = await service.AudioService.init(
        builder: MediaSessionHandler.new,
        config: service.AudioServiceConfig(
          androidNotificationChannelId: 'com.mymedia.audio',
          androidNotificationChannelName: 'MyMedia 播放',
          androidNotificationChannelDescription: '音乐播放控制',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
      return AudioServiceMediaSession(handler);
    } catch (error) {
      debugPrint('Media session init failed: $error');
    }
  }

  return const NoopMediaSession();
}

class NoopMediaSession implements MediaSession {
  const NoopMediaSession();

  @override
  void attach(MediaCommandTarget? target) {}

  @override
  void startTrack(PlaybackMetadata metadata) {}

  @override
  void updateDuration(Duration? duration) {}

  @override
  void updatePlayback(AudioEngineState state) {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

/// Android / iOS media session backed by `audio_service`.
class AudioServiceMediaSession implements MediaSession {
  AudioServiceMediaSession(this._handler);

  final MediaSessionHandler _handler;

  @override
  void attach(MediaCommandTarget? target) => _handler.target = target;

  @override
  void startTrack(PlaybackMetadata metadata) => _handler.startTrack(metadata);

  @override
  void updateDuration(Duration? duration) =>
      _handler.updateDuration(duration);

  @override
  void updatePlayback(AudioEngineState state) =>
      _handler.updatePlayback(state);

  @override
  Future<void> stop() => _handler.stop();

  @override
  Future<void> dispose() async {
    _handler.target = null;
  }
}

/// The audio handler audio_service talks to. It keeps one media item and
/// always exposes previous / play-pause / next controls; the app decides what
/// those buttons mean (shuffle, repeat, restart when near the track start).
class MediaSessionHandler extends service.BaseAudioHandler {
  MediaCommandTarget? target;

  service.MediaItem? _current;

  void startTrack(PlaybackMetadata metadata) {
    _current = service.MediaItem(
      id: metadata.id,
      title: metadata.title,
      artist: metadata.artist,
      album: metadata.album,
      artUri: metadata.artUri,
    );
    mediaItem.add(_current);
  }

  void updateDuration(Duration? duration) {
    final item = _current;
    if (item == null || item.duration == duration) return;
    _current = item.copyWith(duration: duration);
    mediaItem.add(_current);
  }

  void updatePlayback(AudioEngineState state) {
    if (_current == null) return;

    final processingState = switch (state.processingState) {
      AudioProcessingState.idle => service.AudioProcessingState.idle,
      AudioProcessingState.loading => service.AudioProcessingState.loading,
      AudioProcessingState.buffering => service.AudioProcessingState.buffering,
      AudioProcessingState.ready => service.AudioProcessingState.ready,
      AudioProcessingState.completed => service.AudioProcessingState.completed,
      AudioProcessingState.error => service.AudioProcessingState.error,
    };

    playbackState.add(
      service.PlaybackState(
        controls: [
          service.MediaControl.skipToPrevious,
          state.playing ? service.MediaControl.pause : service.MediaControl.play,
          service.MediaControl.skipToNext,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {service.MediaAction.seek},
        processingState: processingState,
        playing: state.playing,
        updatePosition: state.position,
        bufferedPosition: state.bufferedPosition,
      ),
    );
  }

  @override
  Future<void> play() async => target?.mediaPlay();

  @override
  Future<void> pause() async => target?.mediaPause();

  @override
  Future<void> skipToNext() async => target?.mediaNext();

  @override
  Future<void> skipToPrevious() async => target?.mediaPrevious();

  @override
  Future<void> seek(Duration position) async => target?.mediaSeek(position);

  @override
  Future<void> stop() async {
    await target?.mediaStop();
    // The item is kept so pressing play in the app brings the notification
    // back without reloading the track.
    await super.stop();
  }
}
