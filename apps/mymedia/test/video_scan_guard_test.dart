import 'package:drift/drift.dart' show Value;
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

const _accountId = 'src-guard';
const _config = SourceConfig(
  id: _accountId,
  kind: SourceKind.webdav,
  label: '护栏测试源',
);

class _FakeSource implements MediaSource {
  _FakeSource(this.children, {this.failing = const <String>{}, this.onList});

  final Map<String, List<MediaItem>> children;
  final Set<String> failing;
  final Future<void> Function(String path)? onList;

  @override
  String get id => _accountId;

  @override
  SourceKind get kind => SourceKind.webdav;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async {
    await onList?.call(path);
    if (failing.contains(path)) {
      throw SourceException('目录不可达：$path');
    }
    return children[path] ?? const <MediaItem>[];
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) => throw UnimplementedError();

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async =>
      const <MediaItem>[];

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
    name: path.split('/').last,
    type: type,
  );
}

MediaItem _video(String path) => _entry(path, MediaType.video);
MediaItem _audio(String path) => _entry(path, MediaType.audio);
MediaItem _folder(String path) => _entry(path, MediaType.folder);

VideoLibraryService _videoService(AppDatabase db, _FakeSource source) =>
    VideoLibraryService(db, _FakeSourceService(source));

LibraryService _audioService(AppDatabase db, _FakeSource source) =>
    LibraryService(db, _FakeSourceService(source), MetadataService());

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedOldVideos() async {
    await db.upsertVideos([
      VideosCompanion.insert(
        id: 'old-seen',
        accountId: _accountId,
        path: '/old-seen.mp4',
        title: 'old-seen',
        lastSeenAt: Value(DateTime(2026, 1, 1)),
      ),
      VideosCompanion.insert(
        id: 'old-legacy',
        accountId: _accountId,
        path: '/old-legacy.mp4',
        title: 'old-legacy',
      ),
    ]);
    await db.upsertVideoProgress(
      VideoProgressCompanion.insert(
        id: 'old-seen',
        accountId: _accountId,
        path: '/old-seen.mp4',
        title: 'old-seen',
        positionMs: const Value(60000),
      ),
    );
  }

  group('video scan cleanup guards (A1)', () {
    test(
      'a list error midway keeps the rows already upserted and deletes none',
      () async {
        await seedOldVideos();
        // 50 videos in the root fill one pending batch, which the scanner
        // flushes before walking into the failing subdirectory.
        final rootEntries = <MediaItem>[
          for (var i = 0; i < 50; i++) _video('/movie-$i.mp4'),
          _folder('/sub'),
        ];
        final source = _FakeSource(
          {'/': rootEntries},
          failing: {'/sub'},
        );

        await expectLater(
          _videoService(db, source).scan(_config),
          throwsA(isA<SourceException>()),
        );

        final rows = await db.getVideos();
        final paths = rows.map((row) => row.path).toSet();
        // The 50 rows written before the failure survive ...
        for (var i = 0; i < 50; i++) {
          expect(paths, contains('/movie-$i.mp4'));
        }
        // ... and nothing was cleaned up: both stale rows and progress stay.
        expect(paths, containsAll(['/old-seen.mp4', '/old-legacy.mp4']));
        expect(rows.length, 52);
        expect(await db.getVideoProgress('old-seen'), isNotNull);
      },
    );

    test('an empty source deletes nothing', () async {
      await seedOldVideos();
      final source = _FakeSource(const {});

      final result = await _videoService(db, source).scan(_config);

      expect(result.videos, 0);
      expect(result.directories, 1);
      expect(result.removed, 0);
      expect((await db.getVideos()).length, 2);
      expect(await db.getVideoProgress('old-seen'), isNotNull);
    });

    test('a successful scan removes stale and NULL lastSeenAt videos', () async {
      await seedOldVideos();
      final source = _FakeSource({
        '/': [_video('/fresh.mp4')],
      });

      final result = await _videoService(db, source).scan(_config);

      expect(result.videos, 1);
      expect(result.removed, 2);
      final rows = await db.getVideos();
      expect(rows.map((row) => row.path).toList(), ['/fresh.mp4']);
      expect(rows.single.lastSeenAt, isNotNull);
    });
  });

  group('unified scanStartedAt (A1)', () {
    test(
      'audio rows from one scan share the scan start, not per-row now()',
      () async {
        late DateTime firstListAt;
        var listed = 0;
        final source = _FakeSource(
          {
            '/': [_folder('/a'), _folder('/b')],
            '/a': [_audio('/a/1.flac')],
            '/b': [_audio('/b/2.flac')],
          },
          onList: (path) async {
            if (listed == 0) firstListAt = DateTime.now();
            listed++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
          },
        );

        await _audioService(db, source).scan(_config);

        final rows = await db.getTracks();
        expect(rows.length, 2);
        expect(rows[0].lastSeenAt, isNotNull);
        expect(rows[0].lastSeenAt, rows[1].lastSeenAt);
        // Taken once before the first directory was listed: a per-row
        // DateTime.now() would push the later rows past this mark.
        expect(
          rows.every((row) => !row.lastSeenAt!.isAfter(firstListAt)),
          isTrue,
        );
      },
    );

    test(
      'audio scan that throws midway keeps upserted rows and deletes none',
      () async {
        await db.upsertTracks([
          TracksCompanion.insert(
            id: 'old-track',
            accountId: _accountId,
            path: '/old.flac',
            title: 'old',
            lastSeenAt: Value(DateTime(2026, 1, 1)),
          ),
        ]);
        final source = _FakeSource(
          {
            '/': [
              for (var i = 0; i < 50; i++) _audio('/song-$i.flac'),
              _folder('/sub'),
            ],
          },
          failing: {'/sub'},
        );

        await expectLater(
          _audioService(db, source).scan(_config),
          throwsA(isA<SourceException>()),
        );

        final rows = await db.getTracks();
        expect(rows.length, 51);
        expect(rows.map((row) => row.path), contains('/old.flac'));
        expect(rows.map((row) => row.path), contains('/song-0.flac'));
        expect(rows.map((row) => row.path), contains('/song-49.flac'));
      },
    );
  });
}
