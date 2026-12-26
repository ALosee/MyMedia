import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/tmdb_api.dart';
import 'package:mymedia/data/tmdb_image_cache.dart';
import 'package:mymedia/data/video_metadata_service.dart';
import 'package:mymedia/domain/video.dart';

class _FakeTokenStore extends SecureTokenStore {
  _FakeTokenStore(this.token);

  final String? token;

  @override
  Future<String?> readTmdbToken() async => token;
}

class _FakeTmdbApi extends TmdbApi {
  _FakeTmdbApi({
    this.movieMatches = const [],
    this.showMatches = const [],
    this.error,
  }) : super(token: 'fake');

  final List<TmdbMatch> movieMatches;
  final List<TmdbMatch> showMatches;
  final Object? error;
  final List<String> movieQueries = [];
  final List<String> showQueries = [];

  @override
  Future<List<TmdbMatch>> searchMovies(String query, {int? year}) async {
    movieQueries.add(query);
    if (error != null) throw error!;
    return movieMatches;
  }

  @override
  Future<List<TmdbMatch>> searchShows(String query, {int? year}) async {
    showQueries.add(query);
    if (error != null) throw error!;
    return showMatches;
  }

  @override
  void close() {}
}

class _FakeImageCache extends TmdbImageCache {
  @override
  Future<String?> download(String? url, int tmdbId) async {
    return url == null ? null : '/tmp/tmdb_$tmdbId.jpg';
  }
}

const _inception = TmdbMatch(
  id: 27205,
  title: '盗梦空间',
  originalTitle: 'Inception',
  year: 2010,
  overview: '梦境窃贼的故事',
  posterPath: '/inception.jpg',
);

const _interstellar = TmdbMatch(
  id: 157336,
  title: '星际穿越',
  originalTitle: 'Interstellar',
  year: 2014,
  overview: '穿越虫洞',
  posterPath: '/interstellar.jpg',
);

const _breakingBad = TmdbMatch(
  id: 1396,
  title: '绝命毒师',
  originalTitle: 'Breaking Bad',
  year: 2008,
  overview: '化学老师的故事',
  posterPath: '/bb.jpg',
);

const _betterCallSaul = TmdbMatch(
  id: 60059,
  title: '风骚律师',
  originalTitle: 'Better Call Saul',
  year: 2015,
  overview: '律师的故事',
  posterPath: '/bcs.jpg',
);

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedLibrary() async {
    await db.upsertVideos([
      VideosCompanion.insert(
        id: 'movie-1',
        accountId: 'acc',
        path: '/Movies/Inception.2010.mkv',
        title: 'Inception',
        kind: const Value('movie'),
        year: const Value(2010),
        metadataState: const Value('failed'),
        lastSeenAt: Value(DateTime.now()),
      ),
      VideosCompanion.insert(
        id: 'movie-2',
        accountId: 'acc',
        path: '/Movies/Interstellar.2014.mkv',
        title: 'Interstellar',
        kind: const Value('movie'),
        year: const Value(2014),
        metadataState: const Value('local'),
        lastSeenAt: Value(DateTime.now()),
      ),
      VideosCompanion.insert(
        id: 'ep-1',
        accountId: 'acc',
        path: '/TV/Breaking Bad/S01E01.mkv',
        title: 'Pilot',
        kind: const Value('episode'),
        showTitle: const Value('Breaking Bad'),
        season: const Value(1),
        episode: const Value(1),
        metadataState: const Value('failed'),
        lastSeenAt: Value(DateTime.now()),
      ),
      VideosCompanion.insert(
        id: 'ep-2',
        accountId: 'acc',
        path: '/TV/Breaking Bad/S01E02.mkv',
        title: 'Cat in the Bag',
        kind: const Value('episode'),
        showTitle: const Value('Breaking Bad'),
        season: const Value(1),
        episode: const Value(2),
        metadataState: const Value('failed'),
        lastSeenAt: Value(DateTime.now()),
      ),
      VideosCompanion.insert(
        id: 'ep-other',
        accountId: 'acc',
        path: '/TV/Better Call Saul/S01E01.mkv',
        title: 'Uno',
        kind: const Value('episode'),
        showTitle: const Value('Better Call Saul'),
        season: const Value(1),
        episode: const Value(1),
        metadataState: const Value('failed'),
        lastSeenAt: Value(DateTime.now()),
      ),
    ]);
  }

  VideoMetadataService serviceWith(
    _FakeTmdbApi api, {
    String? token = 'token',
  }) {
    return VideoMetadataService(
      db,
      _FakeTokenStore(token),
      apiFactory: (_) => api,
      images: _FakeImageCache(),
      requestDelay: Duration.zero,
    );
  }

  test('video rows expose their metadata state to the domain model', () async {
    await seedLibrary();
    final items = await db.watchVideos().first;
    final byId = {
      for (final row in items) row.id: row.toDomain(),
    };
    expect(byId['movie-1']!.metadataState, VideoMetadataState.failed);
    expect(byId['movie-1']!.needsRescrape, isTrue);
    expect(byId['movie-2']!.metadataState, VideoMetadataState.local);
    expect(byId['movie-2']!.needsRescrape, isFalse);
  });

  test('rescrapeVideo matches a movie and stores it as scraped', () async {
    await seedLibrary();
    final api = _FakeTmdbApi(movieMatches: const [_inception]);
    final service = serviceWith(api);

    final outcome = await service.rescrapeVideo('movie-1');

    expect(outcome.kind, VideoScrapeOutcomeKind.scraped);
    expect(outcome.match?.title, '盗梦空间');
    expect(api.movieQueries, ['Inception']);

    final row = await db.getVideo('movie-1');
    expect(row!.title, '盗梦空间');
    expect(row.overview, '梦境窃贼的故事');
    expect(row.posterPath, '/tmp/tmdb_27205.jpg');
    expect(row.tmdbId, 27205);
    expect(row.metadataState, 'scraped');
  });

  test('rescrapeVideo reports no match and keeps the failure flag', () async {
    await seedLibrary();
    final service = serviceWith(_FakeTmdbApi());

    final outcome = await service.rescrapeVideo('movie-1');

    expect(outcome.kind, VideoScrapeOutcomeKind.noResult);
    final row = await db.getVideo('movie-1');
    expect(row!.metadataState, 'failed');
    expect(row.title, 'Inception');
  });

  test('rescrapeVideo reports a missing TMDB key without calling TMDB',
      () async {
    await seedLibrary();
    final api = _FakeTmdbApi(movieMatches: const [_inception]);
    final service = serviceWith(api, token: null);

    final outcome = await service.rescrapeVideo('movie-1');

    expect(outcome.kind, VideoScrapeOutcomeKind.notConfigured);
    expect(api.movieQueries, isEmpty);
  });

  test('rescrapeVideo surfaces request failures with the original error',
      () async {
    await seedLibrary();
    final api = _FakeTmdbApi(
      error: TmdbException('TMDB 网络请求失败', kind: TmdbErrorKind.network),
    );
    final service = serviceWith(api);

    final outcome = await service.rescrapeVideo('movie-1');

    expect(outcome.kind, VideoScrapeOutcomeKind.failed);
    expect(outcome.error, isA<TmdbException>());
    final row = await db.getVideo('movie-1');
    expect(row!.metadataState, 'failed');
  });

  test('rescrapeVideo on an episode updates its whole show only', () async {
    await seedLibrary();
    final api = _FakeTmdbApi(showMatches: const [_breakingBad]);
    final service = serviceWith(api);

    final outcome = await service.rescrapeVideo('ep-1');

    expect(outcome.kind, VideoScrapeOutcomeKind.scraped);
    expect(api.showQueries, ['Breaking Bad']);

    for (final id in ['ep-1', 'ep-2']) {
      final row = await db.getVideo(id);
      expect(row!.showDisplayTitle, '绝命毒师');
      expect(row.posterPath, '/tmp/tmdb_1396.jpg');
      expect(row.tmdbId, 1396);
      expect(row.metadataState, 'scraped');
    }
    final other = await db.getVideo('ep-other');
    expect(other!.metadataState, 'failed');
    expect(other.showDisplayTitle, isNull);
  });

  test('searchCandidates returns every match so the user can pick', () async {
    final api = _FakeTmdbApi(
      movieMatches: const [_inception, _interstellar],
    );
    final service = serviceWith(api);

    final matches = await service.searchCandidates(
      '穿越',
      kind: VideoKind.movie,
    );

    expect(matches.map((match) => match.id).toList(), [27205, 157336]);
    expect(api.movieQueries, ['穿越']);
  });

  test('searchCandidates asks for the TMDB key error when missing', () async {
    final service = serviceWith(_FakeTmdbApi(), token: '  ');
    await expectLater(
      service.searchCandidates('x', kind: VideoKind.movie),
      throwsA(
        isA<TmdbException>().having(
          (error) => error.kind,
          'kind',
          TmdbErrorKind.noKey,
        ),
      ),
    );
  });

  test('bindVideo writes the picked match to one movie row', () async {
    await seedLibrary();
    final service = serviceWith(_FakeTmdbApi());

    await service.bindVideo('movie-1', _interstellar);

    final row = await db.getVideo('movie-1');
    expect(row!.title, '星际穿越');
    expect(row.year, 2014);
    expect(row.tmdbId, 157336);
    expect(row.metadataState, 'scraped');
  });

  test('bindShow writes the picked show to every episode', () async {
    await seedLibrary();
    final service = serviceWith(_FakeTmdbApi());

    await service.bindShow(['ep-other'], _betterCallSaul);

    final row = await db.getVideo('ep-other');
    expect(row!.showDisplayTitle, '风骚律师');
    expect(row.tmdbId, 60059);
    expect(row.metadataState, 'scraped');
    final untouched = await db.getVideo('ep-1');
    expect(untouched!.showDisplayTitle, isNull);
  });

  test('videoShows derive a failed state from their episodes', () async {
    await seedLibrary();
    final rows = (await db.watchVideos().first)
        .map((row) => row.toDomain())
        .toList();
    final episodes = rows.where((item) => item.isEpisode).toList();
    final show = VideoShow(
      id: 'show:breaking bad',
      title: 'Breaking Bad',
      episodes: episodes.where((e) => e.showTitle == 'Breaking Bad').toList(),
    );
    expect(show.metadataState, VideoMetadataState.failed);
    expect(show.needsRescrape, isTrue);
  });
}
