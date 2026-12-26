import 'package:drift/drift.dart';

import '../core/ids.dart';
import '../domain/track.dart' as domain;
import 'app_database.dart';

/// Trimmed playlist name, falling back to「未命名歌单」when left empty.
String normalizePlaylistName(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? '未命名歌单' : trimmed;
}

/// Playlist CRUD on top of the `playlists` / `playlist_items` tables.
///
/// Ordering is stored explicitly in [PlaylistItems.position]:
/// - adding appends at the end (`max(position) + 1`);
/// - reordering rewrites every position in one transaction;
/// - a track never appears twice in one playlist (composite primary key),
///   so [addTrack] reports whether it actually inserted a row.
class PlaylistStore {
  PlaylistStore(this._db);

  final AppDatabase _db;

  Stream<List<domain.Playlist>> watchPlaylists() {
    final query = _db.select(_db.playlists).join([
      leftOuterJoin(
        _db.playlistItems,
        _db.playlistItems.playlistId.equalsExp(_db.playlists.id),
      ),
    ])..orderBy([
      OrderingTerm.asc(_db.playlists.createdAt),
      OrderingTerm.asc(_db.playlists.id),
      OrderingTerm.asc(_db.playlistItems.position),
    ]);
    return query.watch().map((rows) {
      final order = <String>[];
      final byId = <String, domain.Playlist>{};
      for (final row in rows) {
        final playlist = row.readTable(_db.playlists);
        final item = row.readTableOrNull(_db.playlistItems);
        final existing = byId[playlist.id];
        if (existing == null) {
          order.add(playlist.id);
          byId[playlist.id] = domain.Playlist(
            id: playlist.id,
            name: playlist.name,
            createdAt: playlist.createdAt,
            trackIds: [if (item != null) item.trackId],
          );
        } else if (item != null) {
          existing.trackIds.add(item.trackId);
        }
      }
      return [for (final id in order) byId[id]!];
    });
  }

  /// Creates a playlist and returns its id. An empty name becomes
  /// 「未命名歌单」.
  Future<String> createPlaylist(String name) async {
    final id = newLocalId('playlist');
    await _db.into(_db.playlists).insert(
      PlaylistsCompanion.insert(id: id, name: normalizePlaylistName(name)),
    );
    return id;
  }

  Future<void> renamePlaylist(String id, String name) {
    return (_db.update(_db.playlists)..where((t) => t.id.equals(id))).write(
      PlaylistsCompanion(name: Value(normalizePlaylistName(name))),
    );
  }

  /// Deletes the playlist and its items. The tracks themselves are kept.
  Future<void> deletePlaylist(String id) {
    return _db.transaction(() async {
      await (_db.delete(
        _db.playlistItems,
      )..where((t) => t.playlistId.equals(id))).go();
      await (_db.delete(_db.playlists)..where((t) => t.id.equals(id))).go();
    });
  }

  /// Appends [trackId] to [playlistId]. Returns false when the track is
  /// already in the playlist (no duplicate row is created).
  Future<bool> addTrack(String playlistId, String trackId) {
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.playlistItems)..where(
                (t) =>
                    t.playlistId.equals(playlistId) &
                    t.trackId.equals(trackId),
              ))
              .getSingleOrNull();
      if (existing != null) return false;
      final maxPosition = _db.playlistItems.position.max();
      final row =
          await (_db.selectOnly(_db.playlistItems)
                ..addColumns([maxPosition])
                ..where(_db.playlistItems.playlistId.equals(playlistId)))
              .getSingle();
      final next = (row.read(maxPosition) ?? -1) + 1;
      await _db.into(_db.playlistItems).insert(
        PlaylistItemsCompanion.insert(
          playlistId: playlistId,
          trackId: trackId,
          position: next,
        ),
      );
      return true;
    });
  }

  /// Removes [trackId] from [playlistId] and returns its former position
  /// (null when it was not in the playlist), so an undo can put it back.
  Future<int?> removeTrack(String playlistId, String trackId) {
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.playlistItems)..where(
                (t) =>
                    t.playlistId.equals(playlistId) &
                    t.trackId.equals(trackId),
              ))
              .getSingleOrNull();
      if (existing == null) return null;
      await (_db.delete(_db.playlistItems)..where(
            (t) =>
                t.playlistId.equals(playlistId) & t.trackId.equals(trackId),
          ))
          .go();
      return existing.position;
    });
  }

  /// Puts a removed track back at its old position (undo of [removeTrack]).
  Future<void> restoreTrack(String playlistId, String trackId, int position) {
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.playlistItems)..where(
                (t) =>
                    t.playlistId.equals(playlistId) &
                    t.trackId.equals(trackId),
              ))
              .getSingleOrNull();
      if (existing != null) return;
      await _db.into(_db.playlistItems).insert(
        PlaylistItemsCompanion.insert(
          playlistId: playlistId,
          trackId: trackId,
          position: position,
        ),
        mode: InsertMode.insertOrReplace,
      );
    });
  }

  /// Rewrites positions so the playlist follows [orderedTrackIds].
  Future<void> reorder(String playlistId, List<String> orderedTrackIds) {
    return _db.transaction(() async {
      for (var index = 0; index < orderedTrackIds.length; index++) {
        await (_db.update(_db.playlistItems)..where(
              (t) =>
                  t.playlistId.equals(playlistId) &
                  t.trackId.equals(orderedTrackIds[index]),
            ))
            .write(PlaylistItemsCompanion(position: Value(index)));
      }
    });
  }
}
