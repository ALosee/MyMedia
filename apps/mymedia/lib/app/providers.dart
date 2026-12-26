import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/app_database.dart';
import '../data/library_cleanup_service.dart';
import '../data/library_service.dart';
import '../data/lyrics_service.dart';
import '../data/metadata_service.dart';
import '../data/playlist_store.dart';
import '../data/secure_token_store.dart';
import '../data/source_service.dart';
import '../data/update_service.dart';
import '../data/video_library_service.dart';
import '../data/video_metadata_service.dart';
import '../data/video_progress_service.dart';
import '../domain/playback.dart';
import '../domain/source_config.dart';
import '../domain/track.dart';
import '../domain/video.dart';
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

final updateServiceProvider = Provider<UpdateService>((ref) {
  return UpdateService();
});

final packageInfoProvider = FutureProvider<PackageInfo>((ref) {
  return PackageInfo.fromPlatform();
});

final tmdbTokenProvider = FutureProvider<String?>((ref) {
  return ref.watch(secureTokenStoreProvider).readTmdbToken();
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

final libraryCleanupServiceProvider = Provider<LibraryCleanupService>((ref) {
  return LibraryCleanupService(ref.watch(databaseProvider));
});

/// How many indexed rows of a source its last completed scans no longer saw.
/// Recomputed whenever the library changes, so the source card menu reflects
/// scan cleanup and manual cleanup without any extra bookkeeping.
final staleCountProvider = FutureProvider.family<StaleEntryCount, String>((
  ref,
  sourceId,
) async {
  ref.watch(tracksProvider);
  ref.watch(videosProvider);
  return ref.watch(libraryCleanupServiceProvider).countStale(sourceId);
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

final videoProgressServiceProvider = Provider<VideoProgressService>((ref) {
  return VideoProgressService(ref.watch(databaseProvider));
});

final videoLibraryServiceProvider = Provider<VideoLibraryService>((ref) {
  return VideoLibraryService(
    ref.watch(databaseProvider),
    ref.watch(sourceServiceProvider),
  );
});

final videoMetadataServiceProvider = Provider<VideoMetadataService>((ref) {
  return VideoMetadataService(
    ref.watch(databaseProvider),
    ref.watch(secureTokenStoreProvider),
  );
});

final videosProvider = StreamProvider<List<VideoItem>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchVideos()
      .map((rows) => rows.map((row) => row.toDomain()).toList());
});

final videoMoviesProvider = Provider<List<VideoItem>>((ref) {
  final videos = ref.watch(videosProvider).value ?? const <VideoItem>[];
  return videos.where((video) => !video.isEpisode).toList()..sort((a, b) {
    final byYear = (b.year ?? 0).compareTo(a.year ?? 0);
    return byYear != 0 ? byYear : a.title.compareTo(b.title);
  });
});

final videoShowsProvider = Provider<List<VideoShow>>((ref) {
  final videos = ref.watch(videosProvider).value ?? const <VideoItem>[];
  final grouped = <String, List<VideoItem>>{};

  for (final video in videos.where((video) => video.isEpisode)) {
    final title = video.showTitle?.trim();
    final key = title == null || title.isEmpty ? '未命名剧集' : title;
    grouped.putIfAbsent(key, () => <VideoItem>[]).add(video);
  }

  final shows = grouped.entries.map((entry) {
    final episodes = entry.value
      ..sort((a, b) {
        final bySeason = (a.season ?? 0).compareTo(b.season ?? 0);
        if (bySeason != 0) return bySeason;
        final byEpisode = (a.episode ?? 0).compareTo(b.episode ?? 0);
        return byEpisode != 0 ? byEpisode : a.title.compareTo(b.title);
      });
    String? posterPath;
    for (final episode in episodes) {
      if (episode.posterPath != null) {
        posterPath = episode.posterPath;
        break;
      }
    }
    final localized = episodes.first.showDisplayTitle?.trim();
    return VideoShow(
      id: 'show:${entry.key.toLowerCase()}',
      title: localized == null || localized.isEmpty ? entry.key : localized,
      episodes: episodes,
      year: episodes.first.year,
      posterPath: posterPath,
    );
  }).toList()..sort((a, b) => a.title.compareTo(b.title));

  return shows;
});

final videoProgressProvider = StreamProvider<List<VideoProgressEntry>>((ref) {
  return ref.watch(videoProgressServiceProvider).watchAll();
});

final continueWatchingProvider = StreamProvider<List<VideoProgressEntry>>((
  ref,
) {
  return ref.watch(videoProgressServiceProvider).watchContinueWatching();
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

  // Missing favourites belong to the 收藏 tab only — albums are derived from
  // the tracks that are still there.
  for (final track in tracks) {
    if (track.missing) continue;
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
    if (track.missing) continue;
    grouped.putIfAbsent(track.displayArtist, () => <Track>[]).add(track);
  }

  return grouped.entries
      .map((entry) => Artist(name: entry.key, tracks: entry.value))
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));
});

final playlistStoreProvider = Provider<PlaylistStore>((ref) {
  return PlaylistStore(ref.watch(databaseProvider));
});

/// User-built playlists (「歌单」), each with its track ids in playlist order.
final playlistsProvider = StreamProvider<List<Playlist>>((ref) {
  return ref.watch(playlistStoreProvider).watchPlaylists();
});

/// Tracks of one playlist in playlist order. Ids that no longer resolve to a
/// track (deleted outside the playlist) are skipped.
final playlistTracksProvider = Provider.family<List<Track>, String>((
  ref,
  playlistId,
) {
  final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
  Playlist? playlist;
  for (final candidate in playlists) {
    if (candidate.id == playlistId) {
      playlist = candidate;
      break;
    }
  }
  if (playlist == null) return const <Track>[];
  final tracks = ref.watch(tracksProvider).value ?? const <Track>[];
  final byId = {for (final track in tracks) track.id: track};
  return [
    for (final id in playlist.trackIds)
      if (byId[id] != null) byId[id]!,
  ];
});
