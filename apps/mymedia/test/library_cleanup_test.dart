import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/ids.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/library_cleanup_service.dart';
import 'package:mymedia/data/library_service.dart';
import 'package:mymedia/data/metadata_service.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/data/video_library_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/scan.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:path/path.dart' as p;

const _accountId = 'src-1';
const _config = SourceConfig(
  id: _accountId,
  kind: SourceKind.webdav,
  label: '测试源',
);

class _FakeSource implements MediaSource {
  _FakeSource(this.children, {this.failing = const <String>{}});

  final Map<String, List<MediaItem>> children;
  final Set<String> failing;

  @override
  String get id => _accountId;

  @override
  SourceKind get kind => SourceKind.webdav;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async {
    if (failing.contains(path)) {
      throw SourceException('目录不可达：$path');
    }
    return children[path] ?? const <MediaItem>[];
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) => throw UnimplementedError();

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async =>
      const <MediaItem>[];

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<String?> readText(MediaItem item) async => null;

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

MediaItem _entry(String path, MediaType type) {
  return MediaItem(
    id: stableMediaId(_accountId, path),
    accountId: _accountId,
    path: path,
    name: p.basename(path),
    type: type,
  );
}

MediaItem _folder(String path) => _entry(path, MediaType.folder);
MediaItem _audio(String path) => _entry(path, MediaType.audio);
MediaItem _video(String path) => _entry(path, MediaType.video);

LibraryService _audioService(AppDatabase db, _FakeSource source) {
  return LibraryService(db, _FakeSourceService(source), MetadataService());
}

VideoLibraryService _videoService(AppDatabase db, _FakeSource source) {
  return VideoLibraryService(db, _FakeSourceService(source));
}

TracksCompanion _track(String id, {DateTime? lastSeenAt}) {
  return TracksCompanion.insert(
    id: id,
    accountId: _accountId,
    path: '/$id.flac',
    title: id,
    lastSeenAt: Value(lastSeenAt),
  );
}

VideosCompanion _videoRow(String id, {DateTime? lastSeenAt}) {
  return VideosCompanion.insert(
    id: id,
    accountId: _accountId,
    path: '/$id.mp4',
    title: id,
    lastSeenAt: Value(lastSeenAt),
  );
}

VideoProgressCompanion _progress(String id) {
  return VideoProgressCompanion.insert(
    id: id,
    accountId: _accountId,
    path: '/$id.mp4',
    title: id,
    positionMs: const Value(30000),
  );
}

Future<void> _seedPlaylist(AppDatabase db, List<String> trackIds) async {
  await db
      .into(db.playlists)
      .insert(PlaylistsCompanion.insert(id: 'pl-1', name: '通勤'));
  var position = 0;
  for (final trackId in trackIds) {
    await db
        .into(db.playlistItems)
        .insert(
          PlaylistItemsCompanion.insert(
            playlistId: 'pl-1',
            trackId: trackId,
            position: position++,
          ),
        );
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedStaleTracks() async {
    await db.upsertTracks([
      _track('gone', lastSeenAt: DateTime(2026, 1, 1)),
      _track('legacy'),
    ]);
  }

  Future<void> seedStaleVideos() async {
    await db.upsertVideos([
      _videoRow('gone', lastSeenAt: DateTime(2026, 1, 1)),
      _videoRow('legacy'),
    ]);
    await db.upsertVideoProgress(_progress('gone'));
    await db.upsertVideoProgress(_progress('legacy'));
  }

  group('scan markers', () {
    test(
      'a completed audio scan that saw nothing records the marker but deletes nothing',
      () async {
        await seedStaleTracks();
        final source = _FakeSource({'/': const <MediaItem>[]});

        final result = await _audioService(db, source).scan(_config);

        expect(result.tracks, 0);
        expect(result.directories, 1);
        expect(result.removed, 0);
        expect((await db.getTracks()).length, 2);
        expect(
          await db.lastScanStartedAt(_accountId, ScanMedia.audio),
          isNotNull,
        );
        // Audio and video roots are scanned independently.
        expect(await db.lastScanStartedAt(_accountId, ScanMedia.video), isNull);
      },
    );

    test(
      'a completed video scan that saw nothing records the video marker only',
      () async {
        await seedStaleVideos();
        final source = _FakeSource({'/': const <MediaItem>[]});

        final result = await _videoService(db, source).scan(_config);

        expect(result.videos, 0);
        expect(result.removed, 0);
        expect((await db.getVideos()).length, 2);
        expect(
          await db.lastScanStartedAt(_accountId, ScanMedia.video),
          isNotNull,
        );
        expect(await db.lastScanStartedAt(_accountId, ScanMedia.audio), isNull);
      },
    );

    test('a cancelled scan does not move the marker', () async {
      await seedStaleTracks();
      final source = _FakeSource({
        '/': [_audio('/a.flac')],
      });

      await _audioService(
        db,
        source,
      ).scan(_config, isCancelled: () => true);

      expect(await db.lastScanStartedAt(_accountId, ScanMedia.audio), isNull);
    });

    test('a scan that fails midway does not move the marker', () async {
      await seedStaleTracks();
      final source = _FakeSource(
        {
          '/': [_folder('/sub')],
        },
        failing: {'/sub'},
      );

      await expectLater(
        _audioService(db, source).scan(_config),
        throwsA(isA<SourceException>()),
      );

      expect(await db.lastScanStartedAt(_accountId, ScanMedia.audio), isNull);
    });
  });

  group('manual stale cleanup', () {
    test('nothing is stale before the source has completed a scan', () async {
      await seedStaleTracks();
      await seedStaleVideos();
      final cleanup = LibraryCleanupService(db);

      expect((await cleanup.countStale(_accountId)).total, 0);

      final removed = await cleanup.cleanupStale(_accountId);
      expect(removed.total, 0);
      expect((await db.getTracks()).length, 2);
      expect((await db.getVideos()).length, 2);
    });

    test(
      'an emptied source becomes cleanable after a 0-entry scan completes',
      () async {
        await seedStaleTracks();
        final source = _FakeSource({'/': const <MediaItem>[]});
        await _audioService(db, source).scan(_config);
        final cleanup = LibraryCleanupService(db);

        final count = await cleanup.countStale(_accountId);
        expect(count.tracks, 2);
        expect(count.videos, 0);
        expect(count.total, 2);

        final removed = await cleanup.cleanupStale(_accountId);
        expect(removed.tracks, 2);
        expect(removed.videos, 0);
        expect(await db.getTracks(), isEmpty);
        expect((await cleanup.countStale(_accountId)).total, 0);
      },
    );

    test(
      'manual cleanup removes stale videos together with their resume progress',
      () async {
        await seedStaleVideos();
        final source = _FakeSource({'/': const <MediaItem>[]});
        await _videoService(db, source).scan(_config);
        final cleanup = LibraryCleanupService(db);

        expect((await cleanup.countStale(_accountId)).videos, 2);

        final removed = await cleanup.cleanupStale(_accountId);
        expect(removed.videos, 2);
        expect(await db.getVideos(), isEmpty);
        expect(await db.watchVideoProgress().first, isEmpty);
      },
    );

    test(
      'favourited tracks survive manual cleanup and keep their playlist references',
      () async {
        await seedStaleTracks();
        await db.toggleFavorite('gone');
        await _seedPlaylist(db, ['gone', 'legacy']);
        final source = _FakeSource({'/': const <MediaItem>[]});
        await _audioService(db, source).scan(_config);
        final cleanup = LibraryCleanupService(db);

        // The favourite is missing too, but it is never counted as removable.
        expect((await cleanup.countStale(_accountId)).tracks, 1);

        final removed = await cleanup.cleanupStale(_accountId);
        expect(removed.tracks, 1);
        expect(
          (await db.getTracks()).map((row) => row.id).toSet(),
          {'gone'},
        );
        final items = await db.select(db.playlistItems).get();
        expect(items.map((row) => row.trackId).toSet(), {'gone'});
        // An emptied playlist is kept.
        expect(await db.select(db.playlists).get(), hasLength(1));
      },
    );

    test('a track whose lastSeenAt equals the scan start is not stale', () async {
      final marker = DateTime(2026, 6, 1, 12);
      await db.recordScanMarker(
        accountId: _accountId,
        media: ScanMedia.audio,
        startedAt: marker,
      );
      await db.upsertTracks([
        _track('seen', lastSeenAt: marker),
        _track('older', lastSeenAt: marker.subtract(const Duration(seconds: 1))),
        _track('legacy'),
      ]);

      final count = await LibraryCleanupService(db).countStale(_accountId);
      expect(count.tracks, 2);
    });
  });

  group('scan cleanup linkage', () {
    test('a scan that saw tracks drops playlist references of removed ones', () async {
      await seedStaleTracks();
      await _seedPlaylist(db, ['gone', 'legacy']);
      final source = _FakeSource({
        '/': [_audio('/a.flac')],
      });

      final result = await _audioService(db, source).scan(_config);

      expect(result.removed, 2);
      expect(
        (await db.getTracks()).map((row) => row.path).toSet(),
        {'/a.flac'},
      );
      expect(await db.select(db.playlistItems).get(), isEmpty);
      // An emptied playlist is kept.
      expect(await db.select(db.playlists).get(), hasLength(1));
    });

    test(
      'a stale favourite survives scan cleanup and is not reported as removed',
      () async {
        await db.upsertTracks([
          _track('fav', lastSeenAt: DateTime(2026, 1, 1)),
          _track('gone', lastSeenAt: DateTime(2026, 1, 1)),
        ]);
        await db.toggleFavorite('fav');
        final source = _FakeSource({
          '/': [_audio('/a.flac')],
        });

        final result = await _audioService(db, source).scan(_config);

        expect(result.removed, 1);
        expect(
          (await db.getTracks()).map((row) => row.id).toSet(),
          {'fav', stableMediaId(_accountId, '/a.flac')},
        );
        final cleanup = LibraryCleanupService(db);
        expect((await cleanup.countStale(_accountId)).tracks, 0);
      },
    );

    test(
      'a scan that saw videos removes stale videos and their resume progress',
      () async {
        await seedStaleVideos();
        final source = _FakeSource({
          '/': [_video('/a.mp4')],
        });

        final result = await _videoService(db, source).scan(_config);

        expect(result.removed, 2);
        final videos = await db.getVideos();
        expect(videos.map((row) => row.path).toSet(), {'/a.mp4'});
        // Resume progress of the removed videos is gone; the fresh video has
        // never been played, so no progress remains at all.
        expect(await db.watchVideoProgress().first, isEmpty);
      },
    );
  });
}
