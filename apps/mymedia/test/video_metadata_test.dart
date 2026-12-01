import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/tmdb_api.dart';
import 'package:mymedia/data/tmdb_image_cache.dart';
import 'package:mymedia/data/video_metadata_service.dart';

class _FakeTokenStore extends SecureTokenStore {
  _FakeTokenStore(this.token);

  final String? token;

  @override
  Future<String?> readTmdbToken() async => token;
}

class _FakeTmdbApi extends TmdbApi {
  _FakeTmdbApi() : super(token: 'fake');

  @override
  Future<TmdbMatch?> searchMovie(String query, {int? year}) async {
    return const TmdbMatch(
      id: 27205,
      title: '盗梦空间',
      originalTitle: 'Inception',
      year: 2010,
      overview: '梦境窃贼的故事',
      posterPath: '/inception.jpg',
    );
  }

  @override
  Future<TmdbMatch?> searchShow(String query, {int? year}) async {
    return const TmdbMatch(
      id: 1396,
      title: '绝命毒师',
      originalTitle: 'Breaking Bad',
      year: 2008,
      overview: '化学老师的故事',
      posterPath: '/bb.jpg',
    );
  }

  @override
  void close() {}
}

class _FakeImageCache extends TmdbImageCache {
  @override
  Future<String?> download(String? url, int tmdbId) async {
    return '/tmp/tmdb_$tmdbId.jpg';
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('scrapes movies and groups episodes by show', () async {
    await db.upsertVideos([
      VideosCompanion.insert(
        id: 'movie-1',
        accountId: 'acc',
        path: '/Movies/Inception.2010.mkv',
        title: 'Inception',
        kind: const Value('movie'),
        year: const Value(2010),
        metadataState: const Value('local'),
        lastSeenAt: Value(DateTime.now()),
      ),
      VideosCompanion.insert(
        id: 'episode-1',
        accountId: 'acc',
        path: '/TV/Breaking Bad/S01E01.mkv',
        title: 'Pilot',
        kind: const Value('episode'),
        showTitle: const Value('Breaking Bad'),
        season: const Value(1),
        episode: const Value(1),
        metadataState: const Value('local'),
        lastSeenAt: Value(DateTime.now()),
      ),
      VideosCompanion.insert(
        id: 'episode-2',
        accountId: 'acc',
        path: '/TV/Breaking Bad/S01E02.mkv',
        title: 'Cat in the Bag',
        kind: const Value('episode'),
        showTitle: const Value('Breaking Bad'),
        season: const Value(1),
        episode: const Value(2),
        metadataState: const Value('local'),
        lastSeenAt: Value(DateTime.now()),
      ),
    ]);

    final service = VideoMetadataService(
      db,
      _FakeTokenStore('token'),
      apiFactory: (_) => _FakeTmdbApi(),
      images: _FakeImageCache(),
      requestDelay: Duration.zero,
    );

    final result = await service.scrapeSource('acc');

    expect(result.configured, isTrue);
    expect(result.scraped, 2);
    expect(result.total, 2);

    final rows = await db.getVideosForAccount('acc');
    final movie = rows.firstWhere((row) => row.id == 'movie-1');
    expect(movie.title, '盗梦空间');
    expect(movie.overview, '梦境窃贼的故事');
    expect(movie.posterPath, '/tmp/tmdb_27205.jpg');
    expect(movie.metadataState, 'scraped');

    final episodes = rows.where((row) => row.kind == 'episode').toList();
    expect(episodes.length, 2);
    for (final episode in episodes) {
      expect(episode.showDisplayTitle, '绝命毒师');
      expect(episode.overview, '化学老师的故事');
      expect(episode.posterPath, '/tmp/tmdb_1396.jpg');
      expect(episode.metadataState, 'scraped');
    }
  });

  test('skips scraping when no TMDB token is configured', () async {
    final service = VideoMetadataService(
      db,
      _FakeTokenStore(null),
      apiFactory: (_) => _FakeTmdbApi(),
      images: _FakeImageCache(),
      requestDelay: Duration.zero,
    );

    final result = await service.scrapeSource('acc');

    expect(result.configured, isFalse);
    expect(result.total, 0);
  });
}
