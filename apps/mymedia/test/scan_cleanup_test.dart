import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/ids.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/library_service.dart';
import 'package:mymedia/data/metadata_service.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/data/video_library_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:path/path.dart' as p;

const _accountId = 'src-1';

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
  Future<StreamInfo> resolve(MediaItem item) {
    throw UnimplementedError();
  }

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    return const <MediaItem>[];
  }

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

const _config = SourceConfig(
  id: _accountId,
  kind: SourceKind.webdav,
  label: '测试源',
);

LibraryService _audioService(AppDatabase db, _FakeSource source) {
  return LibraryService(db, _FakeSourceService(source), MetadataService());
}

VideoLibraryService _videoService(AppDatabase db, _FakeSource source) {
  return VideoLibraryService(db, _FakeSourceService(source));
}

TracksCompanion _track(String id, String path, {DateTime? lastSeenAt}) {
  return TracksCompanion.insert(
    id: id,
    accountId: _accountId,
    path: path,
    title: id,
    lastSeenAt: Value(lastSeenAt),
  );
}

VideosCompanion _videoRow(String id, String path, {DateTime? lastSeenAt}) {
  return VideosCompanion.insert(
    id: id,
    accountId: _accountId,
    path: path,
    title: id,
    lastSeenAt: Value(lastSeenAt),
  );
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
      _track('gone', '/gone.flac', lastSeenAt: DateTime(2026, 1, 1)),
      _track('legacy', '/legacy.flac'),
    ]);
  }

  Future<void> seedStaleVideos() async {
    await db.upsertVideos([
      _videoRow('gone', '/gone.mp4', lastSeenAt: DateTime(2026, 1, 1)),
      _videoRow('legacy', '/legacy.mp4'),
    ]);
  }

  group('audio scan cleanup', () {
    test(
      'removes tracks the scan no longer sees, including NULL lastSeenAt',
      () async {
        await seedStaleTracks();
        final source = _FakeSource({
          '/': [_audio('/a.flac'), _audio('/b.flac')],
        });

        final result = await _audioService(db, source).scan(_config);

        expect(result.tracks, 2);
        expect(result.directories, 1);
        expect(result.removed, 2);

        final rows = await db.getTracks();
        expect(rows.map((row) => row.path).toSet(), {'/a.flac', '/b.flac'});
        expect(rows.every((row) => row.lastSeenAt != null), isTrue);
        // Every row written by one scan shares the same scanStartedAt.
        expect(rows[0].lastSeenAt, rows[1].lastSeenAt);
      },
    );

    test('keeps tracks seen at or after the scan start', () async {
      final future = DateTime.now().add(const Duration(days: 1));
      await db.upsertTracks([
        _track('fresh', '/fresh.flac', lastSeenAt: future),
        // Same id the scan will write for '/a.flac', so re-seeing it updates
        // this row's lastSeenAt instead of inserting a second row.
        _track(
          stableMediaId(_accountId, '/a.flac'),
          '/a.flac',
          lastSeenAt: DateTime(2026, 1, 1),
        ),
      ]);
      final source = _FakeSource({
        '/': [_audio('/a.flac')],
      });

      final result = await _audioService(db, source).scan(_config);

      expect(result.removed, 0);
      final paths = (await db.getTracks()).map((row) => row.path).toSet();
      // 'fresh' is not older than the scan start, so it survives; 'scanned'
      // was re-seen with lastSeenAt == scanStartedAt, so it survives too.
      expect(paths, {'/fresh.flac', '/a.flac'});
    });

    test(
      'cancelled before the first directory leaves the library untouched',
      () async {
        await seedStaleTracks();
        final source = _FakeSource({
          '/': [_audio('/a.flac')],
        });

        final result = await _audioService(
          db,
          source,
        ).scan(_config, isCancelled: () => true);

        expect(result.tracks, 0);
        expect(result.directories, 0);
        expect(result.removed, 0);
        expect((await db.getTracks()).length, 2);
      },
    );

    test('cancelled mid-scan leaves the library untouched', () async {
      await seedStaleTracks();
      final source = _FakeSource({
        '/': [_folder('/sub')],
        '/sub': [_audio('/sub/x.flac')],
      });
      var checks = 0;

      final result = await _audioService(
        db,
        source,
      ).scan(_config, isCancelled: () => ++checks > 1);

      expect(result.directories, 1);
      expect(result.tracks, 0);
      expect(result.removed, 0);
      expect((await db.getTracks()).length, 2);
    });

    test('a list error midway aborts without cleanup', () async {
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

      expect((await db.getTracks()).length, 2);
    });

    test('empty or non-audio source does not wipe the library', () async {
      await seedStaleTracks();
      final source = _FakeSource({
        '/': [_entry('/readme.txt', MediaType.unknown)],
      });

      final result = await _audioService(db, source).scan(_config);

      expect(result.directories, 1);
      expect(result.tracks, 0);
      expect(result.removed, 0);
      expect((await db.getTracks()).length, 2);
    });
  });

  group('video scan cleanup', () {
    test(
      'removes videos the scan no longer sees, including NULL lastSeenAt',
      () async {
        await seedStaleVideos();
        final source = _FakeSource({
          '/': [_video('/a.mp4'), _video('/b.mkv')],
        });

        final result = await _videoService(db, source).scan(_config);

        expect(result.videos, 2);
        expect(result.directories, 1);
        expect(result.removed, 2);

        final rows = await db.getVideos();
        expect(rows.map((row) => row.path).toSet(), {'/a.mp4', '/b.mkv'});
        expect(rows.every((row) => row.lastSeenAt != null), isTrue);
        expect(rows[0].lastSeenAt, rows[1].lastSeenAt);
      },
    );

    test('keeps videos seen at or after the scan start', () async {
      final future = DateTime.now().add(const Duration(days: 1));
      await db.upsertVideos([
        _videoRow('fresh', '/fresh.mp4', lastSeenAt: future),
        // Same id the scan will write for '/a.mp4', so re-seeing it updates
        // this row's lastSeenAt instead of inserting a second row.
        _videoRow(
          stableMediaId(_accountId, '/a.mp4'),
          '/a.mp4',
          lastSeenAt: DateTime(2026, 1, 1),
        ),
      ]);
      final source = _FakeSource({
        '/': [_video('/a.mp4')],
      });

      final result = await _videoService(db, source).scan(_config);

      expect(result.removed, 0);
      final paths = (await db.getVideos()).map((row) => row.path).toSet();
      expect(paths, {'/fresh.mp4', '/a.mp4'});
    });

    test(
      'cancelled before the first directory leaves the library untouched',
      () async {
        await seedStaleVideos();
        final source = _FakeSource({
          '/': [_video('/a.mp4')],
        });

        final result = await _videoService(
          db,
          source,
        ).scan(_config, isCancelled: () => true);

        expect(result.videos, 0);
        expect(result.directories, 0);
        expect(result.removed, 0);
        expect((await db.getVideos()).length, 2);
      },
    );

    test('cancelled mid-scan leaves the library untouched', () async {
      await seedStaleVideos();
      final source = _FakeSource({
        '/': [_folder('/sub')],
        '/sub': [_video('/sub/x.mp4')],
      });
      var checks = 0;

      final result = await _videoService(
        db,
        source,
      ).scan(_config, isCancelled: () => ++checks > 1);

      expect(result.directories, 1);
      expect(result.videos, 0);
      expect(result.removed, 0);
      expect((await db.getVideos()).length, 2);
    });

    test('a list error midway aborts without cleanup', () async {
      await seedStaleVideos();
      final source = _FakeSource(
        {
          '/': [_folder('/sub')],
        },
        failing: {'/sub'},
      );

      await expectLater(
        _videoService(db, source).scan(_config),
        throwsA(isA<SourceException>()),
      );

      expect((await db.getVideos()).length, 2);
    });

    test('empty or non-video source does not wipe the library', () async {
      await seedStaleVideos();
      final source = _FakeSource({
        '/': [_entry('/readme.txt', MediaType.unknown)],
      });

      final result = await _videoService(db, source).scan(_config);

      expect(result.directories, 1);
      expect(result.videos, 0);
      expect(result.removed, 0);
      expect((await db.getVideos()).length, 2);
    });
  });
}
