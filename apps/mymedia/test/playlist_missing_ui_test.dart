import 'package:drift/drift.dart' show OrderingTerm, Value;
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
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/features/player/player_controller.dart';
import 'package:mymedia/ui/widgets.dart';

/// Design §3.1: missing tracks inside a playlist (「歌单」).
///
/// A playlist keeps its missing tracks listed in the same greyed style as the
/// 收藏 tab, sunk below the playable rows in a fixed tail. They don't play,
/// don't join queues, only offer「从歌单移除」, never lend their cover art, and
/// still count towards the「{N} 首」total.
class _Seeded {
  _Seeded(this.db, this.playlistId, this.ids);

  final AppDatabase db;
  final String playlistId;

  /// [playableA, missing, playableB] — the missing one sits in the middle of
  /// the stored order so sinking to the tail is observable.
  final List<String> ids;

  String get playableA => ids[0];
  String get missingId => ids[1];
  String get playableB => ids[2];
}

Future<_Seeded> _seeded() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await DemoSeeder(db).seedIfNeeded();
  final ids = DemoData.tracks.take(3).map((track) => track.id).toList();
  await (db.update(db.tracks)..where((t) => t.id.equals(ids[1]))).write(
    const TracksCompanion(missing: Value(true)),
  );
  final store = PlaylistStore(db);
  final playlistId = await store.createPlaylist('通勤');
  for (final id in ids) {
    await store.addTrack(playlistId, id);
  }
  return _Seeded(db, playlistId, ids);
}

Future<List<String>> _storedOrder(AppDatabase db, String playlistId) async {
  final items =
      await (db.select(db.playlistItems)
            ..where((item) => item.playlistId.equals(playlistId))
            ..orderBy([(item) => OrderingTerm.asc(item.position)]))
          .get();
  return [for (final item in items) item.trackId];
}

Future<void> _pumpApp(WidgetTester tester, AppDatabase db) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MyMediaApp(),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

Future<void> _openLibraryTab(WidgetTester tester, String tab) async {
  await tester.tap(find.text('曲库').first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tab));
  await tester.pumpAndSettle();
}

Future<void> _openPlaylistDetail(WidgetTester tester) async {
  await _openLibraryTab(tester, '歌单');
  await tester.tap(find.text('通勤'));
  await tester.pumpAndSettle();
}

Future<void> _disposeApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
  await tester.pump(const Duration(milliseconds: 400));
  await db.close();
}

Finder _item(String id) => find.byKey(ValueKey('playlist-item-$id'));

Finder _tileIn(Finder item) =>
    find.descendant(of: item, matching: find.byType(TrackTile));

PlayerViewState _player(WidgetTester tester) {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MyMediaApp)),
  );
  return container.read(playerControllerProvider);
}

void main() {
  testWidgets('missing playlist rows grey out, sink last, count in the total', (
    tester,
  ) async {
    final seeded = await _seeded();
    await _pumpApp(tester, seeded.db);
    await _openPlaylistDetail(tester);

    // Count includes every row, missing included.
    expect(find.text('通勤 · 3 首'), findsOneWidget);

    final missingItem = _item(seeded.missingId);
    final playableA = _item(seeded.playableA);
    final playableB = _item(seeded.playableB);

    // Same grey style as the 收藏 tab: 40% opacity desaturated cover + pill.
    expect(
      find.descendant(of: missingItem, matching: find.byType(ColorFiltered)),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<Opacity>(
            find.descendant(of: missingItem, matching: find.byType(Opacity)),
          )
          .where((widget) => widget.opacity == 0.4),
      isNotEmpty,
    );
    expect(
      find.descendant(
        of: missingItem,
        matching: find.byType(MissingBadge),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: playableA, matching: find.byType(MissingBadge)),
      findsNothing,
    );

    // Sunk below the playable rows even though stored in the middle.
    final yA = tester.getTopLeft(playableA).dy;
    final yB = tester.getTopLeft(playableB).dy;
    final yMissing = tester.getTopLeft(missingItem).dy;
    expect(yA, lessThan(yB));
    expect(yB, lessThan(yMissing));

    // The grey tail is not a drag handle; playable rows are.
    expect(
      tester.widget(missingItem),
      isNot(isA<ReorderableDelayedDragStartListener>()),
    );
    expect(
      tester.widget(playableA),
      isA<ReorderableDelayedDragStartListener>(),
    );

    // No favourite toggle and no「从曲库移除」offered on the grey row.
    expect(
      find.descendant(of: missingItem, matching: find.byTooltip('收藏')),
      findsNothing,
    );
    expect(
      find.descendant(of: missingItem, matching: find.byTooltip('取消收藏')),
      findsNothing,
    );

    await _disposeApp(tester, seeded.db);
  });

  testWidgets('播放全部 queues only playable tracks and toasts how many skipped', (
    tester,
  ) async {
    final seeded = await _seeded();
    await _pumpApp(tester, seeded.db);
    await _openPlaylistDetail(tester);

    await tester.tap(find.text('播放全部'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      _player(tester).queue.map((track) => track.id).toList(),
      [seeded.playableA, seeded.playableB],
    );
    expect(_player(tester).index, 0);
    expect(find.text('已跳过 1 首源中已不存在的歌'), findsOneWidget);

    await _disposeApp(tester, seeded.db);
  });

  testWidgets('tapping a playable row queues playable only; missing only toasts', (
    tester,
  ) async {
    final seeded = await _seeded();
    await _pumpApp(tester, seeded.db);
    await _openPlaylistDetail(tester);

    // Playable row: queue never includes the missing track.
    await tester.tap(_tileIn(_item(seeded.playableB)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final state = _player(tester);
    expect(state.queue.map((track) => track.id).toList(), [
      seeded.playableA,
      seeded.playableB,
    ]);
    expect(state.index, 1);
    expect(state.currentTrack?.id, seeded.playableB);
    expect(find.text('已跳过 1 首源中已不存在的歌'), findsOneWidget);

    // Missing row: toast only, playback state untouched.
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(_tileIn(_item(seeded.missingId)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('这首歌在源里已经不存在了'), findsOneWidget);
    expect(_player(tester).currentTrack?.id, seeded.playableB);
    expect(_player(tester).queue.map((track) => track.id).toList(), [
      seeded.playableA,
      seeded.playableB,
    ]);

    await _disposeApp(tester, seeded.db);
  });

  testWidgets('missing row menu offers only 从歌单移除 and keeps the library', (
    tester,
  ) async {
    final seeded = await _seeded();
    await _pumpApp(tester, seeded.db);
    await _openPlaylistDetail(tester);

    final missingItem = _item(seeded.missingId);
    await tester.tap(
      find.descendant(of: missingItem, matching: find.byTooltip('歌曲操作')),
    );
    await tester.pumpAndSettle();

    expect(find.text('从歌单移除'), findsOneWidget);
    expect(find.text('从曲库移除'), findsNothing);
    expect(find.text('立即播放'), findsNothing);
    expect(find.text('下一首播放'), findsNothing);
    expect(find.text('加入队列'), findsNothing);
    expect(find.text('添加到歌单…'), findsNothing);

    await tester.tap(find.text('从歌单移除'));
    await tester.pumpAndSettle();

    // Only the playlist reference goes away; the track itself stays in the
    // library (still flagged missing).
    expect(await _storedOrder(seeded.db, seeded.playlistId), [
      seeded.playableA,
      seeded.playableB,
    ]);
    final rows = await seeded.db.getTracks();
    expect(rows.map((row) => row.id).toSet().contains(seeded.missingId), isTrue);
    expect(
      rows.firstWhere((row) => row.id == seeded.missingId).missing,
      isTrue,
    );
    expect(find.text('已移除'), findsOneWidget);
    expect(find.text('撤销'), findsOneWidget);

    // Undo puts the reference back.
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await _storedOrder(seeded.db, seeded.playlistId), seeded.ids);

    await _disposeApp(tester, seeded.db);
  });

  testWidgets('reorder only moves playable rows; the grey tail stays last', (
    tester,
  ) async {
    final seeded = await _seeded();
    await _pumpApp(tester, seeded.db);
    await _openPlaylistDetail(tester);

    // Drag the first playable row far down, past both the other playable row
    // and the grey tail.
    final firstItem = _item(seeded.playableA);
    final gesture = await tester.startGesture(tester.getCenter(firstItem));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();

    // Playable rows swapped; the missing row stayed pinned at the tail.
    expect(await _storedOrder(seeded.db, seeded.playlistId), [
      seeded.playableB,
      seeded.playableA,
      seeded.missingId,
    ]);
    expect(
      tester.getTopLeft(_item(seeded.missingId)).dy,
      greaterThan(tester.getTopLeft(_item(seeded.playableA)).dy),
    );

    await _disposeApp(tester, seeded.db);
  });

  testWidgets('playlist covers use playable tracks only on home and 曲库', (
    tester,
  ) async {
    final seeded = await _seeded();
    await _pumpApp(tester, seeded.db);

    Finder coverNamed(String name) => find.byWidgetPredicate(
      (widget) => widget is PlaylistCover && widget.name == name,
    );

    // Home 我的歌单 shelf: missing track lends no cover art.
    expect(coverNamed('通勤'), findsOneWidget);
    expect(
      tester.widget<PlaylistCover>(coverNamed('通勤')).tracks.map((t) => t.id),
      [seeded.playableA, seeded.playableB],
    );
    expect(find.text('3 首'), findsWidgets);

    // 曲库 · 歌单 tab: same cover rule, count still all rows.
    await _openLibraryTab(tester, '歌单');
    expect(coverNamed('通勤'), findsOneWidget);
    expect(
      tester.widget<PlaylistCover>(coverNamed('通勤')).tracks.map((t) => t.id),
      [seeded.playableA, seeded.playableB],
    );
    expect(find.text('3 首'), findsOneWidget);

    await _disposeApp(tester, seeded.db);
  });
}
