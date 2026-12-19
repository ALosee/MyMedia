import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';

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
        kind: 'webdav',
        label: 'Test WebDAV',
        baseUrl: const Value('http://localhost:5244/dav'),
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
    expect(source?.label, 'Test WebDAV');
    expect(source?.toDomain().kind, SourceKind.webdav);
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

  test('stores kind-specific options as JSON and maps them back', () async {
    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'smb-1',
        kind: 'smb',
        label: 'NAS',
        baseUrl: const Value('192.168.1.10'),
        username: const Value('alice'),
        configJson: Value(
          encodeSourceOptions({
            SourceOptionKeys.smbShare: 'Media',
            SourceOptionKeys.smbDomain: 'HOME',
          }),
        ),
      ),
    );

    final kind = (await db.getSource('smb-1'))!.toDomain();
    expect(kind.kind, SourceKind.smb);
    expect(kind.share, 'Media');
    expect(kind.smbDomain, 'HOME');
    expect(kind.insecureTls, isFalse);
    expect(decodeSourceOptions(null), isEmpty);
    expect(decodeSourceOptions('not-json'), isEmpty);
  });

  test('normalizes source paths', () {
    expect(normalizeSourcePath(null), '/');
    expect(normalizeSourcePath(''), '/');
    expect(normalizeSourcePath('Music/Album/'), '/Music/Album');
    expect(normalizeSourcePath('\\Music\\'), '/Music');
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
