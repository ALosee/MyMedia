import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/ids.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/library_service.dart';
import 'package:mymedia/data/metadata_service.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:path/path.dart' as p;

const _accountId = 'src-missing';
const _config = SourceConfig(
  id: _accountId,
  kind: SourceKind.webdav,
  label: '缺失测试源',
);

class _FakeSource implements MediaSource {
  _FakeSource(this.children);

  final Map<String, List<MediaItem>> children;

  @override
  String get id => _accountId;

  @override
  SourceKind get kind => SourceKind.webdav;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async {
    return children[path] ?? const <MediaItem>[];
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) => throw UnimplementedError();

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    return const <MediaItem>[];
  }

  @override
  Future<void> dispose() async {}
}

class _FakeSourceService implements SourceService {
  _FakeSourceService(this.source);

  final MediaSource source;

  @override
  Future<MediaSource> sourceFor(String accountId) async => source;

  @override
  Future<void> evict(String accountId) async {}

  @override
  Future<void> dispose() async {}
}

MediaItem _audio(String path) {
  return MediaItem(
    id: stableMediaId(_accountId, path),
    accountId: _accountId,
    path: path,
    name: p.basename(path),
    type: MediaType.audio,
  );
}

String get _favId => stableMediaId(_accountId, '/fav.flac');

LibraryService _service(AppDatabase db, _FakeSource source) {
  return LibraryService(db, _FakeSourceService(source), MetadataService());
}

void main() {
  group('missing favourite tracks', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.upsertTracks([
        TracksCompanion.insert(
          id: _favId,
          accountId: _accountId,
          path: '/fav.flac',
          title: 'Fav',
          lastSeenAt: Value(DateTime(2026, 1, 1)),
        ),
        TracksCompanion.insert(
          id: 'gone-1',
          accountId: _accountId,
          path: '/gone.flac',
          title: 'Gone',
          lastSeenAt: Value(DateTime(2026, 1, 1)),
        ),
      ]);
      await db
          .into(db.favorites)
          .insert(FavoritesCompanion.insert(trackId: _favId));
      await db
          .into(db.playlists)
          .insert(PlaylistsCompanion.insert(id: 'pl-1', name: '我的列表'));
      await db
          .into(db.playlistItems)
          .insert(
            PlaylistItemsCompanion.insert(
              playlistId: 'pl-1',
              trackId: _favId,
              position: 0,
            ),
          );
      await db
          .into(db.playlistItems)
          .insert(
            PlaylistItemsCompanion.insert(
              playlistId: 'pl-1',
              trackId: 'gone-1',
              position: 1,
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'stale favourite is flagged missing and kept; others are deleted',
      () async {
        final source = _FakeSource({
          '/': [_audio('/seen.flac')],
        });

        final result = await _service(db, source).scan(_config);

        expect(result.tracks, 1);
        expect(result.removed, 1);

        final rows = await db.getTracks();
        final byId = {for (final row in rows) row.id: row};
        expect(byId.keys.toSet(), {
          _favId,
          stableMediaId(_accountId, '/seen.flac'),
        });
        expect(byId[_favId]!.missing, isTrue);
        expect(byId[stableMediaId(_accountId, '/seen.flac')]!.missing, isFalse);

        // The deleted track's playlist reference is gone, the playlist and the
        // favourite's reference stay.
        final items = await (db.select(db.playlistItems)).get();
        expect(items.map((item) => item.trackId).toList(), [_favId]);
        final playlists = await (db.select(db.playlists)).get();
        expect(playlists.single.id, 'pl-1');
      },
    );

    test(
      'a later scan that sees the file again clears the missing flag',
      () async {
        final gone = _FakeSource({
          '/': [_audio('/seen.flac')],
        });
        await _service(db, gone).scan(_config);

        final back = _FakeSource({
          '/': [_audio('/seen.flac'), _audio('/fav.flac')],
        });
        await _service(db, back).scan(_config);

        final rows = await db.getTracks();
        final fav = rows.firstWhere((row) => row.id == _favId);
        expect(fav.missing, isFalse);
      },
    );

    test(
      'removing a missing favourite deletes the track, its favourite mark and '
      'playlist references, keeping the empty playlist',
      () async {
        final source = _FakeSource({
          '/': [_audio('/seen.flac')],
        });
        await _service(db, source).scan(_config);
        expect(
          (await db.getTracks()).firstWhere((row) => row.id == _favId).missing,
          isTrue,
        );

        await _service(db, source).removeTrack(_favId);

        expect(
          (await db.getTracks()).any((row) => row.id == _favId),
          isFalse,
        );
        expect(await db.isFavorite(_favId), isFalse);
        expect(await db.select(db.playlistItems).get(), isEmpty);
        expect((await db.select(db.playlists).get()).single.id, 'pl-1');
      },
    );
  });

  test('migrates v5 tracks with missing defaulting to false', () async {
    final db = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE tracks (
              id TEXT NOT NULL PRIMARY KEY,
              account_id TEXT NOT NULL,
              path TEXT NOT NULL,
              size INTEGER NULL,
              mtime INTEGER NULL,
              title TEXT NOT NULL,
              artist TEXT NULL,
              album TEXT NULL,
              album_artist TEXT NULL,
              track_no INTEGER NULL,
              disc_no INTEGER NULL,
              year INTEGER NULL,
              duration_ms INTEGER NULL,
              format TEXT NULL,
              bitrate INTEGER NULL,
              sample_rate INTEGER NULL,
              cover_path TEXT NULL,
              metadata_state TEXT NOT NULL DEFAULT 'pending',
              media_type TEXT NOT NULL DEFAULT 'audio',
              last_seen_at INTEGER NULL
            )
          ''');
          raw.execute(
            "INSERT INTO tracks (id, account_id, path, title) "
            "VALUES ('t-old', 's-1', '/old.flac', 'Old')",
          );
          raw.execute('PRAGMA user_version = 5');
        },
      ),
    );
    addTearDown(db.close);

    final rows = await db.getTracks();
    expect(rows.single.id, 't-old');
    expect(rows.single.missing, isFalse);
  });
}
