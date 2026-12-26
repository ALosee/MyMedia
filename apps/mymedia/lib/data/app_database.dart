import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/media.dart';
import '../domain/scan.dart';
import '../domain/source_config.dart';
import '../domain/track.dart' as domain;
import '../domain/video.dart' as video_domain;

part 'app_database.g.dart';

@DataClassName('SourceRow')
class Sources extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get label => text()();
  TextColumn get baseUrl => text().nullable()();
  TextColumn get username => text().nullable()();
  TextColumn get rootPath => text().withDefault(const Constant('/'))();
  TextColumn get videoRootPath => text().withDefault(const Constant('/'))();
  TextColumn get configJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastConnectedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TrackRow')
class Tracks extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get path => text()();
  IntColumn get size => integer().nullable()();
  DateTimeColumn get mtime => dateTime().nullable()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  IntColumn get trackNo => integer().nullable()();
  IntColumn get discNo => integer().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get format => text().nullable()();
  IntColumn get bitrate => integer().nullable()();
  IntColumn get sampleRate => integer().nullable()();
  TextColumn get coverPath => text().nullable()();
  TextColumn get metadataState =>
      text().withDefault(const Constant('pending'))();
  TextColumn get mediaType => text().withDefault(const Constant('audio'))();

  /// Set when the track vanished from its source but is kept because it is
  /// favourited: the favourites list shows it as「源中已不存在」and the user
  /// decides. A later scan that sees the file again clears the flag.
  BoolColumn get missing => boolean().withDefault(const Constant(false))();
  DateTimeColumn get lastSeenAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('VideoProgressRow')
class VideoProgress extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get path => text()();
  TextColumn get title => text()();
  IntColumn get positionMs => integer().withDefault(const Constant(0))();
  IntColumn get durationMs => integer().nullable()();
  BoolColumn get completed => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('VideoRow')
class Videos extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get path => text()();
  TextColumn get title => text()();
  TextColumn get kind => text().withDefault(const Constant('movie'))();
  TextColumn get showTitle => text().nullable()();
  TextColumn get showDisplayTitle => text().nullable()();
  IntColumn get season => integer().nullable()();
  IntColumn get episode => integer().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get size => integer().nullable()();
  DateTimeColumn get mtime => dateTime().nullable()();
  TextColumn get format => text().nullable()();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get posterPath => text().nullable()();
  TextColumn get overview => text().nullable()();
  IntColumn get tmdbId => integer().nullable()();
  TextColumn get metadataState => text().withDefault(const Constant('local'))();
  DateTimeColumn get lastSeenAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DataClassName('FavoriteRow')
class Favorites extends Table {
  TextColumn get trackId => text()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {trackId};
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('PlaylistItemRow')
class PlaylistItems extends Table {
  TextColumn get playlistId => text()();
  TextColumn get trackId => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {playlistId, trackId};
}

@DriftDatabase(
  tables: [
    Sources,
    Tracks,
    Settings,
    Favorites,
    Playlists,
    PlaylistItems,
    VideoProgress,
    Videos,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'mymedia'));

  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    // Migrations are written defensively: `createTable` is IF NOT EXISTS and
    // columns are checked first. That also recovers an install where an
    // earlier migration failed halfway through.
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(videoProgress);
        if (!await _columnExists('sources', 'video_root_path')) {
          await m.addColumn(sources, sources.videoRootPath);
        }
      }
      if (from < 3) {
        await m.createTable(videos);
      }
      if (from < 4) {
        if (!await _columnExists('videos', 'show_display_title')) {
          await m.addColumn(videos, videos.showDisplayTitle);
        }
        if (!await _columnExists('videos', 'overview')) {
          await m.addColumn(videos, videos.overview);
        }
        if (!await _columnExists('videos', 'tmdb_id')) {
          await m.addColumn(videos, videos.tmdbId);
        }
      }
      if (from < 5) {
        if (!await _columnExists('sources', 'config_json')) {
          await m.addColumn(sources, sources.configJson);
        }
        // OpenList was replaced by standard WebDAV. Its login token cannot be
        // reused as a WebDAV password, so legacy sources and their indexes are
        // dropped and the user re-adds them as WebDAV.
        for (final table in const ['tracks', 'videos', 'video_progress']) {
          if (await _tableExists(table)) {
            await customStatement(
              'DELETE FROM $table WHERE account_id IN '
              "(SELECT id FROM sources WHERE kind = 'openList')",
            );
          }
        }
        await customStatement("DELETE FROM sources WHERE kind = 'openList'");
      }
      if (from < 6) {
        // A v1 fixture (or a half-created install) may not have the tracks
        // table yet; only alter it when it is really there.
        if (await _tableExists('tracks') &&
            !await _columnExists('tracks', 'missing')) {
          await m.addColumn(tracks, tracks.missing);
        }
      }
    },
  );

  Future<bool> _tableExists(String table) async {
    final rows = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable.withString(table)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<bool> _columnExists(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((row) => row.read<String>('name') == column);
  }

  Stream<List<SourceRow>> watchSources() {
    return (select(
      sources,
    )..orderBy([(table) => OrderingTerm(expression: table.createdAt)])).watch();
  }

  Future<List<SourceRow>> getSources() => select(sources).get();

  Future<SourceRow?> getSource(String id) {
    return (select(
      sources,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
  }

  Future<void> upsertSource(SourcesCompanion row) {
    return into(sources).insertOnConflictUpdate(row);
  }

  Future<void> updateSourceConnection({
    required String id,
    required String label,
    required String? baseUrl,
    required String? username,
    required String rootPath,
    required String videoRootPath,
    required String? configJson,
    required DateTime lastConnectedAt,
  }) {
    return (update(sources)..where((table) => table.id.equals(id))).write(
      SourcesCompanion(
        label: Value(label),
        baseUrl: Value(baseUrl),
        username: Value(username),
        rootPath: Value(rootPath),
        videoRootPath: Value(videoRootPath),
        configJson: Value(configJson),
        lastConnectedAt: Value(lastConnectedAt),
      ),
    );
  }

  Future<void> updateSourceLabel(String id, String label) {
    return (update(sources)..where((table) => table.id.equals(id))).write(
      SourcesCompanion(label: Value(label)),
    );
  }

  Future<void> deleteSource(String id) {
    return (delete(sources)..where((table) => table.id.equals(id))).go();
  }

  Stream<List<TrackRow>> watchTracks() {
    return (select(tracks)..orderBy([
          (table) => OrderingTerm(expression: table.album),
          (table) => OrderingTerm(expression: table.trackNo),
          (table) => OrderingTerm(expression: table.title),
        ]))
        .watch();
  }

  Future<List<TrackRow>> getTracks() => select(tracks).get();

  Future<void> upsertTracks(List<TracksCompanion> rows) {
    return batch((batch) => batch.insertAllOnConflictUpdate(tracks, rows));
  }

  Future<void> updateTrack(String id, TracksCompanion data) {
    return (update(tracks)..where((table) => table.id.equals(id))).write(data);
  }

  Future<void> deleteTracksForAccount(String accountId) {
    return (delete(
      tracks,
    )..where((table) => table.accountId.equals(accountId))).go();
  }

  Future<void> deleteAllTracks() => delete(tracks).go();

  Stream<List<VideoProgressRow>> watchContinueWatching({int limit = 12}) {
    return (select(videoProgress)
          ..where(
            (table) =>
                table.completed.equals(false) &
                table.positionMs.isBiggerThanValue(5000),
          )
          ..orderBy([
            (table) => OrderingTerm(
              expression: table.updatedAt,
              mode: OrderingMode.desc,
            ),
          ])
          ..limit(limit))
        .watch();
  }

  Stream<List<VideoRow>> watchVideos() {
    return (select(
      videos,
    )..orderBy([(table) => OrderingTerm(expression: table.title)])).watch();
  }

  Future<List<VideoRow>> getVideos() => select(videos).get();

  Future<List<VideoRow>> getVideosForAccount(String accountId) {
    return (select(
      videos,
    )..where((table) => table.accountId.equals(accountId))).get();
  }

  Future<VideoRow?> getVideo(String id) {
    return (select(
      videos,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
  }

  Future<List<VideoRow>> getVideosByIds(Iterable<String> ids) {
    final list = ids.toList();
    if (list.isEmpty) return Future.value(const []);
    return (select(
      videos,
    )..where((table) => table.id.isIn(list))).get();
  }

  /// Episodes of one show in one account, used when a show is re-scraped or
  /// re-bound as a whole.
  Future<List<VideoRow>> getShowEpisodes(String accountId, String showTitle) {
    return (select(videos)..where(
          (table) =>
              table.accountId.equals(accountId) &
              table.kind.equals('episode') &
              table.showTitle.equals(showTitle),
        ))
        .get();
  }

  Future<void> updateVideo(String id, VideosCompanion data) {
    return (update(videos)..where((table) => table.id.equals(id))).write(data);
  }

  Future<void> upsertVideos(List<VideosCompanion> rows) {
    return batch((batch) => batch.insertAllOnConflictUpdate(videos, rows));
  }

  /// Settings key holding the start time of the last scan of [media] that
  /// completed in full for [accountId]. Stale-entry cleanup compares
  /// `lastSeenAt` against it.
  static String scanMarkerKey(String accountId, ScanMedia media) =>
      'scan.startedAt.${media.name}.$accountId';

  /// Records that a scan of [media] for [accountId] started at [startedAt]
  /// and completed in full — including a scan that saw nothing, which is the
  /// only trace of a source that was legitimately emptied.
  Future<void> recordScanMarker({
    required String accountId,
    required ScanMedia media,
    required DateTime startedAt,
  }) {
    return setSetting(
      scanMarkerKey(accountId, media),
      startedAt.toIso8601String(),
    );
  }

  Future<DateTime?> lastScanStartedAt(String accountId, ScanMedia media) async {
    final raw = await getSetting(scanMarkerKey(accountId, media));
    return raw == null ? null : DateTime.tryParse(raw);
  }

  /// Videos of [accountId] that were not seen by the scan that started at
  /// [scanStartedAt]. Rows with a NULL `lastSeenAt` (written before the column
  /// was populated) count as stale too: SQL `NULL < x` never matches, so they
  /// are matched explicitly.
  Expression<bool> _staleVideoPredicate(
    String accountId,
    DateTime scanStartedAt,
  ) {
    return videos.accountId.equals(accountId) &
        (videos.lastSeenAt.isNull() |
            videos.lastSeenAt.isSmallerThanValue(scanStartedAt));
  }

  /// Tracks of [accountId] that were not seen by the scan that started at
  /// [scanStartedAt], minus favourites: a favourited track is kept and shown
  /// as missing so the user decides. NULL `lastSeenAt` counts as stale.
  Expression<bool> _staleTrackPredicate(
    String accountId,
    DateTime scanStartedAt,
    List<String> favoriteIds,
  ) {
    final stale =
        tracks.accountId.equals(accountId) &
        (tracks.lastSeenAt.isNull() |
            tracks.lastSeenAt.isSmallerThanValue(scanStartedAt));
    return favoriteIds.isEmpty ? stale : stale & tracks.id.isNotIn(favoriteIds);
  }

  /// Deletes stale videos of [accountId] and the resume progress of each one.
  Future<int> deleteStaleVideos(String accountId, DateTime scanStartedAt) {
    return transaction(() async {
      final stale = _staleVideoPredicate(accountId, scanStartedAt);
      final ids = await (select(
        videos,
      )..where((_) => stale)).map((row) => row.id).get();
      if (ids.isEmpty) return 0;
      await (delete(videoProgress)..where(
            (table) => table.accountId.equals(accountId) & table.id.isIn(ids),
          ))
          .go();
      return (delete(videos)..where((table) => table.id.isIn(ids))).go();
    });
  }

  Future<int> countStaleVideos(String accountId, DateTime scanStartedAt) async {
    final count = videos.id.count();
    final row =
        await (selectOnly(videos)
              ..addColumns([count])
              ..where(_staleVideoPredicate(accountId, scanStartedAt)))
            .getSingle();
    return row.read(count) ?? 0;
  }

  /// Handles stale tracks of [accountId]. A favourited track is never
  /// deleted: it is flagged [Tracks.missing] so the favourites list can show
  /// it as「源中已不存在」and the user decides. Every other stale track is
  /// deleted, and playlist references to it go with it (the playlists
  /// themselves stay, even when emptied). Returns how many rows were deleted.
  Future<int> deleteStaleTracks(String accountId, DateTime scanStartedAt) {
    return transaction(() async {
      final stale = _staleTrackPredicate(accountId, scanStartedAt, const []);
      final ids = await (select(
        tracks,
      )..where((_) => stale)).map((row) => row.id).get();
      if (ids.isEmpty) return 0;

      final favorites = (await favoriteTrackIds()).toSet();
      final toDelete = ids.where((id) => !favorites.contains(id)).toList();
      final toMark = ids.where(favorites.contains).toList();
      if (toMark.isNotEmpty) {
        await (update(tracks)..where((table) => table.id.isIn(toMark))).write(
          const TracksCompanion(missing: Value(true)),
        );
      }
      if (toDelete.isEmpty) return 0;
      await (delete(
        playlistItems,
      )..where((table) => table.trackId.isIn(toDelete))).go();
      return (delete(tracks)..where((table) => table.id.isIn(toDelete))).go();
    });
  }

  Future<int> countStaleTracks(String accountId, DateTime scanStartedAt) async {
    final count = tracks.id.count();
    final favorites = await favoriteTrackIds();
    final row =
        await (selectOnly(tracks)
              ..addColumns([count])
              ..where(
                _staleTrackPredicate(accountId, scanStartedAt, favorites),
              ))
            .getSingle();
    return row.read(count) ?? 0;
  }

  Future<List<String>> favoriteTrackIds() async {
    final rows = await select(favorites).get();
    return rows.map((row) => row.trackId).toList();
  }

  Future<void> deleteVideosForAccount(String accountId) {
    return (delete(
      videos,
    )..where((table) => table.accountId.equals(accountId))).go();
  }

  Stream<List<VideoProgressRow>> watchVideoProgress() {
    return (select(videoProgress)..orderBy([
          (table) => OrderingTerm(
            expression: table.updatedAt,
            mode: OrderingMode.desc,
          ),
        ]))
        .watch();
  }

  Future<VideoProgressRow?> getVideoProgress(String id) {
    return (select(
      videoProgress,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
  }

  Future<void> upsertVideoProgress(VideoProgressCompanion row) {
    return into(videoProgress).insertOnConflictUpdate(row);
  }

  Future<void> deleteVideoProgress(String id) {
    return (delete(videoProgress)..where((table) => table.id.equals(id))).go();
  }

  Future<void> deleteVideoProgressForAccount(String accountId) {
    return (delete(
      videoProgress,
    )..where((table) => table.accountId.equals(accountId))).go();
  }

  Stream<List<FavoriteRow>> watchFavorites() => select(favorites).watch();

  Future<bool> isFavorite(String trackId) async {
    final row = await (select(
      favorites,
    )..where((table) => table.trackId.equals(trackId))).getSingleOrNull();
    return row != null;
  }

  Future<void> toggleFavorite(String trackId) async {
    final existing = await isFavorite(trackId);
    if (existing) {
      await (delete(
        favorites,
      )..where((table) => table.trackId.equals(trackId))).go();
    } else {
      await into(favorites)
          .insertOnConflictUpdate(FavoritesCompanion.insert(trackId: trackId));
    }
  }

  /// Removes one track from the library for good. Its favourite mark and every
  /// playlist reference go with it; the playlists themselves stay, even when
  /// emptied. This is the user's answer to a favourited track that vanished
  /// from its source (「从收藏移除 / 从曲库移除」).
  Future<void> removeTrack(String trackId) {
    return transaction(() async {
      await (delete(
        playlistItems,
      )..where((table) => table.trackId.equals(trackId))).go();
      await (delete(
        favorites,
      )..where((table) => table.trackId.equals(trackId))).go();
      await (delete(tracks)..where((table) => table.id.equals(trackId))).go();
    });
  }

  Future<String?> getSetting(String key) async {
    final row = await (select(
      settings,
    )..where((table) => table.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) {
    return into(
      settings,
    ).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
  }
}

extension SourceRowMapper on SourceRow {
  SourceConfig toDomain() {
    return SourceConfig(
      id: id,
      kind: SourceKindMeta.fromStorage(kind) ?? SourceKind.webdav,
      label: label,
      baseUrl: baseUrl,
      username: username,
      rootPath: rootPath,
      videoRootPath: videoRootPath,
      options: decodeSourceOptions(configJson),
      createdAt: createdAt,
      lastConnectedAt: lastConnectedAt,
    );
  }
}

String? encodeSourceOptions(Map<String, String> options) {
  final cleaned = <String, String>{
    for (final entry in options.entries)
      if (entry.key.isNotEmpty && entry.value.isNotEmpty)
        entry.key: entry.value,
  };
  if (cleaned.isEmpty) return null;
  return jsonEncode(cleaned);
}

Map<String, String> decodeSourceOptions(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return {
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value.toString(),
      };
    }
  } on FormatException {
    // Fall through to an empty map for corrupt rows.
  }
  return const {};
}

extension VideoRowMapper on VideoRow {
  video_domain.VideoItem toDomain() {
    return video_domain.VideoItem(
      id: id,
      accountId: accountId,
      path: path,
      title: title,
      kind: kind == video_domain.VideoKind.episode.name
          ? video_domain.VideoKind.episode
          : video_domain.VideoKind.movie,
      showTitle: showTitle,
      showDisplayTitle: showDisplayTitle,
      season: season,
      episode: episode,
      year: year,
      size: size,
      mtime: mtime,
      format: format,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs!),
      posterPath: posterPath,
      overview: overview,
      tmdbId: tmdbId,
      metadataState: video_domain.videoMetadataStateFromName(metadataState),
    );
  }
}

extension VideoProgressRowMapper on VideoProgressRow {
  video_domain.VideoProgressEntry toDomain() {
    return video_domain.VideoProgressEntry(
      id: id,
      accountId: accountId,
      path: path,
      title: title,
      position: Duration(milliseconds: positionMs),
      duration: durationMs == null ? null : Duration(milliseconds: durationMs!),
      completed: completed,
      updatedAt: updatedAt,
    );
  }
}

extension TrackRowMapper on TrackRow {
  domain.Track toDomain() {
    return domain.Track(
      id: id,
      accountId: accountId,
      path: path,
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      trackNo: trackNo,
      discNo: discNo,
      year: year,
      duration: durationMs == null ? null : Duration(milliseconds: durationMs!),
      format: format,
      bitrate: bitrate,
      sampleRate: sampleRate,
      coverPath: coverPath,
      size: size,
      mtime: mtime,
      metadataState: switch (metadataState) {
        'failed' => domain.MetadataState.failed,
        'pending' => domain.MetadataState.pending,
        _ => domain.MetadataState.ok,
      },
      missing: missing,
    );
  }
}
