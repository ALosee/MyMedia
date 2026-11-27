import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../domain/media.dart';
import '../domain/source_config.dart';
import '../domain/track.dart' as domain;

part 'app_database.g.dart';

@DataClassName('SourceRow')
class Sources extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()();
  TextColumn get label => text()();
  TextColumn get baseUrl => text().nullable()();
  TextColumn get username => text().nullable()();
  TextColumn get rootPath => text().withDefault(const Constant('/'))();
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
  tables: [Sources, Tracks, Settings, Favorites, Playlists, PlaylistItems],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'mymedia'));

  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 1;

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
    required String baseUrl,
    required String username,
    required String rootPath,
    required DateTime lastConnectedAt,
  }) {
    return (update(sources)..where((table) => table.id.equals(id))).write(
      SourcesCompanion(
        label: Value(label),
        baseUrl: Value(baseUrl),
        username: Value(username),
        rootPath: Value(rootPath),
        lastConnectedAt: Value(lastConnectedAt),
      ),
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
      kind: SourceKind.values.firstWhere(
        (kind) => kind.name == this.kind,
        orElse: () => SourceKind.openList,
      ),
      label: label,
      baseUrl: baseUrl,
      username: username,
      rootPath: rootPath,
      createdAt: createdAt,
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
    );
  }
}
