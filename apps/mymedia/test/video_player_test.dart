import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/features/video/video_play_request.dart';
import 'package:mymedia/features/video/video_player_screen.dart';
import 'package:mymedia/playback/video_engine.dart';
import 'package:mymedia/ui/theme.dart';

class _FakeVideoEngine implements VideoEngine {
  final StreamController<VideoEngineState> _states =
      StreamController<VideoEngineState>.broadcast();

  static const _audioTracks = [
    VideoTrackInfo(
      id: '1',
      title: '中文',
      language: 'zh',
      codec: 'aac',
      channels: 2,
    ),
    VideoTrackInfo(
      id: '2',
      title: 'English',
      language: 'en',
      codec: 'aac',
      channels: 2,
    ),
  ];
  static const _subtitleTracks = [
    VideoTrackInfo(id: 's1', title: '中文', language: 'zh'),
  ];

  double speed = 1;
  double volume = 1;
  String? audioId = '1';
  String? subtitleId = 'no';
  bool playing = false;
  bool completed = false;
  Duration position = Duration.zero;
  Duration? loadStartAt;
  bool disposed = false;

  VideoEngineState get _state => VideoEngineState(
    processingState: completed
        ? VideoProcessingState.completed
        : VideoProcessingState.ready,
    playing: playing,
    position: completed ? const Duration(minutes: 42) : position,
    duration: const Duration(minutes: 42),
    buffered: const Duration(minutes: 42),
    volume: volume,
    speed: speed,
    width: 1920,
    height: 1080,
    audioTracks: _audioTracks,
    subtitleTracks: _subtitleTracks,
    audioTrack: _audioTracks.first,
    subtitleTrack: subtitleId == null || subtitleId == 'no'
        ? const VideoTrackInfo(id: 'no', title: '关闭')
        : _subtitleTracks.first,
  );

  void _publish() {
    if (!_states.isClosed) _states.add(_state);
  }

  @override
  Stream<VideoEngineState> get state => _states.stream;

  @override
  VideoEngineState get current => _state;

  @override
  Widget buildSurface() => const ColoredBox(color: Color(0xFF202020));

  @override
  Future<void> load(StreamInfo stream, {Duration? startAt}) async {
    loadStartAt = startAt;
    position = startAt ?? Duration.zero;
    _publish();
  }

  void complete() {
    completed = true;
    playing = false;
    _publish();
  }

  @override
  Future<void> play() async {
    completed = false;
    playing = true;
    _publish();
  }

  @override
  Future<void> pause() async {
    playing = false;
    _publish();
  }

  @override
  Future<void> seek(Duration position) async {
    this.position = position;
    _publish();
  }

  @override
  Future<void> setVolume(double volume) async {
    this.volume = volume;
    _publish();
  }

  @override
  Future<void> setSpeed(double speed) async {
    this.speed = speed;
    _publish();
  }

  @override
  Future<void> setAudioTrack(String id) async {
    audioId = id;
    _publish();
  }

  @override
  Future<void> setSubtitleTrack(String? id) async {
    subtitleId = id ?? 'no';
    _publish();
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _states.close();
  }
}

class _FakeSource implements MediaSource {
  @override
  String get id => 'fake';

  @override
  SourceKind get kind => SourceKind.local;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async => const [];

  @override
  Future<StreamInfo> resolve(MediaItem item) async =>
      StreamInfo(uri: Uri.parse('file:///fake/${item.id}.mp4'));

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async =>
      const [];

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<void> dispose() async {}
}

class _FakeSourceService extends SourceService {
  _FakeSourceService(AppDatabase db) : super(db, SecureTokenStore());

  @override
  Future<MediaSource> sourceFor(String accountId) async => _FakeSource();
}

void main() {
  late AppDatabase db;
  late List<_FakeVideoEngine> engines;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    engines = [];
  });

  tearDown(() async {
    await db.close();
  });

  VideoPlayRequest buildRequest({List<MediaItem>? playlist}) {
    final items =
        playlist ??
        const [
          MediaItem(
            id: 'video-1',
            accountId: 'account-1',
            path: '/videos/one.mp4',
            name: '第一集',
            type: MediaType.video,
          ),
          MediaItem(
            id: 'video-2',
            accountId: 'account-1',
            path: '/videos/two.mp4',
            name: '第二集',
            type: MediaType.video,
          ),
        ];
    return VideoPlayRequest(
      accountId: 'account-1',
      item: items.first,
      playlist: items,
      playlistIndex: 0,
    );
  }

  Future<void> pumpPlayer(
    WidgetTester tester, {
    required Size size,
    List<MediaItem>? playlist,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sourceServiceProvider.overrideWithValue(_FakeSourceService(db)),
          videoEngineFactoryProvider.overrideWithValue(({String? hwdec}) {
            final engine = _FakeVideoEngine();
            engines.add(engine);
            return engine;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: VideoPlayerScreen(request: buildRequest(playlist: playlist)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> disposePlayer(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('phone player fits, locks and keeps the core controls', (
    tester,
  ) async {
    await pumpPlayer(tester, size: const Size(360, 780));

    expect(tester.takeException(), isNull);
    expect(engines, hasLength(1));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.text('1x'), findsOneWidget);
    expect(find.byIcon(Icons.screen_rotation_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.playlist_play_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.lock_outline_rounded));
    await tester.pump(const Duration(milliseconds: 220));
    // The unlock hint is shown briefly, then the screen goes fully clean.
    expect(find.byIcon(Icons.lock_open_rounded).hitTestable(), findsOneWidget);
    expect(
      find.byIcon(Icons.playlist_play_rounded).hitTestable(),
      findsNothing,
    );

    await tester.pump(const Duration(seconds: 4));
    expect(find.byIcon(Icons.lock_open_rounded).hitTestable(), findsNothing);

    // A tap anywhere reveals the unlock hint without unlocking.
    await tester.tapAt(const Offset(200, 400));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byIcon(Icons.lock_open_rounded).hitTestable(), findsOneWidget);

    await tester.tap(find.byIcon(Icons.lock_open_rounded));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.byIcon(Icons.playlist_play_rounded).hitTestable(),
      findsOneWidget,
    );

    await disposePlayer(tester);
  });

  testWidgets('small phone and phone landscape do not overflow', (
    tester,
  ) async {
    await pumpPlayer(tester, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    expect(find.text('1x'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    await disposePlayer(tester);

    await pumpPlayer(tester, size: const Size(844, 390));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.fullscreen_rounded), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.byIcon(Icons.stay_current_portrait_rounded), findsOneWidget);
    await disposePlayer(tester);
  });

  testWidgets('mobile speed cycles and tracks use bottom sheets', (
    tester,
  ) async {
    await pumpPlayer(tester, size: const Size(360, 780));

    expect(find.text('1x'), findsOneWidget);
    await tester.tap(find.text('1x'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(engines.last.speed, 1.25);
    expect(find.text('1.25x'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.graphic_eq_rounded));
    await tester.pumpAndSettle();
    expect(find.text('音轨'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(engines.last.audioId, '2');

    await tester.tap(find.byIcon(Icons.subtitles_off_rounded));
    await tester.pumpAndSettle();
    expect(find.text('关闭字幕'), findsOneWidget);
    await tester.tap(find.text('中文'));
    await tester.pumpAndSettle();
    expect(engines.last.subtitleId, 's1');

    await disposePlayer(tester);
  });

  testWidgets('playlist sheet switches to another video', (tester) async {
    await pumpPlayer(tester, size: const Size(390, 844));

    await tester.tap(find.byIcon(Icons.playlist_play_rounded));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('播放列表 · 2 个'), findsOneWidget);
    expect(find.text('第二集'), findsOneWidget);

    await tester.tap(find.text('第二集'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(engines.length, greaterThanOrEqualTo(2));
    expect(find.text('播放列表'), findsNothing);
    expect(find.text('第二集'), findsOneWidget);

    await disposePlayer(tester);
  });

  testWidgets('desktop player shows volume and an anchored playlist', (
    tester,
  ) async {
    await pumpPlayer(tester, size: const Size(1200, 800));

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.playlist_play_rounded));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(tester.takeException(), isNull);
    expect(find.text('播放列表 · 2 个'), findsOneWidget);
    expect(find.text('第二集'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('播放列表 · 2 个'), findsNothing);

    await tester.tap(find.byIcon(Icons.lock_outline_rounded));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byIcon(Icons.lock_open_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.lock_open_rounded));
    await tester.pump(const Duration(milliseconds: 250));

    await disposePlayer(tester);
  });

  testWidgets('mid-width desktop layout fits', (tester) async {
    await pumpPlayer(tester, size: const Size(1000, 700));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.fullscreen_rounded), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    await disposePlayer(tester);
  });

  testWidgets('volume button opens a vertical slider popover', (tester) async {
    await pumpPlayer(tester, size: const Size(1200, 800));
    final engine = engines.single;
    expect(find.byKey(const ValueKey('player-volume-panel')), findsNothing);

    await tester.tap(find.byIcon(Icons.volume_up_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('player-volume-panel')), findsOneWidget);
    final slider = find.byKey(const ValueKey('player-volume-slider'));
    expect(slider, findsOneWidget);
    final verticalBox = find.ancestor(
      of: slider,
      matching: find.byType(RotatedBox),
    );
    final sliderSize = tester.getSize(verticalBox);
    expect(sliderSize.height, greaterThan(sliderSize.width));

    final before = engine.volume;
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await tester.pump();
    for (var step = 0; step < 12; step++) {
      await gesture.moveBy(const Offset(0, 4));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
    }
    await gesture.up();
    await tester.pump();
    expect(engine.volume, lessThan(before));

    // Hovering the mute control inside the anchored popover must not trip
    // Flutter's layout assertions (tooltips inside a follower layer break
    // OverlayPortal.overlayChildLayoutBuilder).
    final muteIcon = find
        .descendant(
          of: find.byKey(const ValueKey('player-volume-panel')),
          matching: find.byType(Icon),
        )
        .last;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(muteIcon));
    await tester.pump(const Duration(milliseconds: 800));
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
    await tester.pump();

    await disposePlayer(tester);
  });

  testWidgets('video info button opens a live details panel', (tester) async {
    await pumpPlayer(tester, size: const Size(1200, 800));

    final infoButton = find.byTooltip('视频信息');
    final playlistButton = find.byTooltip('播放列表');
    expect(infoButton, findsOneWidget);
    expect(
      tester.getCenter(infoButton).dx,
      lessThan(tester.getCenter(playlistButton).dx),
    );

    await tester.tap(infoButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('video-info-panel')), findsOneWidget);
    expect(find.text('视频信息'), findsOneWidget);
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.text('第 1 / 2 个'), findsOneWidget);
    expect(find.text('/videos/one.mp4'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final engine = engines.single;
    await engine.seek(const Duration(seconds: 90));
    await engine.play();
    await tester.pump();

    expect(find.text('播放中'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('video-info-panel')),
        matching: find.textContaining('1:30 / 42:00'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    expect(find.byKey(const ValueKey('video-info-panel')), findsNothing);

    await disposePlayer(tester);
  });

  testWidgets('remembers the last position and resumes from it', (
    tester,
  ) async {
    await pumpPlayer(tester, size: const Size(360, 780));
    final first = engines.single;

    await first.seek(const Duration(minutes: 5, seconds: 12));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));

    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 40; attempt++) {
        final row = await db.getVideoProgress('video-1');
        if (row != null && row.positionMs >= 5 * 60 * 1000) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('video progress was not saved');
    });

    await disposePlayer(tester);
    await tester.pump();

    await pumpPlayer(tester, size: const Size(360, 780));
    expect(engines, hasLength(2));
    expect(engines.last.loadStartAt, const Duration(minutes: 5, seconds: 12));
    expect(find.text('已从 5:12 继续播放'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(find.text('已从 5:12 继续播放'), findsNothing);

    await disposePlayer(tester);
  });

  testWidgets('no replay card after the last video ends', (tester) async {
    const single = [
      MediaItem(
        id: 'video-1',
        accountId: 'account-1',
        path: '/videos/one.mp4',
        name: '第一集',
        type: MediaType.video,
      ),
    ];
    await pumpPlayer(tester, size: const Size(360, 780), playlist: single);
    engines.single.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('播放完毕'), findsNothing);
    expect(find.text('重新播放'), findsNothing);
    await disposePlayer(tester);
  });

  testWidgets('space toggles playback on desktop', (tester) async {
    await pumpPlayer(tester, size: const Size(1200, 800));
    final engine = engines.single;
    expect(engine.playing, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.playing, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(engine.playing, isTrue);

    await disposePlayer(tester);
  });
}
