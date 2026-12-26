import 'package:drift/drift.dart';

import '../core/filename_parser.dart';
import '../core/video_parser.dart';
import '../domain/scan.dart';
import '../domain/source_config.dart';
import '../domain/video.dart';
import 'app_database.dart';
import 'source_service.dart';

/// Indexes a source's video root into the folder-free video library.
///
/// It walks the same source tree as the music scanner but writes to the
/// `videos` table. Classification is local (filename + folder names); an
/// external metadata scraper can enrich rows later without changing this
/// pipeline.
class VideoLibraryService {
  VideoLibraryService(this._db, this._sources);

  final AppDatabase _db;
  final SourceService _sources;

  Future<VideoScanResult> scan(
    SourceConfig config, {
    void Function(VideoScanProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final scanStartedAt = DateTime.now();
    final source = await _sources.sourceFor(config.id);
    final root = config.videoRootPath.trim().isEmpty
        ? '/'
        : config.videoRootPath.trim();
    final directories = <String>[root];
    final pending = <VideosCompanion>[];
    var visitedDirectories = 0;
    var files = 0;
    var videos = 0;
    var completed = true;

    while (directories.isNotEmpty) {
      if (isCancelled?.call() ?? false) {
        completed = false;
        break;
      }
      final path = directories.removeAt(0);
      visitedDirectories++;

      final entries = await source.list(path);
      onProgress?.call(
        VideoScanProgress(
          directories: visitedDirectories,
          files: files,
          videos: videos,
          currentPath: path,
        ),
      );

      for (final entry in entries) {
        if (entry.name.startsWith('.')) continue;
        if (entry.isFolder) {
          directories.add(entry.path);
          continue;
        }

        files++;
        if (!entry.isVideo) continue;

        final parsed = VideoNameParser.parse(entry.path);
        pending.add(
          VideosCompanion.insert(
            id: entry.id,
            accountId: config.id,
            path: entry.path,
            title: parsed.title,
            kind: Value(parsed.kind.name),
            showTitle: Value(parsed.showTitle),
            season: Value(parsed.season),
            episode: Value(parsed.episode),
            year: Value(parsed.year),
            size: Value(entry.size),
            mtime: Value(entry.mtime),
            format: Value(extensionOf(entry.path).toUpperCase()),
            metadataState: const Value('local'),
            lastSeenAt: Value(scanStartedAt),
          ),
        );
        videos++;

        if (pending.length >= 50) {
          await _db.upsertVideos(pending);
          pending.clear();
        }
      }

      onProgress?.call(
        VideoScanProgress(
          directories: visitedDirectories,
          files: files,
          videos: videos,
          currentPath: path,
        ),
      );
    }

    if (pending.isNotEmpty) {
      await _db.upsertVideos(pending);
    }

    // Stale cleanup is only safe after a full pass: a cancelled scan, an
    // exception thrown by `source.list`, or a source that yielded nothing
    // says nothing about what was deleted upstream.
    final scanCompleted =
        completed && !(isCancelled?.call() ?? false) && visitedDirectories > 0;
    var removed = 0;
    if (scanCompleted) {
      // Remember when the last full scan started, even when it saw nothing: a
      // 0-entry scan never deletes, so the manual "清理已消失条目" action
      // needs this marker to know which rows that scan no longer saw.
      await _db.recordScanMarker(
        accountId: config.id,
        media: ScanMedia.video,
        startedAt: scanStartedAt,
      );
      if (videos > 0) {
        removed = await _db.deleteStaleVideos(config.id, scanStartedAt);
      }
    }

    return VideoScanResult(
      videos: videos,
      directories: visitedDirectories,
      removed: removed,
    );
  }
}
