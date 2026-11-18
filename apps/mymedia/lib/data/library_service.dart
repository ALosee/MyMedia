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
    final source = await _sources.sourceFor(config.id);
    final root = config.rootPath.trim().isEmpty ? '/' : config.rootPath;
    final directories = <String>[root];
    final pending = <TracksCompanion>[];
    var visitedDirectories = 0;
    var files = 0;
    var tracks = 0;

    while (directories.isNotEmpty) {
      if (isCancelled?.call() ?? false) break;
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
            lastSeenAt: Value(DateTime.now()),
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

    return ScanResult(tracks: tracks, directories: visitedDirectories);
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
}
