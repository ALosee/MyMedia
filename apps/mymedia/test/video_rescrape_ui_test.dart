import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/tmdb_api.dart';
import 'package:mymedia/data/tmdb_image_cache.dart';
import 'package:mymedia/data/video_metadata_service.dart';
import 'package:mymedia/domain/video.dart';
import 'package:mymedia/features/video/video_library_screen.dart';
import 'package:mymedia/features/video/video_rescrape_dialog.dart';
import 'package:mymedia/ui/theme.dart';

class _FakeTokenStore extends SecureTokenStore {
  _FakeTokenStore(this.token);

  final String? token;

  @override
  Future<String?> readTmdbToken() async => token;
}

class _FakeTmdbApi extends TmdbApi {
  _FakeTmdbApi({this.movieMatches = const []}) : super(token: 'fake');

  final List<TmdbMatch> movieMatches;
  final List<String> queries = [];

  @override
  Future<List<TmdbMatch>> searchMovies(String query, {int? year}) async {
    queries.add(query);
    return query.contains('Inception') || query.contains('盗梦')
        ? movieMatches
        : const [];
  }

  @override
  void close() {}
}

class _FakeImageCache extends TmdbImageCache {
  @override
  Future<String?> download(String? url, int tmdbId) async => null;
}

const _inception = TmdbMatch(
  id: 27205,
  title: '盗梦空间',
  originalTitle: 'Inception',
  year: 2010,
  overview: '梦境窃贼的故事',
  posterPath: null,
);

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> seedFailedMovie() async {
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
    ]);
  }

  testWidgets('video library marks failed scrapes and offers both actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await seedFailedMovie();
    final service = VideoMetadataService(
      db,
      _FakeTokenStore('token'),
      apiFactory: (_) => _FakeTmdbApi(movieMatches: const [_inception]),
      images: _FakeImageCache(),
      requestDelay: Duration.zero,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          videoMetadataServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: VideoLibraryScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Inception'), findsOneWidget);
    expect(find.textContaining('未匹配'), findsOneWidget);

    await tester.tap(find.byTooltip('影片操作'));
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('重新刮削'), findsOneWidget);
    expect(find.text('改绑为其他影片…'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('re-bind dialog searches TMDB and applies the picked match', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = VideoMetadataService(
      db,
      _FakeTokenStore('token'),
      apiFactory: (_) => _FakeTmdbApi(movieMatches: const [_inception]),
      images: _FakeImageCache(),
      requestDelay: Duration.zero,
    );
    TmdbMatch? bound;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [videoMetadataServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => VideoRescrapeDialog(
                      kind: VideoKind.movie,
                      initialQuery: 'Inception',
                      onBind: (match) async => bound = match,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('重新刮削'), findsOneWidget);
    expect(find.text('盗梦空间'), findsOneWidget);
    expect(find.text('2010 · Inception'), findsOneWidget);

    await tester.tap(find.text('盗梦空间'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(bound?.id, 27205);
    expect(find.text('盗梦空间'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('re-bind dialog asks for the TMDB key when it is missing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final service = VideoMetadataService(
      db,
      _FakeTokenStore(null),
      apiFactory: (_) => _FakeTmdbApi(),
      images: _FakeImageCache(),
      requestDelay: Duration.zero,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [videoMetadataServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => VideoRescrapeDialog(
                      kind: VideoKind.movie,
                      initialQuery: 'Inception',
                      onBind: (_) async {},
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('还没设置 TMDB Key'), findsOneWidget);
    expect(find.text('在 设置 → 视频 里填一个 Key 才能刮削'), findsOneWidget);
    expect(find.text('去设置'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
