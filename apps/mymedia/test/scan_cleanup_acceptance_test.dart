import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/library_cleanup_service.dart';
import 'package:mymedia/data/library_service.dart';
import 'package:mymedia/data/metadata_service.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/data/video_library_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/scan.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:mymedia/domain/video.dart';

const _account = 'acc-source';
const _otherAccount = 'acc-other';

const _config = SourceConfig(
  id: _account,
  kind: SourceKind.local,
  label: '验收源',
);

String _idFor(String path) => 'item:$path';

MediaItem _item(String path, MediaType type) => MediaItem(
  id: _idFor(path),
  accountId: _account,
  path: path,
  name: path.split('/').last,
  type: type,
  size: 1024,
);

MediaItem _folder(String path) => _item(path, MediaType.folder);
MediaItem _audio(String path) => _item(path, MediaType.audio);
MediaItem _video(String path) => _item(path, MediaType.video);
MediaItem _file(String path) => _item(path, MediaType.unknown);

/// In-memory [MediaSource] that serves a fixed directory tree and can delay
/// or fail individual directories.
class _FakeTreeSource implements MediaSource {
  _FakeTreeSource(this.tree, {this.failures = const {}, this.delays = const {}});

  final Map<String, List<MediaItem>> tree;
  final Map<String, SourceException> failures;
  final Map<String, Duration> delays;
  final List<String> listed = [];

  @override
  String get id => _account;

  @override
  SourceKind get kind => SourceKind.local;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async {
    listed.add(path);
    final delay = delays[path];
    if (delay != null) await Future<void>.delayed(delay);
    final failure = failures[path];
    if (failure != null) throw failure;
    return tree[path] ?? const <MediaItem>[];
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) {
    throw UnimplementedError();
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async =>
      const <MediaItem>[];

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<void> dispose() async {}
}

class _StubSourceService extends SourceService {
  _StubSourceService(AppDatabase db, this.source)
    : super(db, SecureTokenStore());

  final MediaSource source;

  @override
  Future<MediaSource> sourceFor(String accountId) async => source;

  @override
  Future<void> dispose() async {}
}

Future<ScanResult> _scanAudio(
  AppDatabase db,
  _FakeTreeSource source, {
  void Function(ScanProgress progress)? onProgress,
  bool Function()? isCancelled,
}) {
  return LibraryService(
    db,
    _StubSourceService(db, source),
    MetadataService(),
  ).scan(_config, onProgress: onProgress, isCancelled: isCancelled);
}

Future<VideoScanResult> _scanVideo(
  AppDatabase db,
  _FakeTreeSource source, {
  void Function(VideoScanProgress progress)? onProgress,
  bool Function()? isCancelled,
}) {
  return VideoLibraryService(
    db,
    _StubSourceService(db, source),
  ).scan(_config, onProgress: onProgress, isCancelled: isCancelled);
}

Future<void> _seedTrack(
  AppDatabase db, {
  required String id,
  required String path,
  String accountId = _account,
  DateTime? lastSeenAt,
}) {
  return db
      .into(db.tracks)
      .insert(
        TracksCompanion.insert(
          id: id,
          accountId: accountId,
          path: path,
          title: 'seed:$id',
          lastSeenAt: Value<DateTime?>(lastSeenAt),
        ),
      );
}

Future<void> _seedVideo(
  AppDatabase db, {
  required String id,
  required String path,
  String accountId = _account,
  DateTime? lastSeenAt,
}) {
  return db
      .into(db.videos)
      .insert(
        VideosCompanion.insert(
          id: id,
          accountId: accountId,
          path: path,
          title: 'seed:$id',
          lastSeenAt: Value<DateTime?>(lastSeenAt),
        ),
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

Future<Set<String>> _trackIds(AppDatabase db) async =>
    (await db.getTracks()).map((row) => row.id).toSet();

Future<Set<String>> _videoIds(AppDatabase db) async =>
    (await db.getVideos()).map((row) => row.id).toSet();

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('LibraryService.scan · 音频清理护栏', () {
    test('完整成功：只删消失的条目，保留本次扫到的与其它源的条目', () async {
      final old = DateTime.now().subtract(const Duration(days: 1));
      await _seedTrack(
        db,
        id: _idFor('/music/keep.mp3'),
        path: '/music/keep.mp3',
        lastSeenAt: old,
      );
      await _seedTrack(
        db,
        id: 'vanished',
        path: '/music/vanished.mp3',
        lastSeenAt: old,
      );
      await _seedTrack(
        db,
        id: 'other-source',
        path: '/music/other.mp3',
        accountId: _otherAccount,
        lastSeenAt: old,
      );

      final source = _FakeTreeSource({
        '/': [_folder('/music')],
        '/music': [_audio('/music/keep.mp3'), _audio('/music/new.mp3')],
      });

      final result = await _scanAudio(db, source);

      expect(result.tracks, 2);
      expect(result.directories, 2);
      expect(result.removed, 1);
      expect(await _trackIds(db), {
        _idFor('/music/keep.mp3'),
        _idFor('/music/new.mp3'),
        'other-source',
      });
      final kept = (await db.getTracks()).firstWhere(
        (row) => row.id == _idFor('/music/keep.mp3'),
      );
      expect(kept.lastSeenAt, isNotNull);
      expect(kept.lastSeenAt!.isAfter(old), isTrue);
    });

    test('整次扫描共用同一个 scanStartedAt（跨目录不会逐条取 now）', () async {
      final source = _FakeTreeSource(
        {
          '/': [_folder('/d1'), _folder('/d2')],
          '/d1': [_audio('/d1/one.mp3')],
          '/d2': [_audio('/d2/two.mp3')],
        },
        // Longer than a second: per-row DateTime.now() would land on
        // different stored seconds, one shared scanStartedAt would not.
        delays: {'/d2': const Duration(milliseconds: 1100)},
      );
      final before = DateTime.now();

      final result = await _scanAudio(db, source);

      expect(result.tracks, 2);
      final rows = await db.getTracks();
      expect(rows, hasLength(2));
      expect(rows[0].lastSeenAt, isNotNull);
      expect(rows[0].lastSeenAt, rows[1].lastSeenAt);
      expect(
        rows[0].lastSeenAt!.isBefore(
          before.add(const Duration(milliseconds: 500)),
        ),
        isTrue,
        reason: 'lastSeenAt 应该是扫描开始时刻，而不是遍历过程中较晚的时刻',
      );
    });

    test('取消：已扫目录的条目照常写入，0 行被删除', () async {
      await _seedTrack(
        db,
        id: 'vanished',
        path: '/vanished.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final source = _FakeTreeSource({
        '/': [_folder('/d1'), _folder('/d2')],
        '/d1': [_audio('/d1/one.mp3')],
        '/d2': [_audio('/d2/two.mp3')],
      });
      var cancelled = false;

      final result = await _scanAudio(
        db,
        source,
        onProgress: (progress) {
          if (progress.tracks >= 1) cancelled = true;
        },
        isCancelled: () => cancelled,
      );

      expect(result.removed, 0);
      expect(result.tracks, 1);
      expect(source.listed, isNot(contains('/d2')));
      final ids = await _trackIds(db);
      expect(ids, containsAll(['vanished', _idFor('/d1/one.mp3')]));
      expect(ids, isNot(contains(_idFor('/d2/two.mp3'))));
    });

    test('最后一轮遍历结束、清理前才取消：仍不删除任何行', () async {
      await _seedTrack(
        db,
        id: 'vanished',
        path: '/vanished.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final source = _FakeTreeSource({
        '/': [_audio('/a.mp3')],
      });
      var checks = 0;

      final result = await _scanAudio(
        db,
        source,
        // 第一次检查放行遍历，之后（清理前的检查）返回已取消。
        isCancelled: () => ++checks > 1,
      );

      expect(result.tracks, 1);
      expect(result.removed, 0);
      expect(await _trackIds(db), containsAll(['vanished', _idFor('/a.mp3')]));
    });

    test('中途 SourceException：已 upsert 的行保留，0 行被删除', () async {
      await _seedTrack(
        db,
        id: 'vanished',
        path: '/vanished.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final firstDir = [for (var i = 0; i < 60; i++) _audio('/d1/t$i.mp3')];
      final source = _FakeTreeSource(
        {
          '/': [_folder('/d1'), _folder('/d2')],
          '/d1': firstDir,
          '/d2': [_audio('/d2/never.mp3')],
        },
        failures: {'/d2': SourceException('目录不可达：/d2')},
      );

      await expectLater(_scanAudio(db, source), throwsA(isA<SourceException>()));

      final ids = await _trackIds(db);
      // 0 行被删除：包括早已消失的旧行。
      expect(ids, contains('vanished'));
      // 出错之前已经落库的那一批（50 行）保留。
      expect(
        ids.containsAll([for (var i = 0; i < 50; i++) _idFor('/d1/t$i.mp3')]),
        isTrue,
      );
      // 出错目录的条目当然没有入库。
      expect(ids, isNot(contains(_idFor('/d2/never.mp3'))));
    });

    test('空目录（0 条结果）不清理任何行', () async {
      await _seedTrack(
        db,
        id: 'vanished',
        path: '/vanished.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await _seedTrack(db, id: 'legacy', path: '/legacy.mp3');
      final source = _FakeTreeSource({'/': const []});

      final result = await _scanAudio(db, source);

      expect(result.directories, 1);
      expect(result.tracks, 0);
      expect(result.removed, 0);
      expect(await _trackIds(db), {'vanished', 'legacy'});
    });

    test('源里只有非音频文件（0 条音频）不清理任何行', () async {
      await _seedTrack(
        db,
        id: 'vanished',
        path: '/vanished.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final source = _FakeTreeSource({
        '/': [_file('/readme.txt'), _video('/movie.mp4')],
      });

      final result = await _scanAudio(db, source);

      expect(result.tracks, 0);
      expect(result.removed, 0);
      expect(await _trackIds(db), {'vanished'});
    });

    test('NULL lastSeenAt：消失的被清理，仍在库里的被覆盖为本次时间', () async {
      await _seedTrack(db, id: 'legacy-gone', path: '/legacy-gone.mp3');
      await _seedTrack(db, id: _idFor('/music/old.mp3'), path: '/music/old.mp3');
      final source = _FakeTreeSource({
        '/': [_audio('/music/old.mp3')],
      });
      final before = DateTime.now().subtract(const Duration(seconds: 1));

      final result = await _scanAudio(db, source);

      expect(result.tracks, 1);
      expect(result.removed, 1);
      final rows = await db.getTracks();
      expect(rows.map((row) => row.id).toSet(), {_idFor('/music/old.mp3')});
      expect(rows.single.lastSeenAt, isNotNull);
      expect(rows.single.lastSeenAt!.isBefore(before), isFalse);
    });

    test('lastSeenAt 不早于扫描开始时间的行保留', () async {
      await _seedTrack(
        db,
        id: 'not-older',
        path: '/not-older.mp3',
        lastSeenAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final source = _FakeTreeSource({
        '/': [_audio('/a.mp3')],
      });

      final result = await _scanAudio(db, source);

      expect(result.removed, 0);
      expect(await _trackIds(db), containsAll(['not-older', _idFor('/a.mp3')]));
    });

    test('deleteStaleTracks 只删本源内 lastSeenAt 为 NULL 或严格早于扫描起点的行', () async {
      final t = DateTime(2026, 12, 26, 12);
      await _seedTrack(db, id: 'equal', path: '/equal.mp3', lastSeenAt: t);
      await _seedTrack(
        db,
        id: 'older',
        path: '/older.mp3',
        lastSeenAt: t.subtract(const Duration(seconds: 1)),
      );
      await _seedTrack(db, id: 'null-row', path: '/null.mp3');
      await _seedTrack(
        db,
        id: 'newer',
        path: '/newer.mp3',
        lastSeenAt: t.add(const Duration(seconds: 1)),
      );
      await _seedTrack(
        db,
        id: 'other',
        path: '/other.mp3',
        accountId: _otherAccount,
        lastSeenAt: t.subtract(const Duration(seconds: 1)),
      );

      final removed = await db.deleteStaleTracks(_account, t);

      expect(removed, 2);
      expect(await _trackIds(db), {'equal', 'newer', 'other'});
    });
  });

  group('VideoLibraryService.scan · 视频清理护栏', () {
    test('完整成功：只删消失的条目，保留本次扫到的与其它源的条目', () async {
      final old = DateTime.now().subtract(const Duration(days: 1));
      await _seedVideo(
        db,
        id: _idFor('/video/keep.mp4'),
        path: '/video/keep.mp4',
        lastSeenAt: old,
      );
      await _seedVideo(
        db,
        id: 'vanished',
        path: '/video/vanished.mp4',
        lastSeenAt: old,
      );
      await _seedVideo(
        db,
        id: 'other-source',
        path: '/video/other.mp4',
        accountId: _otherAccount,
        lastSeenAt: old,
      );

      final source = _FakeTreeSource({
        '/': [_folder('/video')],
        '/video': [_video('/video/keep.mp4'), _video('/video/new.mkv')],
      });

      final result = await _scanVideo(db, source);

      expect(result.videos, 2);
      expect(result.directories, 2);
      expect(result.removed, 1);
      expect(await _videoIds(db), {
        _idFor('/video/keep.mp4'),
        _idFor('/video/new.mkv'),
        'other-source',
      });
      final kept = (await db.getVideos()).firstWhere(
        (row) => row.id == _idFor('/video/keep.mp4'),
      );
      expect(kept.lastSeenAt, isNotNull);
      expect(kept.lastSeenAt!.isAfter(old), isTrue);
    });

    test('整次扫描共用同一个 scanStartedAt（跨目录不会逐条取 now）', () async {
      final source = _FakeTreeSource(
        {
          '/': [_folder('/d1'), _folder('/d2')],
          '/d1': [_video('/d1/one.mp4')],
          '/d2': [_video('/d2/two.mp4')],
        },
        delays: {'/d2': const Duration(milliseconds: 1100)},
      );
      final before = DateTime.now();

      final result = await _scanVideo(db, source);

      expect(result.videos, 2);
      final rows = await db.getVideos();
      expect(rows, hasLength(2));
      expect(rows[0].lastSeenAt, isNotNull);
      expect(rows[0].lastSeenAt, rows[1].lastSeenAt);
      expect(
        rows[0].lastSeenAt!.isBefore(
          before.add(const Duration(milliseconds: 500)),
        ),
        isTrue,
        reason: 'lastSeenAt 应该是扫描开始时刻，而不是遍历过程中较晚的时刻',
      );
    });

    test('取消：已扫目录的条目照常写入，0 行被删除', () async {
      await _seedVideo(
        db,
        id: 'vanished',
        path: '/vanished.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final source = _FakeTreeSource({
        '/': [_folder('/d1'), _folder('/d2')],
        '/d1': [_video('/d1/one.mp4')],
        '/d2': [_video('/d2/two.mp4')],
      });
      var cancelled = false;

      final result = await _scanVideo(
        db,
        source,
        onProgress: (progress) {
          if (progress.videos >= 1) cancelled = true;
        },
        isCancelled: () => cancelled,
      );

      expect(result.removed, 0);
      expect(result.videos, 1);
      expect(source.listed, isNot(contains('/d2')));
      final ids = await _videoIds(db);
      expect(ids, containsAll(['vanished', _idFor('/d1/one.mp4')]));
      expect(ids, isNot(contains(_idFor('/d2/two.mp4'))));
    });

    test('最后一轮遍历结束、清理前才取消：仍不删除任何行', () async {
      await _seedVideo(
        db,
        id: 'vanished',
        path: '/vanished.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final source = _FakeTreeSource({
        '/': [_video('/a.mp4')],
      });
      var checks = 0;

      final result = await _scanVideo(
        db,
        source,
        isCancelled: () => ++checks > 1,
      );

      expect(result.videos, 1);
      expect(result.removed, 0);
      expect(await _videoIds(db), containsAll(['vanished', _idFor('/a.mp4')]));
    });

    test('中途 SourceException：已 upsert 的行保留，0 行被删除', () async {
      await _seedVideo(
        db,
        id: 'vanished',
        path: '/vanished.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final firstDir = [for (var i = 0; i < 60; i++) _video('/d1/v$i.mp4')];
      final source = _FakeTreeSource(
        {
          '/': [_folder('/d1'), _folder('/d2')],
          '/d1': firstDir,
          '/d2': [_video('/d2/never.mp4')],
        },
        failures: {'/d2': SourceException('目录不可达：/d2')},
      );

      await expectLater(_scanVideo(db, source), throwsA(isA<SourceException>()));

      final ids = await _videoIds(db);
      expect(ids, contains('vanished'));
      expect(
        ids.containsAll([for (var i = 0; i < 50; i++) _idFor('/d1/v$i.mp4')]),
        isTrue,
      );
      expect(ids, isNot(contains(_idFor('/d2/never.mp4'))));
    });

    test('空目录（0 条结果）不清理任何行', () async {
      await _seedVideo(
        db,
        id: 'vanished',
        path: '/vanished.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await _seedVideo(db, id: 'legacy', path: '/legacy.mp4');
      final source = _FakeTreeSource({'/': const []});

      final result = await _scanVideo(db, source);

      expect(result.directories, 1);
      expect(result.videos, 0);
      expect(result.removed, 0);
      expect(await _videoIds(db), {'vanished', 'legacy'});
    });

    test('源里只有非视频文件（0 条视频）不清理任何行', () async {
      await _seedVideo(
        db,
        id: 'vanished',
        path: '/vanished.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final source = _FakeTreeSource({
        '/': [_file('/readme.txt'), _audio('/song.mp3')],
      });

      final result = await _scanVideo(db, source);

      expect(result.videos, 0);
      expect(result.removed, 0);
      expect(await _videoIds(db), {'vanished'});
    });

    test('NULL lastSeenAt：消失的被清理，仍在库里的被覆盖为本次时间', () async {
      await _seedVideo(db, id: 'legacy-gone', path: '/legacy-gone.mp4');
      await _seedVideo(db, id: _idFor('/video/old.mp4'), path: '/video/old.mp4');
      final source = _FakeTreeSource({
        '/': [_video('/video/old.mp4')],
      });
      final before = DateTime.now().subtract(const Duration(seconds: 1));

      final result = await _scanVideo(db, source);

      expect(result.videos, 1);
      expect(result.removed, 1);
      final rows = await db.getVideos();
      expect(rows.map((row) => row.id).toSet(), {_idFor('/video/old.mp4')});
      expect(rows.single.lastSeenAt, isNotNull);
      expect(rows.single.lastSeenAt!.isBefore(before), isFalse);
    });

    test('lastSeenAt 不早于扫描开始时间的行保留', () async {
      await _seedVideo(
        db,
        id: 'not-older',
        path: '/not-older.mp4',
        lastSeenAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final source = _FakeTreeSource({
        '/': [_video('/a.mp4')],
      });

      final result = await _scanVideo(db, source);

      expect(result.removed, 0);
      expect(
        await _videoIds(db),
        containsAll(['not-older', _idFor('/a.mp4')]),
      );
    });

    test('deleteStaleVideos 只删本源内 lastSeenAt 为 NULL 或严格早于扫描起点的行', () async {
      final t = DateTime(2026, 12, 26, 12);
      await _seedVideo(db, id: 'equal', path: '/equal.mp4', lastSeenAt: t);
      await _seedVideo(
        db,
        id: 'older',
        path: '/older.mp4',
        lastSeenAt: t.subtract(const Duration(seconds: 1)),
      );
      await _seedVideo(db, id: 'null-row', path: '/null.mp4');
      await _seedVideo(
        db,
        id: 'newer',
        path: '/newer.mp4',
        lastSeenAt: t.add(const Duration(seconds: 1)),
      );
      await _seedVideo(
        db,
        id: 'other',
        path: '/other.mp4',
        accountId: _otherAccount,
        lastSeenAt: t.subtract(const Duration(seconds: 1)),
      );

      final removed = await db.deleteStaleVideos(_account, t);

      expect(removed, 2);
      expect(await _videoIds(db), {'equal', 'newer', 'other'});
    });
  });

  group('切片 A · 清理联动与手动出口', () {
    test('清理曲目时同步移除播放列表引用，空列表保留', () async {
      await _seedTrack(
        db,
        id: 'gone',
        path: '/gone.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await _seedTrack(
        db,
        id: _idFor('/a.mp3'),
        path: '/a.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await _seedPlaylist(db, ['gone', _idFor('/a.mp3')]);

      final result = await _scanAudio(
        db,
        _FakeTreeSource({
          '/': [_audio('/a.mp3')],
        }),
      );

      expect(result.removed, 1);
      final items = await db.select(db.playlistItems).get();
      expect(items.map((item) => item.trackId).toList(), [_idFor('/a.mp3')]);
      expect(await db.select(db.playlists).get(), hasLength(1));
    });

    test('收藏的曲目不会被自动清理，也不计入已移除数', () async {
      await _seedTrack(
        db,
        id: 'fav',
        path: '/fav.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await _seedTrack(
        db,
        id: 'gone',
        path: '/gone.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await db.toggleFavorite('fav');

      final result = await _scanAudio(
        db,
        _FakeTreeSource({
          '/': [_audio('/a.mp3')],
        }),
      );

      expect(result.removed, 1);
      expect(await _trackIds(db), {'fav', _idFor('/a.mp3')});
      expect(await db.isFavorite('fav'), isTrue);
    });

    test('清理视频时一并删掉续播进度，保留视频的进度仍在', () async {
      await _seedVideo(
        db,
        id: 'gone',
        path: '/gone.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await _seedVideo(
        db,
        id: _idFor('/a.mp4'),
        path: '/a.mp4',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      await db.upsertVideoProgress(
        VideoProgressCompanion.insert(
          id: 'gone',
          accountId: _account,
          path: '/gone.mp4',
          title: 'gone',
          positionMs: const Value(60000),
        ),
      );
      await db.upsertVideoProgress(
        VideoProgressCompanion.insert(
          id: _idFor('/a.mp4'),
          accountId: _account,
          path: '/a.mp4',
          title: 'a',
          positionMs: const Value(60000),
        ),
      );

      final result = await _scanVideo(
        db,
        _FakeTreeSource({
          '/': [_video('/a.mp4')],
        }),
      );

      expect(result.removed, 1);
      final progressIds = (await db.select(
        db.videoProgress,
      ).get()).map((row) => row.id).toSet();
      expect(progressIds, {_idFor('/a.mp4')});
    });

    test('0 条结果：不删行但记录本次扫描起点，手动清理出口据此删除', () async {
      await _seedTrack(
        db,
        id: 'gone',
        path: '/gone.mp3',
        lastSeenAt: DateTime(2026, 1, 1),
      );
      final before = DateTime.now().subtract(const Duration(seconds: 1));

      final result = await _scanAudio(db, _FakeTreeSource({'/': const []}));

      expect(result.removed, 0);
      expect(await _trackIds(db), {'gone'});
      final marker = await db.lastScanStartedAt(_account, ScanMedia.audio);
      expect(marker, isNotNull);
      expect(marker!.isBefore(before), isFalse);

      final cleanup = LibraryCleanupService(db);
      expect((await cleanup.countStale(_account)).tracks, 1);
      expect((await cleanup.cleanupStale(_account)).tracks, 1);
      expect(await _trackIds(db), isEmpty);
    });

    test('取消或中途失败的扫描不会推进扫描标记', () async {
      await _scanAudio(
        db,
        _FakeTreeSource({
          '/': [_audio('/seed.mp3')],
        }),
      );
      final marker = await db.lastScanStartedAt(_account, ScanMedia.audio);
      expect(marker, isNotNull);

      await expectLater(
        _scanAudio(
          db,
          _FakeTreeSource(
            {
              '/': [_folder('/d')],
              '/d': const [],
            },
            failures: {'/d': SourceException('目录不可达：/d')},
          ),
        ),
        throwsA(isA<SourceException>()),
      );
      expect(await db.lastScanStartedAt(_account, ScanMedia.audio), marker);

      final cancelled = await _scanAudio(
        db,
        _FakeTreeSource({
          '/': [_audio('/x.mp3')],
        }),
        isCancelled: () => true,
      );
      expect(cancelled.removed, 0);
      expect(await db.lastScanStartedAt(_account, ScanMedia.audio), marker);
    });
  });
}
