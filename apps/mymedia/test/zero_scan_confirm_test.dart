import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:mymedia/features/sources/source_scan_panel.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

const _account = 'dav-1';
const _config = SourceConfig(
  id: _account,
  kind: SourceKind.webdav,
  label: '客厅 NAS',
);

/// A source that completed its scan in full but holds no files at all.
class _EmptySource implements MediaSource {
  @override
  String get id => _account;

  @override
  SourceKind get kind => SourceKind.webdav;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities();

  @override
  Future<List<MediaItem>> list(String path) async => const <MediaItem>[];

  @override
  Future<StreamInfo> resolve(MediaItem item) => throw UnimplementedError();

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async =>
      const <MediaItem>[];

  @override
  Future<void> dispose() async {}
}

class _StubSourceService extends SourceService {
  _StubSourceService(AppDatabase db, this.source)
    : super(db, SecureTokenStore());

  final MediaSource source;

  @override
  Future<MediaSource> sourceFor(String accountId) async => source;

  @override
  Future<void> dispose() async {}
}

class _MemorySecrets extends SecureTokenStore {
  String? tmdb;

  @override
  Future<String?> readTmdbToken() async => tmdb;

  @override
  Future<void> saveTmdbToken(String token) async {
    tmdb = token;
  }

  @override
  Future<void> saveSecret(String sourceId, String secret) async {}

  @override
  Future<String?> readSecret(String sourceId) async => null;

  @override
  Future<void> deleteSecret(String sourceId) async {}
}

class _ScanHost extends ConsumerWidget {
  const _ScanHost({required this.mode});

  final SourceScanMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => runSourceScan(
            context: context,
            ref: ref,
            source: _config,
            mode: mode,
          ),
          child: const Text('开始扫描'),
        ),
      ),
    );
  }
}

Future<void> _pumpHost(
  WidgetTester tester,
  AppDatabase db, {
  SourceScanMode mode = SourceScanMode.audio,
}) async {
  // The real app always runs behind the GoRouter; the scan completion toast
  // offers「配置 TMDB」through it when scraping is unconfigured.
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => _ScanHost(mode: mode),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const Scaffold(body: Text('设置')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sourceServiceProvider.overrideWithValue(
          _StubSourceService(db, _EmptySource()),
        ),
        secureTokenStoreProvider.overrideWithValue(_MemorySecrets()),
      ],
      child: MaterialApp.router(
        theme: AppTheme.dark(),
        routerConfig: router,
        builder: (context, child) =>
            ToastHost(child: child ?? const SizedBox.shrink()),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _tearDown(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
  await db.close();
}

/// Pumps real time (DB + file-less scan are async) without `pumpAndSettle`,
/// which would never settle while the progress panel spins.
Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _pumpFrames(tester);
}

Future<void> _seedAudio(AppDatabase db) async {
  await db.upsertTracks([
    TracksCompanion.insert(
      id: 'gone',
      accountId: _account,
      path: '/Music/gone.flac',
      title: 'Gone',
      lastSeenAt: Value(DateTime(2026, 1, 1)),
    ),
    TracksCompanion.insert(
      id: 'fav',
      accountId: _account,
      path: '/Music/fav.flac',
      title: 'Fav',
      lastSeenAt: Value(DateTime(2026, 1, 1)),
    ),
  ]);
  await db.into(db.favorites).insert(FavoritesCompanion.insert(trackId: 'fav'));
  await db.into(db.playlists).insert(PlaylistsCompanion.insert(id: 'pl-1', name: '通勤'));
  await db
      .into(db.playlistItems)
      .insert(
        PlaylistItemsCompanion.insert(
          playlistId: 'pl-1',
          trackId: 'gone',
          position: 0,
        ),
      );
}

void main() {
  testWidgets('a 0-entry scan asks once and 保留 keeps every row', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedAudio(db);
    await _pumpHost(tester, db);

    await _tapAndSettle(tester, find.text('开始扫描'));

    expect(find.text('这次没扫到任何内容'), findsOneWidget);
    expect(
      find.text(
        '「客厅 NAS」里现在一个文件也没找到。要清掉曲库里现有的 1 条记录吗？收藏会保留。',
      ),
      findsOneWidget,
    );
    // 保留 is the filled (default, safe) action; 清空索引 is a danger text
    // button without a fill.
    expect(find.widgetWithText(FilledButton, '保留'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '清空索引'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '清空索引'), findsNothing);

    await _tapAndSettle(tester, find.text('保留'));

    expect(find.text('这次没扫到任何内容'), findsNothing);
    final rows = await db.getTracks();
    expect(rows.map((row) => row.id).toSet(), {'gone', 'fav'});
    expect(rows.every((row) => !row.missing), isTrue);

    await _tearDown(tester, db);
  });

  testWidgets('tapping outside the 0-entry dialog counts as 保留', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedAudio(db);
    await _pumpHost(tester, db);

    await _tapAndSettle(tester, find.text('开始扫描'));
    expect(find.text('这次没扫到任何内容'), findsOneWidget);

    // Tap outside the centred dialog (on the barrier) = 保留.
    await tester.tapAt(const Offset(8, 300));
    await _pumpFrames(tester);

    expect(find.text('这次没扫到任何内容'), findsNothing);
    expect(
      (await db.getTracks()).map((row) => row.id).toSet(),
      {'gone', 'fav'},
    );

    await _tearDown(tester, db);
  });

  testWidgets('清空索引 clears the index but keeps favourites marked missing', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedAudio(db);
    await _pumpHost(tester, db);

    await _tapAndSettle(tester, find.text('开始扫描'));
    expect(find.text('这次没扫到任何内容'), findsOneWidget);

    await _tapAndSettle(tester, find.text('清空索引'));

    expect(find.text('这次没扫到任何内容'), findsNothing);
    final rows = await db.getTracks();
    expect(rows.map((row) => row.id).toList(), ['fav']);
    expect(rows.single.missing, isTrue);
    expect(await db.isFavorite('fav'), isTrue);

    // The removed track's playlist reference is gone; the playlist stays.
    expect(await db.select(db.playlistItems).get(), isEmpty);
    expect((await db.select(db.playlists).get()).single.id, 'pl-1');
    expect(find.text('已清理 1 条'), findsOneWidget);

    await _tearDown(tester, db);
  });

  testWidgets('a 0-entry video scan clears stale videos and their progress', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.upsertVideos([
      VideosCompanion.insert(
        id: 'vgone',
        accountId: _account,
        path: '/Video/gone.mp4',
        title: 'Gone',
        lastSeenAt: Value(DateTime(2026, 1, 1)),
      ),
    ]);
    await db.upsertVideoProgress(
      VideoProgressCompanion.insert(
        id: 'vgone',
        accountId: _account,
        path: '/Video/gone.mp4',
        title: 'Gone',
        positionMs: const Value(60000),
      ),
    );
    await _pumpHost(tester, db, mode: SourceScanMode.video);

    await _tapAndSettle(tester, find.text('开始扫描'));
    expect(find.text('这次没扫到任何内容'), findsOneWidget);
    expect(find.textContaining('现有的 1 条记录'), findsOneWidget);

    await _tapAndSettle(tester, find.text('清空索引'));

    expect(await db.getVideos(), isEmpty);
    expect(await db.select(db.videoProgress).get(), isEmpty);

    await _tearDown(tester, db);
  });

  testWidgets('a scan that sees nothing and has no rows asks nothing', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await _pumpHost(tester, db);

    await _tapAndSettle(tester, find.text('开始扫描'));

    expect(find.text('这次没扫到任何内容'), findsNothing);
    expect(find.text('扫描完成'), findsOneWidget);

    await _tearDown(tester, db);
  });
}
