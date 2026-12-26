import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/data/playlist_store.dart';

void main() {
  late AppDatabase db;
  late PlaylistStore store;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.upsertTracks(DemoData.tracks.map(trackCompanion).toList());
    store = PlaylistStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('creates playlists in order, trims names and defaults blank ones', () async {
    final first = await store.createPlaylist('  跑步  ');
    final second = await store.createPlaylist('   ');

    final playlists = await store.watchPlaylists().first;
    expect(playlists.map((p) => p.name).toList(), ['跑步', '未命名歌单']);
    expect(playlists.map((p) => p.id).toList(), [first, second]);
    expect(playlists.every((p) => p.trackIds.isEmpty), isTrue);
  });

  test('adding a track appends in order and never duplicates', () async {
    final id = await store.createPlaylist('通勤');
    final first = DemoData.tracks[0].id;
    final second = DemoData.tracks[1].id;

    expect(await store.addTrack(id, first), isTrue);
    expect(await store.addTrack(id, second), isTrue);
    expect(await store.addTrack(id, first), isFalse);

    final playlist = (await store.watchPlaylists().first).single;
    expect(playlist.trackIds, [first, second]);
    final items = await db.select(db.playlistItems).get();
    expect(items, hasLength(2));
    expect(items.map((item) => item.position).toList(), [0, 1]);
  });

  test('reorder rewrites positions and survives a re-read', () async {
    final id = await store.createPlaylist('歌单');
    final ids = DemoData.tracks.take(3).map((track) => track.id).toList();
    for (final trackId in ids) {
      await store.addTrack(id, trackId);
    }

    await store.reorder(id, [ids[2], ids[0], ids[1]]);

    final playlist = (await store.watchPlaylists().first).single;
    expect(playlist.trackIds, [ids[2], ids[0], ids[1]]);
    final items = await db.select(db.playlistItems).get();
    final byTrack = {for (final item in items) item.trackId: item.position};
    expect(byTrack[ids[2]], 0);
    expect(byTrack[ids[0]], 1);
    expect(byTrack[ids[1]], 2);
  });

  test('remove returns the old position and restore puts the track back', () async {
    final id = await store.createPlaylist('歌单');
    final ids = DemoData.tracks.take(3).map((track) => track.id).toList();
    for (final trackId in ids) {
      await store.addTrack(id, trackId);
    }

    final position = await store.removeTrack(id, ids[1]);
    expect(position, 1);
    expect(
      (await store.watchPlaylists().first).single.trackIds,
      [ids[0], ids[2]],
    );
    expect(await store.removeTrack(id, ids[1]), isNull);

    await store.restoreTrack(id, ids[1], position!);
    expect((await store.watchPlaylists().first).single.trackIds, ids);
  });

  test('rename trims; delete drops items but keeps the tracks', () async {
    final id = await store.createPlaylist('旧名');
    final trackId = DemoData.tracks.first.id;
    await store.addTrack(id, trackId);

    await store.renamePlaylist(id, '  新名 ');
    expect((await store.watchPlaylists().first).single.name, '新名');

    await store.deletePlaylist(id);
    expect(await store.watchPlaylists().first, isEmpty);
    expect(await db.select(db.playlistItems).get(), isEmpty);
    expect(
      (await db.getTracks()).map((track) => track.id),
      contains(trackId),
    );
  });

  test('a stale track cleanup clears playlist references and keeps the playlist', () async {
    final id = await store.createPlaylist('歌单');
    final trackId = DemoData.tracks.first.id;
    await store.addTrack(id, trackId);

    final scanStartedAt = DateTime.now().add(const Duration(minutes: 1));
    final deleted = await db.deleteStaleTracks(DemoData.sourceId, scanStartedAt);
    expect(deleted, DemoData.tracks.length);

    expect(await db.select(db.playlistItems).get(), isEmpty);
    final playlists = await store.watchPlaylists().first;
    expect(playlists.single.id, id);
    expect(playlists.single.trackIds, isEmpty);
  });
}
