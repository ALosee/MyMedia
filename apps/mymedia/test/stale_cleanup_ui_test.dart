import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/domain/scan.dart';
import 'package:mymedia/features/sources/sources_screen.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/toast.dart';

class _MemorySecrets extends SecureTokenStore {
  final Map<String, String> secrets = {};

  @override
  Future<void> saveSecret(String sourceId, String secret) async {
    secrets[sourceId] = secret;
  }

  @override
  Future<String?> readSecret(String sourceId) async => secrets[sourceId];

  @override
  Future<void> deleteSecret(String sourceId) async {
    secrets.remove(sourceId);
  }
}

Future<AppDatabase> _dbWithSource() async {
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
  return db;
}

Future<void> _pumpSources(
  WidgetTester tester,
  AppDatabase db,
  _MemorySecrets secrets,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        secureTokenStoreProvider.overrideWithValue(secrets),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) => ToastHost(
          child: child ?? const SizedBox.shrink(),
        ),
        home: const Scaffold(body: SourcesScreen()),
      ),
    ),
  );
  await tester.pump();
  await _flushIo(tester);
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

Future<void> _openMenu(WidgetTester tester) async {
  final card = find.byKey(const ValueKey('source-card-dav-1'));
  expect(card, findsOneWidget);
  await tester.tap(
    find.descendant(of: card, matching: find.byTooltip('媒体源操作')),
  );
  await tester.pumpAndSettle();
}

Future<void> _cleanup(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
}

void main() {
  testWidgets('source card menu cleans up stale entries only after confirm', (
    tester,
  ) async {
    final db = await _dbWithSource();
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
    final secrets = _MemorySecrets();
    await _pumpSources(tester, db, secrets);

    await _openMenu(tester);
    expect(find.text('清理已消失条目'), findsOneWidget);
    await tester.tap(find.text('清理已消失条目'));
    await tester.pumpAndSettle();

    expect(find.text('清理已消失的条目'), findsOneWidget);
    expect(find.textContaining('有 1 条记录在源中已经找不到了'), findsOneWidget);
    expect(find.textContaining('收藏会保留'), findsOneWidget);
    expect(find.text('清理 1 条'), findsOneWidget);

    // Cancelling keeps every row.
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('清理已消失的条目'), findsNothing);
    expect((await db.getTracks()).length, 1);

    await _openMenu(tester);
    await tester.tap(find.text('清理已消失条目'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清理 1 条'));
    await tester.pumpAndSettle();
    await _flushIo(tester);

    expect(find.text('清理已消失的条目'), findsNothing);
    expect(await db.getTracks(), isEmpty);
    expect(find.text('已清理 1 条'), findsOneWidget);

    await _cleanup(tester, db);
  });

  testWidgets('cleanup entry is disabled while nothing is stale', (
    tester,
  ) async {
    final db = await _dbWithSource();
    await db.upsertTracks([
      TracksCompanion.insert(
        id: 'fresh',
        accountId: 'dav-1',
        path: '/Music/fresh.flac',
        title: 'Fresh',
      ),
    ]);
    final secrets = _MemorySecrets();
    await _pumpSources(tester, db, secrets);

    await _openMenu(tester);
    expect(find.text('清理已消失条目'), findsOneWidget);
    await tester.tap(find.text('清理已消失条目'));
    await tester.pumpAndSettle();

    // Disabled: no dialog, the menu stays open and nothing is removed.
    expect(find.text('清理已消失的条目'), findsNothing);
    expect(find.text('清理已消失条目'), findsOneWidget);
    expect((await db.getTracks()).length, 1);

    await _cleanup(tester, db);
  });
}
