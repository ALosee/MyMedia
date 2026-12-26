import 'dart:io';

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
import 'package:mymedia/domain/track.dart';

/// Evaluator acceptance locks for slice B / C (v0.3.0).
///
/// `playlist_test.dart` runs on an in-memory database and only re-reads the
/// same connection, so it cannot prove 「重启仍在」. This file reopens a real
/// SQLite file with a brand-new [AppDatabase] + [PlaylistStore] and checks
/// the playlist (name, order, removed track) is still there.
///
/// It also locks the flight-mode page-level error contract: when the data
/// streams fail with a network error the app renders the fixed 「连接超时」
/// copy with a working 「重试」 button instead of a blank page.
void main() {
  test('歌单：新建 → 加曲 → 重排 → 删曲 → 重启后仍在', () async {
    final dir = Directory.systemTemp.createTempSync('mymedia_playlist_restart_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    final file = File('${dir.path}/mymedia.sqlite');
    AppDatabase open() => AppDatabase.forTesting(NativeDatabase(file));

    var db = open();
    await db.upsertTracks(DemoData.tracks.map(trackCompanion).toList());
    final ids = DemoData.tracks.take(3).map((track) => track.id).toList();

    final store = PlaylistStore(db);
    final playlistId = await store.createPlaylist('  通勤  ');
    for (final id in ids) {
      expect(await store.addTrack(playlistId, id), isTrue);
    }
    await store.reorder(playlistId, [ids[2], ids[0], ids[1]]);
    // ids[0] sits at position 1 after the reorder.
    expect(await store.removeTrack(playlistId, ids[0]), 1);
    await db.close();

    // "Restart": a brand-new database object and store over the same file.
    db = open();
    addTearDown(db.close);
    final reopened = PlaylistStore(db);
    final playlists = await reopened.watchPlaylists().first;
    expect(playlists, hasLength(1));
    expect(playlists.single.id, playlistId);
    expect(playlists.single.name, '通勤');
    expect(playlists.single.trackIds, [ids[2], ids[1]]);

    // Adding after the restart still appends at the end.
    expect(await reopened.addTrack(playlistId, ids[0]), isTrue);
    expect((await reopened.watchPlaylists().first).single.trackIds, [
      ids[2],
      ids[1],
      ids[0],
    ]);
  });

  testWidgets('飞行模式式加载失败：首页不白屏，显示「连接超时」+「重试」且可重试', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var trackAttempts = 0;
    var sourceAttempts = 0;
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          tracksProvider.overrideWith((ref) {
            trackAttempts++;
            return Stream<List<Track>>.error(
              const SocketException('Failed host lookup'),
            );
          }),
          sourcesProvider.overrideWith((ref) {
            sourceAttempts++;
            return Stream.error(const SocketException('Failed host lookup'));
          }),
        ],
        child: const MyMediaApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    // Not a blank page: both failed sections show the fixed copy + retry.
    expect(find.text('连接超时'), findsWidgets);
    expect(find.text('检查网络，确认设备在当前网络里，再试一次'), findsWidgets);
    expect(find.widgetWithText(FilledButton, '重试'), findsWidgets);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.textContaining('Failed host lookup'), findsNothing);
    expect(sourceAttempts, greaterThan(0));

    await tester.tap(find.widgetWithText(FilledButton, '重试').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(trackAttempts, greaterThan(1));

    // The library page shows the same page-level error state with retry.
    await tester.tap(find.text('曲库').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(FilledButton, '重试'), findsWidgets);
    expect(find.textContaining('SocketException'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
