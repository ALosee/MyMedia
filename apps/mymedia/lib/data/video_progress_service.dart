import 'package:drift/drift.dart';

import '../domain/media.dart';
import '../domain/video.dart';
import 'app_database.dart';

/// Stores resume positions for videos. Music tracks have their own playback
/// state; video progress is deliberately a separate table and provider.
class VideoProgressService {
  VideoProgressService(this._db);

  final AppDatabase _db;

  Stream<List<VideoProgressEntry>> watchAll() {
    return _db.watchVideoProgress().map(
      (rows) => rows.map((row) => row.toDomain()).toList(),
    );
  }

  Stream<List<VideoProgressEntry>> watchContinueWatching({int limit = 12}) {
    return _db
        .watchContinueWatching(limit: limit)
        .map((rows) => rows.map((row) => row.toDomain()).toList());
  }

  Future<VideoProgressEntry?> get(String id) async {
    final row = await _db.getVideoProgress(id);
    return row?.toDomain();
  }

  /// One-shot snapshot used by the player playlist; unlike [watchAll] it does
  /// not keep a database subscription alive.
  Future<List<VideoProgressEntry>> all() => watchAll().first;

  Future<void> save({
    required MediaItem item,
    required Duration position,
    Duration? duration,
    bool completed = false,
  }) async {
    final total = duration?.inMilliseconds;
    final current = position.inMilliseconds < 0 ? 0 : position.inMilliseconds;
    final isCompleted =
        completed || (total != null && total > 0 && current >= total - 5000);

    await _db.upsertVideoProgress(
      VideoProgressCompanion.insert(
        id: item.id,
        accountId: item.accountId,
        path: item.path,
        title: item.name,
        positionMs: Value(current),
        durationMs: Value(total),
        completed: Value(isCompleted),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> clear(String id) => _db.deleteVideoProgress(id);
}
