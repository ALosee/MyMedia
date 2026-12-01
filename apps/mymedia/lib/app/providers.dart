import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_database.dart';
import '../data/library_service.dart';
import '../data/lyrics_service.dart';
import '../data/metadata_service.dart';
import '../data/secure_token_store.dart';
import '../data/source_service.dart';
import '../domain/playback.dart';
import '../domain/source_config.dart';
import '../domain/track.dart';
import '../playback/just_audio_engine.dart';
import '../playback/media_kit_video_engine.dart';
import '../playback/media_session.dart';
import '../playback/video_engine.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(() {
    database.close();
  });
  return database;
});

final secureTokenStoreProvider = Provider<SecureTokenStore>((ref) {
  return SecureTokenStore();
});

final sourceServiceProvider = Provider<SourceService>((ref) {
  final service = SourceService(
    ref.watch(databaseProvider),
    ref.watch(secureTokenStoreProvider),
  );
  ref.onDispose(() {
    service.dispose();
  });
  return service;
});

final metadataServiceProvider = Provider<MetadataService>((ref) {
  return MetadataService();
});

final libraryServiceProvider = Provider<LibraryService>((ref) {
  return LibraryService(
    ref.watch(databaseProvider),
    ref.watch(sourceServiceProvider),
    ref.watch(metadataServiceProvider),
  );
});

final lyricsServiceProvider = Provider<LyricsService>((ref) {
  return LyricsService(ref.watch(sourceServiceProvider));
});

/// Overridden in `main()` with the platform media session; the no-op default
/// keeps tests and unsupported platforms working.
final mediaSessionProvider = Provider<MediaSession>((ref) {
  return const NoopMediaSession();
});

final audioEngineProvider = Provider<AudioEngine>((ref) {
  final engine = JustAudioEngine(ref.watch(mediaSessionProvider));
  ref.onDispose(() {
    engine.dispose();
  });
  return engine;
});

/// P0 only: a video engine is created per player screen and disposed with it.
/// Replacing this factory is how a future engine can be swapped without UI
/// changes.
final videoEngineFactoryProvider = Provider<VideoEngineFactory>((ref) {
  return MediaKitVideoEngine.new;
});

final tracksProvider = StreamProvider<List<Track>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchTracks()
      .map((rows) => rows.map((row) => row.toDomain()).toList());
});

final favoriteIdsProvider = StreamProvider<Set<String>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchFavorites()
      .map((rows) => rows.map((row) => row.trackId).toSet());
});

final sourcesProvider = StreamProvider<List<SourceConfig>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchSources()
      .map((rows) => rows.map((row) => row.toDomain()).toList());
});

final albumsProvider = Provider<List<Album>>((ref) {
  final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
  final grouped = <String, List<Track>>{};

  for (final track in tracks) {
    grouped.putIfAbsent(track.albumKey, () => <Track>[]).add(track);
  }

  final albums = grouped.entries.map((entry) {
    final albumTracks = entry.value
      ..sort((a, b) {
        final byTrack = (a.trackNo ?? 0).compareTo(b.trackNo ?? 0);
        return byTrack != 0
            ? byTrack
            : a.displayTitle.compareTo(b.displayTitle);
      });
    final first = albumTracks.first;
    return Album(
      id: entry.key,
      name: first.displayAlbum,
      artist: first.albumArtist ?? first.artist,
      tracks: albumTracks,
    );
  }).toList()..sort((a, b) => a.name.compareTo(b.name));

  return albums;
});

final artistsProvider = Provider<List<Artist>>((ref) {
  final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
  final grouped = <String, List<Track>>{};

  for (final track in tracks) {
    grouped.putIfAbsent(track.displayArtist, () => <Track>[]).add(track);
  }

  return grouped.entries
      .map((entry) => Artist(name: entry.key, tracks: entry.value))
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));
});
