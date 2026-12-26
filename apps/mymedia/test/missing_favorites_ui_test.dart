import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/features/library/favorites_view.dart';
import 'package:mymedia/features/library/library_screen.dart';
import 'package:mymedia/features/player/player_controller.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

const _presentKey = ValueKey('favorite-fav-present');
const _missingKey = ValueKey('favorite-fav-missing');

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertTracks([
    TracksCompanion.insert(
      id: 'fav-present',
      accountId: 's1',
      path: '/Music/present.flac',
      title: '还在的歌',
      artist: const Value('歌手甲'),
      album: const Value('专辑甲'),
    ),
    TracksCompanion.insert(
      id: 'fav-missing',
      accountId: 's1',
      path: '/Music/missing.flac',
      title: '消失的歌',
      artist: const Value('歌手乙'),
      album: const Value('专辑乙'),
      missing: const Value(true),
    ),
    TracksCompanion.insert(
      id: 'plain',
      accountId: 's1',
      path: '/Music/plain.flac',
      title: '普通歌',
      artist: const Value('歌手丙'),
      album: const Value('专辑丙'),
    ),
  ]);
  await db.into(db.favorites).insert(FavoritesCompanion.insert(trackId: 'fav-present'));
  await db.into(db.favorites).insert(FavoritesCompanion.insert(trackId: 'fav-missing'));
  await db.into(db.playlists).insert(PlaylistsCompanion.insert(id: 'pl-1', name: '通勤'));
  await db
      .into(db.playlistItems)
      .insert(
        PlaylistItemsCompanion.insert(
          playlistId: 'pl-1',
          trackId: 'fav-missing',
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

Future<void> _pumpFavorites(WidgetTester tester, AppDatabase db) async {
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

Future<void> _pumpLibrary(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) =>
            ToastHost(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: LibraryScreen()),
      ),
    ),
  );
  await tester.pump();
  await _flushIo(tester);
}

Future<void> _tearDown(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
}

void main() {
  testWidgets(
    'favourites list greys missing tracks, labels them and sinks them last',
    (tester) async {
      final db = await _seededDb();
      await _pumpFavorites(tester, db);

      // Only favourites are listed; the missing one carries the pill.
      expect(find.text('普通歌'), findsNothing);
      expect(find.text('源中已不存在'), findsOneWidget);
      final missingTile = find.byKey(_missingKey);
      final presentTile = find.byKey(_presentKey);
      expect(
        find.descendant(of: missingTile, matching: find.text('源中已不存在')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: presentTile, matching: find.text('源中已不存在')),
        findsNothing,
      );

      // Grey styling: desaturated cover at 40% opacity, muted title.
      expect(
        find.descendant(of: missingTile, matching: find.byType(ColorFiltered)),
        findsOneWidget,
      );
      final opacities = tester
          .widgetList<Opacity>(
            find.descendant(of: missingTile, matching: find.byType(Opacity)),
          )
          .where((widget) => widget.opacity == 0.4);
      expect(opacities, isNotEmpty);
      expect(
        find.descendant(of: presentTile, matching: find.byType(ColorFiltered)),
        findsNothing,
      );

      // Missing entries sink below playable favourites.
      final presentY = tester.getTopLeft(presentTile).dy;
      final missingY = tester.getTopLeft(missingTile).dy;
      expect(presentY, lessThan(missingY));

      await _tearDown(tester, db);
    },
  );

  testWidgets('tapping a missing favourite explains instead of playing', (
    tester,
  ) async {
    final db = await _seededDb();
    await _pumpFavorites(tester, db);

    await tester.tap(find.byKey(_missingKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('这首歌在源里已经不存在了'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FavoritesView)),
    );
    expect(container.read(playerControllerProvider).currentTrack, isNull);

    await _tearDown(tester, db);
  });

  testWidgets('missing favourite can be removed from its row menu', (
    tester,
  ) async {
    final db = await _seededDb();
    await _pumpFavorites(tester, db);

    final missingTile = find.byKey(_missingKey);
    await tester.tap(
      find.descendant(of: missingTile, matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();

    // Only removal is offered — nothing that would try to play it.
    expect(find.text('从收藏移除'), findsOneWidget);
    expect(find.text('立即播放'), findsNothing);
    expect(find.text('下一首播放'), findsNothing);
    expect(find.text('加入队列'), findsNothing);

    await tester.tap(find.text('从收藏移除'));
    await tester.pump();
    await _flushIo(tester);

    final rows = await db.getTracks();
    expect(rows.map((row) => row.id).toSet(), {'fav-present', 'plain'});
    expect(await db.isFavorite('fav-missing'), isFalse);
    // Its playlist reference is gone; the playlist itself stays.
    expect(await db.select(db.playlistItems).get(), isEmpty);
    expect((await db.select(db.playlists).get()).single.id, 'pl-1');
    expect(find.text('已移除'), findsOneWidget);
    expect(find.byKey(_missingKey), findsNothing);

    await _tearDown(tester, db);
  });

  testWidgets('only the 收藏 tab shows missing favourites', (tester) async {
    final db = await _seededDb();
    await _pumpLibrary(tester, db);

    // 曲目 tab: the missing track is gone from the list and its album too.
    expect(find.text('还在的歌'), findsOneWidget);
    expect(find.text('普通歌'), findsOneWidget);
    expect(find.text('消失的歌'), findsNothing);

    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    expect(find.text('专辑甲'), findsOneWidget);
    expect(find.text('专辑丙'), findsOneWidget);
    expect(find.text('专辑乙'), findsNothing);

    await tester.tap(find.text('艺术家'));
    await tester.pumpAndSettle();
    expect(find.text('歌手甲'), findsOneWidget);
    expect(find.text('歌手丙'), findsOneWidget);
    expect(find.text('歌手乙'), findsNothing);

    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('还在的歌'), findsOneWidget);
    expect(find.text('消失的歌'), findsOneWidget);
    expect(find.text('源中已不存在'), findsOneWidget);
    expect(find.text('普通歌'), findsNothing);

    await _tearDown(tester, db);
  });
}
