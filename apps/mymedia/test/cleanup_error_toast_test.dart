import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/library_cleanup_service.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/scan.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:mymedia/features/sources/source_scan_panel.dart';
import 'package:mymedia/features/sources/sources_screen.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

// Locks the cleanup failure toasts (sources_screen _cleanupStale and
// source_scan_panel _confirmEmptyScan): they go through showErrorToast, so
// the user sees the fixed copy + 重试 and never the raw error text.

class _MemorySecrets extends SecureTokenStore {
  @override
  Future<void> saveSecret(String sourceId, String secret) async {}

  @override
  Future<String?> readSecret(String sourceId) async => null;

  @override
  Future<void> deleteSecret(String sourceId) async {}
}

/// Counting still works (the UI reaches the confirm dialog), but the cleanup
/// itself fails with a raw technical error.
class _FailingCleanup extends LibraryCleanupService {
  _FailingCleanup(super.db);

  @override
  Future<StaleEntryCount> cleanupStale(
    String accountId, {
    ScanMedia? media,
  }) async {
    throw StateError('sqlite: disk I/O error');
  }
}

Future<AppDatabase> _dbWithStaleSource() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertSource(
    SourcesCompanion.insert(
      id: 'dav-1',
      kind: 'webdav',
      label: '客厅 NAS',
      baseUrl: const Value('http://127.0.0.1:5006/dav'),
      username: const Value('admin'),
      rootPath: const Value('/Music'),
    ),
  );
  await db.upsertTracks([
    TracksCompanion.insert(
      id: 'gone',
      accountId: 'dav-1',
      path: '/Music/gone.flac',
      title: 'Gone',
      lastSeenAt: Value(DateTime(2026, 1, 1)),
    ),
  ]);
  await db.recordScanMarker(
    accountId: 'dav-1',
    media: ScanMedia.audio,
    startedAt: DateTime.now(),
  );
  return db;
}

Future<void> _flushIo(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _pumpSources(WidgetTester tester, AppDatabase db) async {
  tester.view.physicalSize = const Size(1000, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        secureTokenStoreProvider.overrideWithValue(_MemorySecrets()),
        libraryCleanupServiceProvider.overrideWithValue(_FailingCleanup(db)),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) =>
            ToastHost(child: child ?? const SizedBox.shrink()),
        home: const Scaffold(body: SourcesScreen()),
      ),
    ),
  );
  await tester.pump();
  await _flushIo(tester);
}

void main() {
  testWidgets('a failed manual cleanup shows the fixed toast, not the error', (
    tester,
  ) async {
    final db = await _dbWithStaleSource();
    await _pumpSources(tester, db);

    final card = find.byKey(const ValueKey('source-card-dav-1'));
    expect(card, findsOneWidget);
    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('媒体源操作')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('清理已消失条目'));
    await tester.pumpAndSettle();

    expect(find.text('清理已消失的条目'), findsOneWidget);
    await tester.tap(find.text('清理 1 条'));
    await tester.pumpAndSettle();
    await _flushIo(tester);

    expect(find.text('出了点问题'), findsOneWidget);
    expect(find.text('先重试一次；还不行就把日志发给开发者'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('disk I/O error'), findsNothing);
    // Nothing was removed: the failure leaves the index untouched.
    expect((await db.getTracks()).length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  });

  testWidgets('a failed 清空索引 after a 0-entry scan shows the fixed toast', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.upsertTracks([
      TracksCompanion.insert(
        id: 'gone',
        accountId: 'dav-1',
        path: '/Music/gone.flac',
        title: 'Gone',
        lastSeenAt: Value(DateTime(2026, 1, 1)),
      ),
    ]);

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const _ScanHost(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const Scaffold(body: Text('设置')),
        ),
      ],
    );
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sourceServiceProvider.overrideWithValue(
            _StubSourceService(db, _EmptySource()),
          ),
          secureTokenStoreProvider.overrideWithValue(_MemorySecrets()),
          libraryCleanupServiceProvider.overrideWithValue(_FailingCleanup(db)),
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

    await tester.tap(find.text('开始扫描'));
    await _pumpFrames(tester);

    expect(find.text('这次没扫到任何内容'), findsOneWidget);
    await tester.tap(find.text('清空索引'));
    await _pumpFrames(tester);

    expect(find.text('出了点问题'), findsOneWidget);
    expect(find.text('先重试一次；还不行就把日志发给开发者'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('disk I/O error'), findsNothing);
    expect((await db.getTracks()).length, 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    await db.close();
  });
}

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

class _ScanHost extends ConsumerWidget {
  const _ScanHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: FilledButton(
          onPressed: () => runSourceScan(
            context: context,
            ref: ref,
            source: _config,
            mode: SourceScanMode.audio,
          ),
          child: const Text('开始扫描'),
        ),
      ),
    );
  }
}

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 120));
  }
  await tester.pump(const Duration(milliseconds: 400));
}
