import 'package:drift/drift.dart';

import '../domain/video.dart';
import 'app_database.dart';
import 'secure_token_store.dart';
import 'tmdb_api.dart';
import 'tmdb_image_cache.dart';

/// Scrapes TMDB metadata for already-indexed videos.
///
/// Movies are matched one by one; episodes are matched once per show and the
/// show title, year, overview and poster are written to every episode row.
/// A failed match is marked `failed` so a later scan retries it.
class VideoMetadataService {
  VideoMetadataService(
    this._db,
    this._tokens, {
    TmdbApi Function(String token)? apiFactory,
    TmdbImageCache? images,
    this.requestDelay = const Duration(milliseconds: 120),
  }) : _apiFactory = apiFactory ?? ((token) => TmdbApi(token: token)),
       _images = images ?? TmdbImageCache();

  final AppDatabase _db;
  final SecureTokenStore _tokens;
  final TmdbApi Function(String token) _apiFactory;
  final TmdbImageCache _images;
  final Duration requestDelay;

  Future<bool> get isConfigured async {
    final token = await _tokens.readTmdbToken();
    return token != null && token.trim().isNotEmpty;
  }

  Future<VideoScrapeResult> scrapeSource(
    String accountId, {
    void Function(VideoScanProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final token = await _tokens.readTmdbToken();
    if (token == null || token.trim().isEmpty) {
      return const VideoScrapeResult(configured: false);
    }

    final rows = await _db.getVideosForAccount(accountId);
    final movies = rows
        .where(
          (row) =>
              row.kind != VideoKind.episode.name &&
              row.metadataState != 'scraped',
        )
        .toList();
    final episodeRows = rows.where(
      (row) =>
          row.kind == VideoKind.episode.name && row.metadataState != 'scraped',
    );
    final shows = <String, List<VideoRow>>{};
    for (final row in episodeRows) {
      final show = row.showTitle?.trim();
      final key = show == null || show.isEmpty ? row.title : show;
      shows.putIfAbsent(key, () => <VideoRow>[]).add(row);
    }

    final total = movies.length + shows.length;
    var done = 0;
    var scraped = 0;
    var failed = 0;
    final api = _apiFactory(token.trim());

    try {
      for (final movie in movies) {
        if (isCancelled?.call() ?? false) break;
        onProgress?.call(
          VideoScanProgress(
            stage: 'scraping',
            metadataDone: done,
            metadataTotal: total,
            currentPath: movie.title,
          ),
        );

        try {
          final match = await api.searchMovie(movie.title, year: movie.year);
          if (match == null) {
            await _markFailed(movie.id);
            failed++;
          } else {
            final poster = await _images.download(match.posterUrl, match.id);
            await _db.updateVideo(
              movie.id,
              VideosCompanion(
                title: Value(match.title),
                year: Value(match.year ?? movie.year),
                overview: Value(match.overview),
                posterPath: Value(poster),
                tmdbId: Value(match.id),
                metadataState: const Value('scraped'),
              ),
            );
            scraped++;
          }
        } catch (_) {
          await _markFailed(movie.id);
          failed++;
        }

        done++;
        await _pause();
      }

      for (final entry in shows.entries) {
        if (isCancelled?.call() ?? false) break;
        final showRows = entry.value;
        final first = showRows.first;
        onProgress?.call(
          VideoScanProgress(
            stage: 'scraping',
            metadataDone: done,
            metadataTotal: total,
            currentPath: entry.key,
          ),
        );

        try {
          final match = await api.searchShow(entry.key, year: first.year);
          if (match == null) {
            for (final row in showRows) {
              await _markFailed(row.id);
            }
            failed++;
          } else {
            final poster = await _images.download(match.posterUrl, match.id);
            for (final row in showRows) {
              await _db.updateVideo(
                row.id,
                VideosCompanion(
                  showDisplayTitle: Value(match.title),
                  year: Value(match.year ?? row.year),
                  overview: Value(match.overview),
                  posterPath: Value(poster),
                  tmdbId: Value(match.id),
                  metadataState: const Value('scraped'),
                ),
              );
            }
            scraped++;
          }
        } catch (_) {
          for (final row in showRows) {
            await _markFailed(row.id);
          }
          failed++;
        }

        done++;
        await _pause();
      }
    } finally {
      api.close();
      onProgress?.call(
        VideoScanProgress(
          stage: 'scraping',
          metadataDone: done,
          metadataTotal: total,
        ),
      );
    }

    return VideoScrapeResult(
      configured: true,
      scraped: scraped,
      failed: failed,
      total: total,
    );
  }

  Future<void> _markFailed(String id) {
    return _db.updateVideo(
      id,
      VideosCompanion(metadataState: const Value('failed')),
    );
  }

  Future<void> _pause() {
    if (requestDelay <= Duration.zero) return Future<void>.value();
    return Future<void>.delayed(requestDelay);
  }
}
