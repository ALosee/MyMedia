import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/sources/source_adapter.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:mymedia/features/sources/source_editor_panel.dart';
import 'package:mymedia/features/sources/source_type_ui.dart';
import 'package:mymedia/features/sources/sources_screen.dart';
import 'package:mymedia/ui/theme.dart';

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

class _RecordingAdapter extends SourceAdapter {
  _RecordingAdapter(this._kind, {this.requiresSecret = false});

  final SourceKind _kind;
  @override
  final bool requiresSecret;
  final List<String?> secrets = [];
  final List<SourceConfig> configs = [];

  @override
  SourceKind get kind => _kind;

  @override
  Future<MediaSource> create(SourceConfig config, {String? secret}) {
    throw UnimplementedError();
  }

  @override
  Future<void> verify(SourceConfig config, {String? secret}) async {
    configs.add(config);
    secrets.add(secret);
  }
}

Future<AppDatabase> _dbWithSource(String baseUrl) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertSource(
    SourcesCompanion.insert(
      id: 'dav-1',
      kind: 'webdav',
      label: '客厅 NAS',
      baseUrl: Value(baseUrl),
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
        home: const Scaffold(body: SourcesScreen()),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _fieldWithText(String text) => find.byWidgetPredicate(
  (widget) => widget is EditableText && widget.controller.text == text,
);

Future<void> _openEditor(WidgetTester tester) async {
  final card = find.byKey(const ValueKey('source-card-dav-1'));
  expect(card, findsOneWidget);
  await tester.tap(
    find.descendant(of: card, matching: find.byTooltip('媒体源操作')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('编辑媒体源'));
  await tester.pumpAndSettle();
}

Future<void> _flushIo(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _cleanup(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
}

void main() {
  testWidgets('WebDAV form fits a narrow phone and switches schemes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: SourceEditorPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebDAV'));
    await tester.pumpAndSettle();

    expect(find.text('添加 WebDAV'), findsOneWidget);
    expect(find.text('http'), findsOneWidget);
    expect(find.text('IP 或域名'), findsOneWidget);
    expect(find.text('忽略证书错误'), findsNothing);
    expect(tester.getSize(find.byType(PopupMenuButton<String>)).height, 48);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('https').last);
    await tester.pumpAndSettle();

    expect(find.text('443'), findsOneWidget);
    expect(find.text('忽略证书错误'), findsOneWidget);
  });

  testWidgets('edits a source from the card menu without re-entering password', (
    tester,
  ) async {
    final originalAdapter = sourceAdapters[SourceKind.webdav]!;
    final adapter = _RecordingAdapter(SourceKind.webdav, requiresSecret: true);
    sourceAdapters[SourceKind.webdav] = adapter;
    addTearDown(() => sourceAdapters[SourceKind.webdav] = originalAdapter);

    const baseUrl = 'http://127.0.0.1:5006/dav';
    final db = await _dbWithSource(baseUrl);
    final secrets = _MemorySecrets()..secrets['dav-1'] = 'test-pass';
    await _pumpSources(tester, db, secrets);

    expect(find.text('客厅 NAS'), findsOneWidget);
    expect(find.text('网络存储'), findsOneWidget);
    expect(find.text(baseUrl), findsOneWidget);
    await _openEditor(tester);

    expect(find.byType(SourceEditorPanel), findsOneWidget);
    expect(find.text('编辑 WebDAV'), findsOneWidget);
    expect(_fieldWithText('127.0.0.1'), findsOneWidget);
    expect(_fieldWithText('5006'), findsOneWidget);
    expect(_fieldWithText('admin'), findsOneWidget);
    expect(_fieldWithText('/Music'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '书房 NAS');
    await tester.tap(find.text('保存修改'));
    await tester.pump();
    await _flushIo(tester);

    expect(find.byType(SourceEditorPanel), findsNothing);
    final row = await db.getSource('dav-1');
    expect(row?.label, '书房 NAS');
    expect(row?.baseUrl, baseUrl);
    expect(row?.username, 'admin');
    expect(row?.rootPath, '/Music');
    // The stored password was reused and the connection was verified.
    expect(adapter.configs, hasLength(1));
    expect(adapter.configs.single.id, 'dav-1');
    expect(adapter.configs.single.baseUrl, baseUrl);
    expect(adapter.secrets.single, 'test-pass');
    expect(secrets.secrets['dav-1'], 'test-pass');

    await _cleanup(tester, db);
  });

  testWidgets('asks for the password when the address changes', (tester) async {
    final db = await _dbWithSource('http://127.0.0.1:5006/dav');
    final secrets = _MemorySecrets()..secrets['dav-1'] = 'test-pass';
    await _pumpSources(tester, db, secrets);

    await _openEditor(tester);
    // Field order: name, host, port, path, username, password.
    await tester.enterText(find.byType(TextFormField).at(1), '192.168.1.11');
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    expect(find.text('修改连接地址或用户名后需要重新输入密码'), findsOneWidget);
    expect(find.byType(SourceEditorPanel), findsOneWidget);

    final row = await db.getSource('dav-1');
    expect(row?.baseUrl, 'http://127.0.0.1:5006/dav');

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await _cleanup(tester, db);
  });

  testWidgets('local directory form validates the path', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final secrets = _MemorySecrets();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          secureTokenStoreProvider.overrideWithValue(secrets),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: SourceEditorPanel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地目录'));
    await tester.pumpAndSettle();

    expect(find.text('添加本地目录'), findsOneWidget);
    expect(find.text('浏览'), findsOneWidget);
    await tester.tap(find.text('添加并保存'));
    await tester.pumpAndSettle();
    expect(find.text('请选择或输入媒体目录'), findsOneWidget);

    await _cleanup(tester, db);
  });

  test('source kind metadata groups network kinds together', () {
    expect(SourceKind.webdav.category.title, '网络存储');
    expect(SourceKind.smb.category.title, '网络存储');
    expect(SourceKind.local.category.title, '本地存储');
    expect(SourceKind.demo.category.title, '内置');
  });
}
