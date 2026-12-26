import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/domain/track.dart';
import 'package:mymedia/features/player/player_controller.dart';
import 'package:mymedia/features/video/video_play_request.dart';
import 'package:mymedia/features/video/video_player_screen.dart';
import 'package:mymedia/playback/video_engine.dart';
import 'package:mymedia/ui/theme.dart';

// Locks the playback failure copy of UI spec \u00A72.2 at the two call sites:
// music PlayerController._friendlyError and the video player's _ErrorCard.
// \u300C\u8FD9\u9996\u6B4C\u64AD\u4E0D\u4E86\u300D/\u300C\u8FD9\u90E8\u7247\u64AD\u4E0D\u4E86\u300Dname what failed; the explanation says why;
// a network drop after playback already started is\u300C\u7F51\u7EDC\u65AD\u4E86\u300D.

const _track = Track(
  id: 'track-1',
  accountId: 'src-1',
  path: '/Music/one.flac',
  title: 'One',
);

class _FakeAudioEngine implements AudioEngine {
  final _states = StreamController<AudioEngineState>.broadcast();

  @override
  Stream<AudioEngineState> get state => _states.stream;

  void emit(AudioEngineState state) => _states.add(state);

  @override
  Future<void> load(
    StreamInfo stream, {
    Duration? startAt,
    PlaybackMetadata? metadata,
  }) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> dispose() async {}
}

class _FakeSource implements MediaSource {
  _FakeSource({this.resolveError});

  final Object? resolveError;

  @override
  String get id => 'src-1';

  @override
  SourceKind get kind => SourceKind.local;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async => const <MediaItem>[];

  @override
  Future<StreamInfo> resolve(MediaItem item) async {
    final error = resolveError;
    if (error != null) throw error;
    return StreamInfo(uri: Uri.parse('file:///fake/${item.id}.mp4'));
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async =>
      const <MediaItem>[];

  @override
  Future<void> dispose() async {}
}

class _FakeSourceService extends SourceService {
  _FakeSourceService(AppDatabase db, this.source)
    : super(db, SecureTokenStore());

  final MediaSource source;

  @override
  Future<MediaSource> sourceFor(String accountId) async => source;

  @override
  Future<void> dispose() async {}
}

Future<ProviderContainer> _container(
  AppDatabase db,
  _FakeAudioEngine engine, {
  Object? resolveError,
}) async {
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      audioEngineProvider.overrideWithValue(engine),
      sourceServiceProvider.overrideWithValue(
        _FakeSourceService(db, _FakeSource(resolveError: resolveError)),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// A video engine that plays normally and can push a mid-playback error.
class _StubVideoEngine implements VideoEngine {
  final _states = StreamController<VideoEngineState>.broadcast();
  VideoEngineState _state = const VideoEngineState();

  @override
  Stream<VideoEngineState> get state => _states.stream;

  @override
  VideoEngineState get current => _state;

  @override
  Widget buildSurface() => const ColoredBox(color: Color(0xFF202020));

  void publish(VideoEngineState state) {
    _state = state;
    if (!_states.isClosed) _states.add(state);
  }

  @override
  Future<void> load(StreamInfo stream, {Duration? startAt}) async {
    publish(
      const VideoEngineState(
        processingState: VideoProcessingState.ready,
        duration: Duration(minutes: 42),
      ),
    );
  }

  @override
  Future<void> play() async {
    publish(
      const VideoEngineState(
        processingState: VideoProcessingState.ready,
        playing: true,
        position: Duration(seconds: 30),
        duration: Duration(minutes: 42),
      ),
    );
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> setAudioTrack(String id) async {}

  @override
  Future<void> setSubtitleTrack(String? id) async {}

  @override
  Future<void> dispose() async {
    await _states.close();
  }
}

/// A video engine whose load fails \u2014 the\u300C\u8FD8\u6CA1\u64AD\u8D77\u6765\u5C31\u5931\u8D25\u300Dpath.
class _FailingVideoEngine extends _StubVideoEngine {
  _FailingVideoEngine(this.loadError);

  final Object loadError;

  @override
  Future<void> load(StreamInfo stream, {Duration? startAt}) async {
    throw loadError;
  }
}

const _videoRequest = VideoPlayRequest(
  accountId: 'src-1',
  item: MediaItem(
    id: 'video-1',
    accountId: 'src-1',
    path: '/videos/one.mp4',
    name: '\u7B2C\u4E00\u96C6',
    type: MediaType.video,
  ),
  playlist: [
    MediaItem(
      id: 'video-1',
      accountId: 'src-1',
      path: '/videos/one.mp4',
      name: '\u7B2C\u4E00\u96C6',
      type: MediaType.video,
    ),
  ],
  playlistIndex: 0,
);

Future<void> _pumpVideo(
  WidgetTester tester,
  AppDatabase db,
  VideoEngine Function() nextEngine,
) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sourceServiceProvider.overrideWithValue(
          _FakeSourceService(db, _FakeSource()),
        ),
        videoEngineFactoryProvider.overrideWithValue(
          ({String? hwdec}) => nextEngine(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const VideoPlayerScreen(request: _videoRequest),
      ),
    ),
  );
  await _pumpFrames(tester);
}

Future<void> _pumpFrames(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _disposeVideo(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('music player (_friendlyError)', () {
    test('a network failure before playback keeps the song title', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final engine = _FakeAudioEngine();
      final container = await _container(db, engine);
      final controller = container.read(playerControllerProvider.notifier);

      await controller.playTrack(_track);
      engine.emit(
        const AudioEngineState(
          processingState: AudioProcessingState.error,
          error: 'PlayerException(Connection refused)',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final error = container.read(playerControllerProvider).error;
      expect(error, '\u8FD9\u9996\u6B4C\u64AD\u4E0D\u4E86 \u00B7 \u68C0\u67E5\u7F51\u7EDC\uFF0C\u786E\u8BA4\u8BBE\u5907\u5728\u5F53\u524D\u7F51\u7EDC\u91CC\uFF0C\u518D\u8BD5\u4E00\u6B21');
      expect(error, isNot(contains('PlayerException')));
    });

    test('any other failure points at the file or format', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final engine = _FakeAudioEngine();
      final container = await _container(db, engine);
      final controller = container.read(playerControllerProvider.notifier);

      await controller.playTrack(_track);
      engine.emit(
        const AudioEngineState(
          processingState: AudioProcessingState.error,
          error: 'PlatformException(Source error: unsupported codec)',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(playerControllerProvider).error,
        '\u8FD9\u9996\u6B4C\u64AD\u4E0D\u4E86 \u00B7 \u6587\u4EF6\u53EF\u80FD\u5DF2\u4E0D\u5728\u6E90\u91CC\uFF0C\u6216\u8005\u683C\u5F0F\u4E0D\u652F\u6301',
      );
    });

    test('a network drop mid-track reads \u7F51\u7EDC\u65AD\u4E86', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final engine = _FakeAudioEngine();
      final container = await _container(db, engine);
      final controller = container.read(playerControllerProvider.notifier);

      await controller.playTrack(_track);
      engine.emit(
        const AudioEngineState(
          processingState: AudioProcessingState.ready,
          playing: true,
          position: Duration(seconds: 42),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      engine.emit(
        const AudioEngineState(
          processingState: AudioProcessingState.error,
          position: Duration(seconds: 42),
          error: 'PlayerException(Connection reset by peer)',
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final error = container.read(playerControllerProvider).error;
      expect(error, '\u7F51\u7EDC\u65AD\u4E86 \u00B7 \u68C0\u67E5\u7F51\u7EDC\u540E\u7EE7\u7EED\u64AD\u653E');
    });

    test('a source that cannot be reached offline keeps the song title', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final engine = _FakeAudioEngine();
      final container = await _container(
        db,
        engine,
        resolveError: const SocketException('Failed host lookup'),
      );
      final controller = container.read(playerControllerProvider.notifier);

      await controller.playTrack(_track);

      expect(
        container.read(playerControllerProvider).error,
        '\u8FD9\u9996\u6B4C\u64AD\u4E0D\u4E86 \u00B7 \u68C0\u67E5\u7F51\u7EDC\uFF0C\u786E\u8BA4\u8BBE\u5907\u5728\u5F53\u524D\u7F51\u7EDC\u91CC\uFF0C\u518D\u8BD5\u4E00\u6B21',
      );
    });
  });

  group('video player (_ErrorCard)', () {
    testWidgets('offline before playback shows \u8FD9\u90E8\u7247\u64AD\u4E0D\u4E86 and \u91CD\u8BD5', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final engines = <_StubVideoEngine>[];
      await _pumpVideo(tester, db, () {
        final engine = _FailingVideoEngine(
          const SocketException('Failed host lookup'),
        );
        engines.add(engine);
        return engine;
      });

      expect(find.text('\u8FD9\u90E8\u7247\u64AD\u4E0D\u4E86'), findsOneWidget);
      expect(find.text('\u68C0\u67E5\u7F51\u7EDC\uFF0C\u786E\u8BA4\u8BBE\u5907\u5728\u5F53\u524D\u7F51\u7EDC\u91CC\uFF0C\u518D\u8BD5\u4E00\u6B21'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '\u91CD\u8BD5'), findsOneWidget);
      expect(find.textContaining('SocketException'), findsNothing);

      // \u91CD\u8BD5 re-opens the video through a fresh engine.
      await tester.tap(find.widgetWithText(FilledButton, '\u91CD\u8BD5'));
      await _pumpFrames(tester);
      expect(engines, hasLength(2));
      expect(find.text('\u8FD9\u90E8\u7247\u64AD\u4E0D\u4E86'), findsOneWidget);

      await _disposeVideo(tester);
    });

    testWidgets('a broken file shows the file explanation, not the raw error', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await _pumpVideo(tester, db, () {
        return _FailingVideoEngine(StateError('Failed to open the stream'));
      });

      expect(find.text('\u8FD9\u90E8\u7247\u64AD\u4E0D\u4E86'), findsOneWidget);
      expect(find.text('\u6587\u4EF6\u53EF\u80FD\u5DF2\u4E0D\u5728\u6E90\u91CC\uFF0C\u6216\u8005\u683C\u5F0F\u4E0D\u652F\u6301'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '\u91CD\u8BD5'), findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);

      await _disposeVideo(tester);
    });

    testWidgets('a network drop mid-playback reads \u7F51\u7EDC\u65AD\u4E86 with \u91CD\u8BD5', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final engines = <_StubVideoEngine>[];
      await _pumpVideo(tester, db, () {
        // The first engine plays; the automatic retry that follows the drop
        // cannot reach the source either.
        final _StubVideoEngine engine = engines.isEmpty
            ? _StubVideoEngine()
            : _FailingVideoEngine(const SocketException('Connection reset'));
        engines.add(engine);
        return engine;
      });
      expect(engines, hasLength(1));

      engines.first.publish(
        const VideoEngineState(
          processingState: VideoProcessingState.error,
          position: Duration(seconds: 30),
          duration: Duration(minutes: 42),
          error: 'Failed to connect: Connection reset by peer',
        ),
      );
      await _pumpFrames(tester);

      expect(find.text('\u7F51\u7EDC\u65AD\u4E86'), findsOneWidget);
      expect(find.text('\u68C0\u67E5\u7F51\u7EDC\u540E\u7EE7\u7EED\u64AD\u653E'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, '\u91CD\u8BD5'), findsOneWidget);
      expect(find.textContaining('Connection reset'), findsNothing);

      await _disposeVideo(tester);
    });
  });
}
