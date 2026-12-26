import 'package:drift/drift.dart';

import '../domain/video.dart';
import 'app_database.dart';
import 'secure_token_store.dart';
import 'tmdb_api.dart';
import 'tmdb_image_cache.dart';

/// Result of a manual, single-entry re-scrape.
enum VideoScrapeOutcomeKind { scraped, noResult, notConfigured, failed }

class VideoScrapeOutcome {
  const VideoScrapeOutcome({required this.kind, this.match, this.error});

  final VideoScrapeOutcomeKind kind;
  final TmdbMatch? match;
  final Object? error;
}

/// Scrapes TMDB metadata for already-indexed videos.
///
/// Movies are matched one by one; episodes are matched once per show and the
/// show title, year, overview and poster are written to every episode row.
/// A failed match is marked `failed` so a later scan retries it, and the
/// user can re-scrape one entry or bind it to another title by hand.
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
            await _applyMovieMatch(movie, match);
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
            await _applyShowMatch(showRows, match);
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

  /// Re-scrapes one indexed video on demand.
  ///
  /// Movies are searched by their stored title (the parsed file title until
  /// a scrape succeeds). An episode re-scrapes its whole show: the search
  /// uses the original show title and the match is written to every episode
  /// row of that show.
  Future<VideoScrapeOutcome> rescrapeVideo(String videoId) async {
    final token = await _tokens.readTmdbToken();
    if (token == null || token.trim().isEmpty) {
      return const VideoScrapeOutcome(kind: VideoScrapeOutcomeKind.notConfigured);
    }
    final row = await _db.getVideo(videoId);
    if (row == null) {
      return const VideoScrapeOutcome(kind: VideoScrapeOutcomeKind.failed);
    }

    final api = _apiFactory(token.trim());
    try {
      if (row.kind == VideoKind.episode.name) {
        final rows = await _showRowsFor(row);
        final query = _showQuery(row);
        final match = await api.searchShow(query, year: row.year);
        if (match == null) {
          for (final episode in rows) {
            await _markFailed(episode.id);
          }
          return const VideoScrapeOutcome(
            kind: VideoScrapeOutcomeKind.noResult,
          );
        }
        await _applyShowMatch(rows, match);
        return VideoScrapeOutcome(
          kind: VideoScrapeOutcomeKind.scraped,
          match: match,
        );
      }

      final match = await api.searchMovie(row.title, year: row.year);
      if (match == null) {
        await _markFailed(row.id);
        return const VideoScrapeOutcome(kind: VideoScrapeOutcomeKind.noResult);
      }
      await _applyMovieMatch(row, match);
      return VideoScrapeOutcome(
        kind: VideoScrapeOutcomeKind.scraped,
        match: match,
      );
    } catch (error) {
      try {
        await _markFailed(row.id);
      } catch (_) {
        // Reporting the original failure matters more.
      }
      return VideoScrapeOutcome(
        kind: VideoScrapeOutcomeKind.failed,
        error: error,
      );
    } finally {
      api.close();
    }
  }

  /// Searches TMDB for candidates so the user can pick the right title by
  /// hand. Throws [TmdbException] when no key is configured or the request
  /// fails.
  Future<List<TmdbMatch>> searchCandidates(
    String query, {
    required VideoKind kind,
    int? year,
  }) async {
    final token = await _tokens.readTmdbToken();
    if (token == null || token.trim().isEmpty) {
      throw TmdbException('未配置 TMDB API Key', kind: TmdbErrorKind.noKey);
    }
    final api = _apiFactory(token.trim());
    try {
      return kind == VideoKind.episode
          ? await api.searchShows(query, year: year)
          : await api.searchMovies(query, year: year);
    } finally {
      api.close();
    }
  }

  /// Binds a movie row to the chosen TMDB entry ("改绑").
  Future<void> bindVideo(String videoId, TmdbMatch match) async {
    final row = await _db.getVideo(videoId);
    if (row == null) return;
    await _applyMovieMatch(row, match);
  }

  /// Binds every episode in [episodeIds] to the chosen show.
  Future<void> bindShow(List<String> episodeIds, TmdbMatch match) async {
    final rows = await _db.getVideosByIds(episodeIds);
    if (rows.isEmpty) return;
    await _applyShowMatch(rows, match);
  }

  Future<void> _applyMovieMatch(VideoRow row, TmdbMatch match) async {
    final poster = await _images.download(match.posterUrl, match.id);
    await _db.updateVideo(
      row.id,
      VideosCompanion(
        title: Value(match.title),
        year: Value(match.year ?? row.year),
        overview: Value(match.overview),
        posterPath: Value(poster),
        tmdbId: Value(match.id),
        metadataState: const Value('scraped'),
      ),
    );
  }

  Future<void> _applyShowMatch(List<VideoRow> rows, TmdbMatch match) async {
    final poster = await _images.download(match.posterUrl, match.id);
    for (final row in rows) {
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
  }

  Future<List<VideoRow>> _showRowsFor(VideoRow episode) {
    final show = episode.showTitle?.trim();
    if (show == null || show.isEmpty) {
      return _db.getVideosByIds([episode.id]);
    }
    return _db.getShowEpisodes(episode.accountId, episode.showTitle!);
  }

  String _showQuery(VideoRow episode) {
    final show = episode.showTitle?.trim();
    if (show != null && show.isNotEmpty) return show;
    return episode.title;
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
