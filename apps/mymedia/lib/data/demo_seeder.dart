import 'package:drift/drift.dart';

import '../domain/media.dart';
import '../domain/track.dart';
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

    await _seedDemoVideo();
  }

  /// Added after the music-only demo, so existing installs receive it once.
  /// Deleting the source later is respected because the flag stays set.
  Future<void> _seedDemoVideo() async {
    final seeded = await _db.getSetting('demo_video_seeded');
    if (seeded == 'true') return;

    final existing = await _db.getSource(DemoVideoData.sourceId);
    if (existing == null) {
      await _db.upsertSource(
        SourcesCompanion.insert(
          id: DemoVideoData.sourceId,
          kind: SourceKind.demo.name,
          label: DemoVideoData.source.label,
          rootPath: const Value('/'),
        ),
      );
    }

    await _db.setSetting('demo_video_seeded', 'true');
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
