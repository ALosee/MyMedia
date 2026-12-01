import 'package:drift/drift.dart';

import '../domain/media.dart';
import '../domain/track.dart';
import '../domain/video.dart';
import 'app_database.dart';
import 'demo_data.dart';
import 'demo_video_data.dart';

class DemoSeeder {
  DemoSeeder(this._db);

  final AppDatabase _db;

  Future<void> seedIfNeeded() async {
    final seeded = await _db.getSetting('demo_seeded');
    if (seeded != 'true') {
      final sources = await _db.getSources();
      if (sources.isEmpty) {
        await _db.upsertSource(
          SourcesCompanion.insert(
            id: DemoData.sourceId,
            kind: SourceKind.demo.name,
            label: DemoData.source.label,
            rootPath: const Value('/'),
          ),
        );
        await _db.upsertTracks(DemoData.tracks.map(trackCompanion).toList());
      }

      await _db.setSetting('demo_seeded', 'true');
    }

    await _mergeDemoMedia();
  }

  /// Folds the old separate "演示视频" source into the single demo source and
  /// seeds the demo clip under `demo`. The flag makes this a one-time cleanup.
  Future<void> _mergeDemoMedia() async {
    final merged = await _db.getSetting('demo_media_merged');
    if (merged == 'true') return;

    final legacy = await _db.getSource(DemoVideoData.legacySourceId);
    if (legacy != null) {
      await _db.deleteSource(DemoVideoData.legacySourceId);
      await _db.deleteVideosForAccount(DemoVideoData.legacySourceId);
      await _db.deleteVideoProgressForAccount(DemoVideoData.legacySourceId);
    }

    final demo = await _db.getSource(DemoData.sourceId);
    if (demo != null) {
      await _db.updateSourceLabel(DemoData.sourceId, DemoData.source.label);
      await _db.upsertVideos([
        VideosCompanion.insert(
          id: DemoVideoData.video.id,
          accountId: DemoData.sourceId,
          path: DemoVideoData.video.path,
          title: 'Sintel',
          kind: Value(VideoKind.movie.name),
          year: const Value(2010),
          size: Value(DemoVideoData.videoSize),
          format: const Value('MP4'),
          metadataState: const Value('local'),
          lastSeenAt: Value(DateTime.now()),
        ),
      ]);
    }

    await _db.setSetting('demo_media_merged', 'true');
  }
}

TracksCompanion trackCompanion(Track track) {
  return TracksCompanion.insert(
    id: track.id,
    accountId: track.accountId,
    path: track.path,
    title: track.title,
    artist: Value(track.artist),
    album: Value(track.album),
    albumArtist: Value(track.albumArtist),
    trackNo: Value(track.trackNo),
    discNo: Value(track.discNo),
    year: Value(track.year),
    durationMs: Value(track.duration?.inMilliseconds),
    format: Value(track.format),
    bitrate: Value(track.bitrate),
    sampleRate: Value(track.sampleRate),
    coverPath: Value(track.coverPath),
    size: Value(track.size),
    mtime: Value(track.mtime),
    metadataState: Value(track.metadataState.name),
    mediaType: const Value('audio'),
  );
}
