import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('stores sources, tracks, favorites and settings', () async {
    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'source-1',
        kind: 'openList',
        label: 'Test OpenList',
        baseUrl: const Value('http://localhost:5244'),
        rootPath: const Value('/Music'),
      ),
    );
    await db.upsertTracks([
      TracksCompanion.insert(
        id: 'track-1',
        accountId: 'source-1',
        path: '/Music/a.flac',
        title: 'A',
        artist: const Value('Artist'),
        album: const Value('Album'),
      ),
    ]);

    final source = await db.getSource('source-1');
    expect(source?.label, 'Test OpenList');
    expect(source?.toDomain().rootPath, '/Music');

    final tracks = await db.getTracks();
    expect(tracks.length, 1);
    expect(tracks.single.toDomain().displayArtist, 'Artist');

    await db.toggleFavorite('track-1');
    expect(await db.isFavorite('track-1'), isTrue);
    await db.toggleFavorite('track-1');
    expect(await db.isFavorite('track-1'), isFalse);

    await db.setSetting('themeMode', 'light');
    expect(await db.getSetting('themeMode'), 'light');
  });

  test('upserting the same track id updates it', () async {
    await db.upsertTracks([
      TracksCompanion.insert(
        id: 'track-1',
        accountId: 'source-1',
        path: '/Music/a.flac',
        title: 'Old',
      ),
    ]);
    await db.upsertTracks([
      TracksCompanion.insert(
        id: 'track-1',
        accountId: 'source-1',
        path: '/Music/a.flac',
        title: 'New',
      ),
    ]);

    final tracks = await db.getTracks();
    expect(tracks.length, 1);
    expect(tracks.single.title, 'New');
  });
}
