import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/features/library/favorites_view.dart';
import 'package:mymedia/features/player/player_controller.dart';
import 'package:mymedia/features/playlist/playlist_detail_screen.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';
import 'package:mymedia/ui/widgets.dart';

const _missingKey = ValueKey('favorite-m1');

class _FakeAudioEngine implements AudioEngine {
  final _states = StreamController<AudioEngineState>.broadcast();

  @override
  Stream<AudioEngineState> get state => _states.stream;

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

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertTracks([
    TracksCompanion.insert(
      id: 'p1',
      accountId: 's1',
      path: '/Music/p1.flac',
      title: '可播一',
      artist: const Value('歌手甲'),
      album: const Value('专辑甲'),
    ),
    TracksCompanion.insert(
      id: 'm1',
      accountId: 's1',
      path: '/Music/m1.flac',
      title: '消失的歌',
      artist: const Value('歌手乙'),
      album: const Value('专辑乙'),
      missing: const Value(true),
    ),
    TracksCompanion.insert(
      id: 'p2',
      accountId: 's1',
      path: '/Music/p2.flac',
      title: '可播二',
      artist: const Value('歌手丙'),
      album: const Value('专辑丙'),
    ),
  ]);
  await db.into(db.favorites).insert(FavoritesCompanion.insert(trackId: 'p1'));
  await db.into(db.favorites).insert(FavoritesCompanion.insert(trackId: 'm1'));
  await db
      .into(db.playlists)
      .insert(PlaylistsCompanion.insert(id: 'pl-1', name: '通勤'));
  // Missing row sits in the middle of the stored order on purpose.
  for (final entry in const [('p1', 0), ('m1', 1), ('p2', 2)]) {
    await db
        .into(db.playlistItems)
        .insert(
          PlaylistItemsCompanion.insert(
            playlistId: 'pl-1',
            trackId: entry.$1,
            position: entry.$2,
          ),
        );
  }
  return db;
}

Future<void> _flushIo(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tearDown(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
  await db.close();
}

Future<void> _pump(WidgetTester tester, AppDatabase db, Widget home) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        audioEngineProvider.overrideWithValue(_FakeAudioEngine()),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) =>
            ToastHost(child: child ?? const SizedBox.shrink()),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await _flushIo(tester);
}

void main() {
  testWidgets(
    'missing favourite keeps its ♡ and tapping it deletes the track',
    (tester) async {
      final db = await _seededDb();
      await _pump(tester, db, const Scaffold(body: FavoritesView()));

      final tile = find.byKey(_missingKey);
      expect(tile, findsOneWidget);
      final heart = find.descendant(of: tile, matching: find.byTooltip('取消收藏'));
      expect(heart, findsOneWidget);
      expect(
        find.descendant(of: tile, matching: find.byType(MissingBadge)),
        findsOneWidget,
      );

      await tester.tap(heart);
      await _flushIo(tester);

      final ids = (await db.getTracks()).map((row) => row.id).toSet();
      expect(ids, {'p1', 'p2'});
      expect(await db.isFavorite('m1'), isFalse);

      await _tearDown(tester, db);
    },
  );

  testWidgets('playlist keeps missing rows greyed out at the bottom', (
    tester,
  ) async {
    final db = await _seededDb();
    await _pump(tester, db, const PlaylistDetailScreen(playlistId: 'pl-1'));

    // Playable rows keep stored order; the missing row sinks to the bottom.
    final titles = tester
        .widgetList<TrackTile>(find.byType(TrackTile))
        .map((tile) => tile.track.id)
        .toList();
    expect(titles, ['p1', 'p2', 'm1']);

    final missingTile = find.byWidgetPredicate(
      (widget) => widget is TrackTile && widget.track.id == 'm1',
    );
    expect(
      find.descendant(of: missingTile, matching: find.byType(MissingBadge)),
      findsOneWidget,
    );
    // No ♡ in the playlist's missing row.
    expect(
      find.descendant(of: missingTile, matching: find.byTooltip('取消收藏')),
      findsNothing,
    );

    // Tapping does not start playback, it only explains.
    await tester.tap(missingTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('这首歌在源里已经不存在了'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlaylistDetailScreen)),
    );
    expect(container.read(playerControllerProvider).currentTrack, isNull);

    // The row menu only drops the playlist reference.
    await tester.tap(
      find.descendant(of: missingTile, matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();
    expect(find.text('从歌单移除'), findsOneWidget);
    expect(find.text('立即播放'), findsNothing);
    expect(find.text('下一首播放'), findsNothing);
    expect(find.text('加入队列'), findsNothing);
    expect(find.text('从曲库移除'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    // 播放全部 queues the playable tracks only and says what was skipped.
    await tester.tap(find.text('播放全部'));
    await _flushIo(tester);
    expect(
      container.read(playerControllerProvider).queue.map((t) => t.id).toList(),
      ['p1', 'p2'],
    );
    expect(find.text('已跳过 1 首源中已不存在的歌'), findsOneWidget);

    await _tearDown(tester, db);
  });
}
