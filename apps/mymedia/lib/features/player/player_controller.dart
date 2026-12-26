import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/app_error.dart';
import '../../domain/playback.dart';
import '../../domain/track.dart';
import '../../playback/media_session.dart';

final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerViewState>(PlayerController.new);

class PlayerController extends Notifier<PlayerViewState>
    implements MediaCommandTarget {
  late final AudioEngine _engine;
  late final MediaSession _mediaSession;
  StreamSubscription<AudioEngineState>? _subscription;
  int _loadGeneration = 0;
  bool _handlingCompletion = false;
  String? _lastEngineError;

  @override
  PlayerViewState build() {
    _engine = ref.watch(audioEngineProvider);
    _mediaSession = ref.watch(mediaSessionProvider);
    _mediaSession.attach(this);
    _subscription = _engine.state.listen(_onEngineState);
    ref.onDispose(() {
      _mediaSession.attach(null);
      _subscription?.cancel();
    });
    return const PlayerViewState();
  }

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    final nextQueue = queue == null || queue.isEmpty
        ? <Track>[track]
        : List<Track>.from(queue);
    final foundIndex = nextQueue.indexWhere((item) => item.id == track.id);
    final index = foundIndex < 0 ? 0 : foundIndex;

    state = PlayerViewState(
      queue: nextQueue,
      index: index,
      isLoading: true,
      volume: state.volume,
      shuffle: state.shuffle,
      repeatMode: state.repeatMode,
      duration: track.duration,
    );
    await _loadCurrent();
  }

  Future<void> playQueue(List<Track> queue, int index) async {
    if (queue.isEmpty) return;
    final safeIndex = index.clamp(0, queue.length - 1);
    final track = queue[safeIndex];
    state = PlayerViewState(
      queue: List<Track>.from(queue),
      index: safeIndex,
      isLoading: true,
      volume: state.volume,
      shuffle: state.shuffle,
      repeatMode: state.repeatMode,
      duration: track.duration,
    );
    await _loadCurrent();
  }

  /// Queues [track] right after the current one without interrupting playback.
  void playNext(Track track) {
    if (state.currentTrack == null) {
      unawaited(playTrack(track));
      return;
    }
    final queue = List<Track>.from(state.queue);
    queue.insert((state.index + 1).clamp(0, queue.length), track);
    state = state.copyWith(queue: queue);
  }

  /// Appends [track] to the end of the current queue.
  void addToQueue(Track track) {
    if (state.currentTrack == null) {
      unawaited(playTrack(track));
      return;
    }
    state = state.copyWith(queue: [...state.queue, track]);
  }

  Future<void> _loadCurrent() async {
    final track = state.currentTrack;
    if (track == null) return;

    final generation = ++_loadGeneration;
    if (state.error != null) {
      state = state.copyWith(error: null, isLoading: true);
    }
    try {
      final source = await ref
          .read(sourceServiceProvider)
          .sourceFor(track.accountId);
      final stream = await source.resolve(track.toMediaItem());
      if (generation != _loadGeneration) return;

      await _engine.load(
        stream,
        metadata: PlaybackMetadata(
          id: track.id,
          title: track.displayTitle,
          artist: track.displayArtist,
          album: track.displayAlbum,
          artUri: track.coverPath == null ? null : Uri.file(track.coverPath!),
        ),
      );
      if (generation != _loadGeneration) return;
      await _engine.play();
      if (track.metadataState == MetadataState.pending) {
        unawaited(_enrichInBackground(track));
      }
    } catch (error) {
      if (generation != _loadGeneration) return;
      state = state.copyWith(
        isLoading: false,
        isPlaying: false,
        error: _friendlyError(error),
      );
    }
  }

  /// Remote tags are fetched on first play instead of asking the listener to
  /// "parse metadata" from a menu later.
  Future<void> _enrichInBackground(Track track) async {
    try {
      await ref.read(libraryServiceProvider).enrichTrack(track);
    } catch (_) {
      // Playback does not depend on tags; a failure leaves the filename data.
    }
  }

  void _onEngineState(AudioEngineState engineState) {
    var nextError = state.error;
    if (engineState.error != _lastEngineError) {
      _lastEngineError = engineState.error;
      if (engineState.error != null) {
        nextError = _friendlyError(
          engineState.error!,
          midPlayback: engineState.position > Duration.zero,
        );
      }
    }

    state = state.copyWith(
      isPlaying: engineState.playing,
      position: engineState.position,
      duration: engineState.duration ?? state.duration,
      bufferedPosition: engineState.bufferedPosition,
      isLoading: engineState.isLoading,
      error: nextError,
    );

    if (engineState.isComplete && !_handlingCompletion) {
      _handlingCompletion = true;
      unawaited(
        _handleCompletion().whenComplete(() {
          _handlingCompletion = false;
        }),
      );
    }
  }

  Future<void> _handleCompletion() async {
    if (state.repeatMode == RepeatMode.one) {
      await _engine.seek(Duration.zero);
      await _engine.play();
      return;
    }

    if (state.index + 1 < state.queue.length) {
      await playQueue(state.queue, state.index + 1);
      return;
    }

    if (state.repeatMode == RepeatMode.all && state.queue.isNotEmpty) {
      await playQueue(state.queue, 0);
      return;
    }

    state = state.copyWith(
      isPlaying: false,
      position: state.duration ?? Duration.zero,
    );
  }

  Future<void> togglePlayPause() async {
    if (state.currentTrack == null) return;
    if (state.isPlaying) {
      await mediaPause();
    } else {
      await mediaPlay();
    }
  }

  @override
  Future<void> mediaPlay() async {
    if (!state.hasTrack || state.isPlaying) return;
    final duration = state.duration;
    if (duration != null && state.position >= duration) {
      await _engine.seek(Duration.zero);
    }
    await _engine.play();
  }

  @override
  Future<void> mediaPause() async {
    if (!state.hasTrack) return;
    await _engine.pause();
  }

  Future<void> next() async {
    if (state.queue.isEmpty) return;
    final index = _nextIndex();
    if (index == null) return;
    await playQueue(state.queue, index);
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 3) {
      await _engine.seek(Duration.zero);
      return;
    }
    final previous = state.index - 1;
    final index = previous < 0
        ? (state.repeatMode == RepeatMode.all ? state.queue.length - 1 : 0)
        : previous;
    await playQueue(state.queue, index);
  }

  @override
  Future<void> mediaNext() => next();

  @override
  Future<void> mediaPrevious() => previous();

  @override
  Future<void> mediaSeek(Duration position) => seek(position);

  @override
  Future<void> mediaStop() => _engine.pause();

  int? _nextIndex() {
    if (state.shuffle && state.queue.length > 1) {
      final random = Random();
      var candidate = state.index;
      while (candidate == state.index) {
        candidate = random.nextInt(state.queue.length);
      }
      return candidate;
    }
    if (state.index + 1 < state.queue.length) return state.index + 1;
    if (state.repeatMode == RepeatMode.all) return 0;
    return null;
  }

  Future<void> seek(Duration position) => _engine.seek(position);

  Future<void> setVolume(double volume) async {
    state = state.copyWith(volume: volume.clamp(0, 1));
    await _engine.setVolume(volume.clamp(0, 1));
  }

  void toggleShuffle() {
    state = state.copyWith(shuffle: !state.shuffle);
  }

  void cycleRepeat() {
    state = state.copyWith(
      repeatMode: switch (state.repeatMode) {
        RepeatMode.off => RepeatMode.all,
        RepeatMode.all => RepeatMode.one,
        RepeatMode.one => RepeatMode.off,
      },
    );
  }

  Future<void> playAt(int index) => playQueue(state.queue, index);

  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Tries the current track again after a playback failure.
  Future<void> retry() => _loadCurrent();

  /// One line in the fixed design wording ("标题 · 说明"); the raw error only
  /// goes to the log. [midPlayback] is true when the failure arrived after
  /// playback had already started, which turns a network failure into
  /// 「网络断了」.
  String _friendlyError(Object error, {bool midPlayback = false}) {
    final info = describePlaybackError(
      error,
      video: false,
      midPlayback: midPlayback,
    );
    if (info.detail != null) {
      debugPrint('[MyMedia][playback:${info.kind.name}] ${info.detail}');
    }
    return '${info.title} · ${info.message}';
  }
}
