import 'package:drift/drift.dart';

import '../core/filename_parser.dart';
import '../domain/scan.dart';
import '../domain/source_config.dart';
import '../domain/track.dart';
import 'app_database.dart';
import 'metadata_service.dart';
import 'source_service.dart';

class LibraryService {
  LibraryService(this._db, this._sources, this._metadata);

  final AppDatabase _db;
  final SourceService _sources;
  final MetadataService _metadata;

  Future<ScanResult> scan(
    SourceConfig config, {
    void Function(ScanProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    // One timestamp for the whole walk: every row this scan writes carries it
    // as `lastSeenAt`, and cleanup treats anything older as gone.
    final scanStartedAt = DateTime.now();
    final source = await _sources.sourceFor(config.id);
    final root = config.rootPath.trim().isEmpty ? '/' : config.rootPath;
    final directories = <String>[root];
    final pending = <TracksCompanion>[];
    var visitedDirectories = 0;
    var files = 0;
    var tracks = 0;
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
        ScanProgress(
          directories: visitedDirectories,
          files: files,
          tracks: tracks,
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
        if (!isAudioPath(entry.name)) continue;

        final parsed = FilenameParser.parse(entry.path);
        pending.add(
          TracksCompanion.insert(
            id: entry.id,
            accountId: config.id,
            path: entry.path,
            title: parsed.title,
            artist: Value(parsed.artist),
            album: Value(parsed.album),
            albumArtist: Value(parsed.artist),
            trackNo: Value(parsed.trackNo),
            size: Value(entry.size),
            mtime: Value(entry.mtime),
            format: Value(extensionOf(entry.path).toUpperCase()),
            metadataState: const Value('pending'),
            mediaType: const Value('audio'),
            missing: const Value(false),
            lastSeenAt: Value(scanStartedAt),
          ),
        );
        tracks++;

        if (pending.length >= 50) {
          await _db.upsertTracks(pending);
          pending.clear();
        }
      }

      onProgress?.call(
        ScanProgress(
          directories: visitedDirectories,
          files: files,
          tracks: tracks,
          currentPath: path,
        ),
      );
    }

    if (pending.isNotEmpty) {
      await _db.upsertTracks(pending);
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
        media: ScanMedia.audio,
        startedAt: scanStartedAt,
      );
      if (tracks > 0) {
        removed = await _db.deleteStaleTracks(config.id, scanStartedAt);
      }
    }

    return ScanResult(
      tracks: tracks,
      directories: visitedDirectories,
      removed: removed,
    );
  }

  Future<bool> enrichTrack(Track track) async {
    final source = await _sources.sourceFor(track.accountId);
    final stream = await source.resolve(track.toMediaItem());
    final metadata = await _metadata.read(stream, pathHint: track.path);

    if (metadata == null || !metadata.hasDisplayData) {
      await _db.updateTrack(
        track.id,
        const TracksCompanion(metadataState: Value('failed')),
      );
      return false;
    }

    final coverPath = await _metadata.saveCover(track.id, metadata);
    await _db.updateTrack(
      track.id,
      TracksCompanion(
        title: Value(metadata.title ?? track.title),
        artist: Value(metadata.artist ?? track.artist),
        album: Value(metadata.album ?? track.album),
        albumArtist: Value(metadata.albumArtist ?? track.albumArtist),
        trackNo: Value(metadata.trackNo ?? track.trackNo),
        discNo: Value(metadata.discNo ?? track.discNo),
        year: Value(metadata.year ?? track.year),
        durationMs: Value(
          metadata.duration?.inMilliseconds ?? track.duration?.inMilliseconds,
        ),
        coverPath: Value(coverPath ?? track.coverPath),
        metadataState: const Value('ok'),
      ),
    );
    return true;
  }

  Future<void> toggleFavorite(String trackId) => _db.toggleFavorite(trackId);

  /// Deletes one track from the library along with its favourite mark and
  /// playlist references.
  Future<void> removeTrack(String trackId) => _db.removeTrack(trackId);
}
