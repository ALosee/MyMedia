import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/features/library/favorites_view.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

/// Evaluator re-check of 990e96a (slice A3 follow-up).
///
/// Locks the two items of the follow-up that the developer's own tests only
/// half-assert:
/// 1. a missing favourite keeps its ♡, and tapping that ♡ removes the track
///    from the library and toasts「已移除」;
/// 2. a playable favourite still offers 下一首播放 / 加入队列, the missing one
///    does not.
const _missingKey = ValueKey('favorite-recheck-missing');
const _presentKey = ValueKey('favorite-recheck-present');

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertTracks([
    TracksCompanion.insert(
      id: 'recheck-present',
      accountId: 's1',
      path: '/Music/present.flac',
      title: '还在的歌',
      artist: const Value('歌手甲'),
      album: const Value('专辑甲'),
    ),
    TracksCompanion.insert(
      id: 'recheck-missing',
      accountId: 's1',
      path: '/Music/missing.flac',
      title: '消失的歌',
      artist: const Value('歌手乙'),
      album: const Value('专辑乙'),
      missing: const Value(true),
    ),
  ]);
  await db
      .into(db.favorites)
      .insert(FavoritesCompanion.insert(trackId: 'recheck-present'));
  await db
      .into(db.favorites)
      .insert(FavoritesCompanion.insert(trackId: 'recheck-missing'));
  await db
      .into(db.playlists)
      .insert(PlaylistsCompanion.insert(id: 'pl-recheck', name: '通勤'));
  await db
      .into(db.playlistItems)
      .insert(
        PlaylistItemsCompanion.insert(
          playlistId: 'pl-recheck',
          trackId: 'recheck-missing',
          position: 0,
        ),
      );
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

Future<void> _pump(WidgetTester tester, AppDatabase db) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) =>
            ToastHost(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: FavoritesView()),
      ),
    ),
  );
  await tester.pump();
  await _flushIo(tester);
}

Future<void> _tearDown(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 3));
  await db.close();
}

void main() {
  testWidgets('missing favourite ♡ tap removes the track and toasts 已移除', (
    tester,
  ) async {
    final db = await _seededDb();
    await _pump(tester, db);

    final tile = find.byKey(_missingKey);
    expect(tile, findsOneWidget);
    final heart = find.descendant(of: tile, matching: find.byTooltip('取消收藏'));
    expect(heart, findsOneWidget);

    await tester.tap(heart);
    await tester.pump();
    await _flushIo(tester);

    expect(find.text('已移除'), findsOneWidget);
    expect(find.byKey(_missingKey), findsNothing);
    expect((await db.getTracks()).map((r) => r.id).toSet(), {'recheck-present'});
    expect(await db.isFavorite('recheck-missing'), isFalse);
    expect(await db.select(db.playlistItems).get(), isEmpty);

    await _tearDown(tester, db);
  });

  testWidgets('only playable favourites offer 下一首播放 / 加入队列', (
    tester,
  ) async {
    final db = await _seededDb();
    await _pump(tester, db);

    // Playable favourite keeps the full play menu.
    await tester.tap(
      find.descendant(of: find.byKey(_presentKey), matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();
    expect(find.text('立即播放'), findsOneWidget);
    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('加入队列'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    // Missing favourite: only removal entries, no next / queue.
    await tester.tap(
      find.descendant(of: find.byKey(_missingKey), matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();
    expect(find.text('从收藏移除'), findsOneWidget);
    expect(find.text('立即播放'), findsNothing);
    expect(find.text('下一首播放'), findsNothing);
    expect(find.text('加入队列'), findsNothing);
    expect(find.text('添加到歌单…'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    await _tearDown(tester, db);
  });
}
