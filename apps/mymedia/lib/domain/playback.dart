import 'media.dart';
import 'track.dart';

enum AudioProcessingState { idle, loading, buffering, ready, completed, error }

enum RepeatMode { off, all, one }

class PlaybackMetadata {
  const PlaybackMetadata({
    required this.id,
    required this.title,
    this.artist,
    this.album,
    this.artUri,
  });

  final String id;
  final String title;
  final String? artist;
  final String? album;
  final Uri? artUri;
}

class AudioEngineState {
  const AudioEngineState({
    this.processingState = AudioProcessingState.idle,
    this.playing = false,
    this.position = Duration.zero,
    this.duration,
    this.bufferedPosition = Duration.zero,
    this.error,
  });

  final AudioProcessingState processingState;
  final bool playing;
  final Duration position;
  final Duration? duration;
  final Duration bufferedPosition;
  final String? error;

  bool get isLoading =>
      processingState == AudioProcessingState.loading ||
      processingState == AudioProcessingState.buffering;

  bool get isComplete => processingState == AudioProcessingState.completed;

  AudioEngineState copyWith({
    AudioProcessingState? processingState,
    bool? playing,
    Duration? position,
    Duration? duration,
    Duration? bufferedPosition,
    Object? error = _noError,
  }) {
    return AudioEngineState(
      processingState: processingState ?? this.processingState,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      error: identical(error, _noError) ? this.error : error as String?,
    );
  }
}

/// The UI only talks to this interface, never to just_audio directly.
abstract class AudioEngine {
  Stream<AudioEngineState> get state;

  Future<void> load(
    StreamInfo stream, {
    Duration? startAt,
    PlaybackMetadata? metadata,
  });

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  Future<void> setVolume(double volume);

  Future<void> setSpeed(double speed);

  Future<void> dispose();
}

const _noError = Object();

class PlayerViewState {
  const PlayerViewState({
    this.queue = const [],
    this.index = -1,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration,
    this.bufferedPosition = Duration.zero,
    this.volume = 1,
    this.shuffle = false,
    this.repeatMode = RepeatMode.off,
    this.isLoading = false,
    this.error,
  });

  final List<Track> queue;
  final int index;
  final bool isPlaying;
  final Duration position;
  final Duration? duration;
  final Duration bufferedPosition;
  final double volume;
  final bool shuffle;
  final RepeatMode repeatMode;
  final bool isLoading;
  final String? error;

  Track? get currentTrack =>
      index >= 0 && index < queue.length ? queue[index] : null;

  bool get hasTrack => currentTrack != null;

  double get progress {
    final total = duration?.inMilliseconds ?? 0;
    if (total <= 0) return 0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  PlayerViewState copyWith({
    List<Track>? queue,
    int? index,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    Duration? bufferedPosition,
    double? volume,
    bool? shuffle,
    RepeatMode? repeatMode,
    bool? isLoading,
    Object? error = _noError,
  }) {
    return PlayerViewState(
      queue: queue ?? this.queue,
      index: index ?? this.index,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      volume: volume ?? this.volume,
      shuffle: shuffle ?? this.shuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      isLoading: isLoading ?? this.isLoading,
      error: identical(error, _noError) ? this.error : error as String?,
    );
  }
}
