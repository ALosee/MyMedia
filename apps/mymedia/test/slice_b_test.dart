import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/app.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/data/playlist_store.dart';
import 'package:mymedia/features/playlist/add_to_playlist_panel.dart';
import 'package:mymedia/features/video/video_library_screen.dart';
import 'package:mymedia/ui/spring_menu.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/widgets.dart';

Future<void> _pumpApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MyMediaApp(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

Future<void> _disposeApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
  await tester.pump(const Duration(milliseconds: 400));
  await db.close();
}

Future<void> _goLibrary(WidgetTester tester) async {
  await tester.tap(find.text('曲库').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void _useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

List<String> _visibleTrackTitles(WidgetTester tester) {
  return tester
      .widgetList<TrackTile>(find.byType(TrackTile))
      .map((tile) => tile.track.displayTitle)
      .toList();
}

/// Direct table read (no drift watch stream) so the await resolves under
/// the widget tester's fake async without pumping.
Future<List<String>> _playlistTrackIds(
  AppDatabase db,
  String playlistId,
) async {
  final items =
      await (db.select(db.playlistItems)
            ..where((item) => item.playlistId.equals(playlistId))
            ..orderBy([(item) => OrderingTerm.asc(item.position)]))
          .get();
  return [for (final item in items) item.trackId];
}

SpringMenuButton _sortButton(WidgetTester tester) {
  return tester.widget<SpringMenuButton>(
    find.byWidgetPredicate(
      (widget) => widget is SpringMenuButton && widget.tooltip == '排序',
    ),
  );
}

List<String> _selectedSortLabels(WidgetTester tester) {
  return _sortButton(tester)
      .items
      .where((item) => item.selected)
      .map((item) => item.label)
      .toList();
}

Future<void> _openSortMenu(WidgetTester tester) async {
  await tester.tap(find.byTooltip('排序'));
  await tester.pumpAndSettle();
}

Future<void> _pickSort(WidgetTester tester, String label) async {
  await _openSortMenu(tester);
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<TracksCompanion> _track({
  required String id,
  required String title,
  required String artist,
  required String album,
  required int year,
  required int durationMs,
  required DateTime mtime,
}) async {
  return TracksCompanion.insert(
    id: id,
    accountId: 'acc',
    path: '/music/$id.mp3',
    title: title,
    artist: Value(artist),
    album: Value(album),
    albumArtist: Value(artist),
    trackNo: const Value(1),
    year: Value(year),
    durationMs: Value(durationMs),
    mtime: Value(mtime),
  );
}

void main() {
  testWidgets('home empty library opens the add-source panel in one tap', (
    tester,
  ) async {
    _useTallView(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await _pumpApp(tester, db);

    expect(find.text('曲库还是空的'), findsOneWidget);
    expect(find.text('添加一个媒体源，扫描后歌曲就会出现在这里'), findsOneWidget);
    expect(find.text('还没有媒体源'), findsOneWidget);
    expect(find.text('支持 WebDAV、SMB 和本地目录'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '添加媒体源'), findsNWidgets(2));

    await tester.tap(find.widgetWithText(FilledButton, '添加媒体源').first);
    await tester.pumpAndSettle();

    // One tap lands directly in the add-source panel, not just the page.
    expect(find.byKey(const ValueKey('source-type-picker')), findsOneWidget);
    expect(find.text('添加媒体源'), findsWidgets);

    await _disposeApp(tester, db);
  });

  testWidgets('empty library hides the sort button and keeps 歌单 tab', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await _pumpApp(tester, db);
    await _goLibrary(tester);

    expect(find.text('曲库还是空的'), findsOneWidget);
    expect(find.text('添加一个媒体源，扫描后歌曲就会出现在这里'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '添加媒体源'), findsOneWidget);
    expect(find.text('歌单'), findsOneWidget);
    expect(find.text('去添加媒体源'), findsNothing);
    expect(find.byTooltip('排序'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, '添加媒体源'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('source-type-picker')), findsOneWidget);

    await _disposeApp(tester, db);
  });

  testWidgets('home hides 我的歌单 until a playlist exists, 全部 opens 歌单 tab', (
    tester,
  ) async {
    _useTallView(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();
    await _pumpApp(tester, db);

    expect(find.text('我的歌单'), findsNothing);

    final store = PlaylistStore(db);
    final playlistId = await store.createPlaylist('跑步');
    await store.addTrack(playlistId, DemoData.tracks.first.id);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(find.text('我的歌单'), findsOneWidget);
    expect(find.text('跑步'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();

    expect(find.text('跑步'), findsOneWidget);
    expect(find.text('1 首'), findsOneWidget);

    await _disposeApp(tester, db);
  });

  testWidgets('add to playlist: create new, then duplicate shows check and toast', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();
    await _pumpApp(tester, db);
    await _goLibrary(tester);

    expect(await db.select(db.playlists).get(), isEmpty);

    await tester.tap(find.byTooltip('歌曲操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到歌单…'));
    await tester.pumpAndSettle();

    expect(find.byType(AddToPlaylistPanel), findsOneWidget);
    expect(find.text('添加到歌单'), findsOneWidget);
    expect(find.text('还没有歌单'), findsOneWidget);

    await tester.tap(find.text('新建歌单'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AddToPlaylistPanel),
        matching: find.byType(TextField),
      ),
      '跑步',
    );
    await tester.tap(find.text('创建并添加'));
    await tester.pumpAndSettle();

    expect(find.byType(AddToPlaylistPanel), findsNothing);
    expect(find.text('已添加到「跑步」'), findsOneWidget);

    final playlistRows = await db.select(db.playlists).get();
    expect(playlistRows.single.name, '跑步');
    final addedTrackId = (await _playlistTrackIds(
      db,
      playlistRows.single.id,
    )).single;

    // Second time on the same track: the row is checked and does not add
    // a duplicate.
    final tile = find.byWidgetPredicate(
      (widget) => widget is TrackTile && widget.track.id == addedTrackId,
    );
    await tester.tap(
      find.descendant(of: tile, matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到歌单…'));
    await tester.pumpAndSettle();

    expect(find.byType(AddToPlaylistPanel), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AddToPlaylistPanel),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('跑步'));
    await tester.pumpAndSettle();

    expect(find.text('已经在「跑步」里了'), findsOneWidget);
    expect(find.byType(AddToPlaylistPanel), findsOneWidget);
    expect(await _playlistTrackIds(db, playlistRows.single.id), [
      addedTrackId,
    ]);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(AddToPlaylistPanel), findsNothing);

    await _disposeApp(tester, db);
  });

  testWidgets('playlist tab opens detail; remove has undo; delete playlist', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();
    final store = PlaylistStore(db);
    final playlistId = await store.createPlaylist('跑步');
    final ids = DemoData.tracks.take(3).map((track) => track.id).toList();
    for (final trackId in ids) {
      await store.addTrack(playlistId, trackId);
    }

    await _pumpApp(tester, db);
    await _goLibrary(tester);

    await tester.tap(find.text('歌单'));
    await tester.pumpAndSettle();
    expect(find.text('跑步'), findsOneWidget);
    expect(find.text('3 首'), findsOneWidget);

    await tester.tap(find.text('跑步'));
    await tester.pumpAndSettle();
    expect(find.text('跑步 · 3 首'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.byType(ReorderableListView), findsOneWidget);

    // Remove the first track from its row menu: toast offers undo.
    final firstTile = find.byWidgetPredicate(
      (widget) => widget is TrackTile && widget.track.id == ids[0],
    );
    await tester.tap(
      find.descendant(of: firstTile, matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('从歌单移除'));
    await tester.pumpAndSettle();

    expect(find.text('已移除'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);
    expect(await _playlistTrackIds(db, playlistId), [ids[1], ids[2]]);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await _playlistTrackIds(db, playlistId), ids);

    // Drag the first row down one slot to reorder.
    final firstItem = find.byKey(ValueKey('playlist-item-${ids[0]}'));
    final gesture = await tester.startGesture(tester.getCenter(firstItem));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();
    // The ~100px drag carries the first row past the other two.
    expect(await _playlistTrackIds(db, playlistId), [ids[1], ids[2], ids[0]]);

    // Delete the playlist from the more menu.
    await tester.tap(find.byTooltip('歌单操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除歌单'));
    await tester.pumpAndSettle();
    expect(find.text('删除歌单？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(find.text('已删除歌单'), findsOneWidget);
    expect(await db.select(db.playlists).get(), isEmpty);

    await _disposeApp(tester, db);
  });

  testWidgets('library sort: menu check, each order, kept per tab', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.upsertTracks([
      await _track(
        id: 't1',
        title: 'Bravo',
        artist: 'Zed',
        album: 'One',
        year: 2024,
        durationMs: 100000,
        mtime: DateTime(2024, 1, 1),
      ),
      await _track(
        id: 't2',
        title: 'Delta',
        artist: 'Bob',
        album: 'Two',
        year: 2020,
        durationMs: 300000,
        mtime: DateTime(2024, 3, 1),
      ),
      await _track(
        id: 't3',
        title: 'Alpha',
        artist: 'Amy',
        album: 'Three',
        year: 2018,
        durationMs: 200000,
        mtime: DateTime(2024, 2, 1),
      ),
    ]);
    await _pumpApp(tester, db);
    await _goLibrary(tester);

    // 最近添加 (default): newest mtime first.
    expect(_visibleTrackTitles(tester), ['Delta', 'Alpha', 'Bravo']);
    expect(find.byTooltip('排序'), findsOneWidget);

    await _openSortMenu(tester);
    for (final label in ['最近添加', '标题 A–Z', '艺术家 A–Z', '时长', '年份（新→旧）']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(_selectedSortLabels(tester), ['最近添加']);

    await tester.tap(find.text('标题 A–Z'));
    await tester.pumpAndSettle();
    expect(_visibleTrackTitles(tester), ['Alpha', 'Bravo', 'Delta']);

    await _pickSort(tester, '年份（新→旧）');
    expect(_visibleTrackTitles(tester), ['Bravo', 'Delta', 'Alpha']);

    await _pickSort(tester, '时长');
    expect(_visibleTrackTitles(tester), ['Bravo', 'Alpha', 'Delta']);

    await _pickSort(tester, '艺术家 A–Z');
    expect(_visibleTrackTitles(tester), ['Alpha', 'Delta', 'Bravo']);

    await _pickSort(tester, '标题 A–Z');
    expect(_visibleTrackTitles(tester), ['Alpha', 'Bravo', 'Delta']);

    // Switch tab: 专辑 has its own default sort; back on 曲目 the choice stays.
    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    await _openSortMenu(tester);
    expect(_selectedSortLabels(tester), ['最近添加']);
    expect(find.text('艺术家 A–Z'), findsOneWidget);
    expect(find.text('标题 A–Z'), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();

    await tester.tap(find.text('曲目'));
    await tester.pumpAndSettle();
    expect(_visibleTrackTitles(tester), ['Alpha', 'Bravo', 'Delta']);
    await _openSortMenu(tester);
    expect(_selectedSortLabels(tester), ['标题 A–Z']);

    await _disposeApp(tester, db);
  });

  testWidgets('library search with no match offers 清空筛选', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();
    await _pumpApp(tester, db);
    await _goLibrary(tester);

    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('没找到「zzz」'), findsOneWidget);
    expect(find.text('换个关键词试试，或清空筛选'), findsOneWidget);
    // Sort stays available while the library itself is not empty.
    expect(find.byTooltip('排序'), findsOneWidget);

    await tester.tap(find.text('清空筛选'));
    await tester.pumpAndSettle();
    expect(_visibleTrackTitles(tester), isNotEmpty);

    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的专辑'), findsOneWidget);
    expect(find.text('清空搜索'), findsOneWidget);
    await tester.tap(find.text('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的专辑'), findsNothing);

    await tester.tap(find.text('艺术家'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的艺术家'), findsOneWidget);
    expect(find.text('清空搜索'), findsOneWidget);

    await _disposeApp(tester, db);
  });

  testWidgets('video library sort and 没有电影 / 没有剧集 branches', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: VideoLibraryScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('Sintel'), findsOneWidget);
    expect(find.byTooltip('排序'), findsOneWidget);

    await _openSortMenu(tester);
    expect(find.text('标题 A–Z'), findsOneWidget);
    expect(find.text('最近添加'), findsOneWidget);
    await tester.tap(find.text('标题 A–Z'));
    await tester.pumpAndSettle();
    expect(_selectedSortLabels(tester), ['标题 A–Z']);

    // Demo library only has a movie: 剧集 offers 看电影 and switches back.
    await tester.tap(find.text('剧集'));
    await tester.pumpAndSettle();
    expect(find.text('没有剧集'), findsOneWidget);
    expect(find.text('这个库里现在只有电影'), findsOneWidget);
    await tester.tap(find.text('看电影'));
    await tester.pumpAndSettle();
    expect(find.text('Sintel'), findsOneWidget);

    // Search that filters every movie away: 清空搜索.
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('没有电影'), findsOneWidget);
    expect(find.text('没有找到匹配的电影'), findsOneWidget);
    await tester.tap(find.text('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('Sintel'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('empty video library shows the empty state and hides sort', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: VideoLibraryScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('视频库还是空的'), findsOneWidget);
    expect(find.text('先从媒体源扫描一次'), findsOneWidget);
    expect(find.text('去媒体源'), findsOneWidget);
    expect(find.byTooltip('排序'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('empty state icon is muted and secondary action is a text button', (
    tester,
  ) async {
    final colors = AppTheme.dark().extension<AppColors>()!;
    var cleared = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: EmptyState(
            icon: Icons.search_off_rounded,
            title: '没找到「x」',
            message: '换个关键词试试，或清空筛选',
            secondaryLabel: '清空筛选',
            onSecondary: () => cleared = true,
          ),
        ),
      ),
    );

    final icon = tester.widget<Icon>(find.byIcon(Icons.search_off_rounded));
    expect(icon.color, colors.muted);
    expect(icon.color, isNot(colors.accent));
    expect(find.widgetWithText(FilledButton, '清空筛选'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, '清空筛选'));
    expect(cleared, isTrue);
  });
}
