import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/data/sources/source_adapter.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';
import 'package:mymedia/features/sources/source_editor_panel.dart';
import 'package:mymedia/features/sources/sources_screen.dart';
import 'package:mymedia/ui/theme.dart';

class _PassThroughAdapter extends SourceAdapter {
  _PassThroughAdapter(this._kind);

  final SourceKind _kind;
  int verified = 0;

  @override
  SourceKind get kind => _kind;

  @override
  Future<MediaSource> create(SourceConfig config, {String? secret}) {
    throw UnimplementedError();
  }

  @override
  Future<void> verify(SourceConfig config, {String? secret}) async {
    verified++;
  }
}

Future<AppDatabase> _seededDb() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await DemoSeeder(db).seedIfNeeded();
  return db;
}

Future<void> _pumpSources(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(body: SourcesScreen()),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 800));
}

Future<void> _cleanup(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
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

void main() {
  testWidgets('add source opens a bottom sheet with a type picker on phones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = await _seededDb();
    await _pumpSources(tester, db);

    expect(find.text('添加媒体源'), findsOneWidget);
    await tester.tap(find.text('添加媒体源'));
    await tester.pumpAndSettle();

    expect(find.byType(SourceEditorPanel), findsOneWidget);
    expect(
      find.byKey(const ValueKey('adaptive-panel-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('adaptive-panel-drawer')),
      findsNothing,
    );
    expect(find.textContaining('选择一种存储类型'), findsNothing);
    expect(find.text('WebDAV'), findsOneWidget);
    expect(find.text('SMB'), findsOneWidget);
    expect(find.text('本地目录'), findsOneWidget);

    // Tapping outside must not throw away a form in progress.
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.byType(SourceEditorPanel), findsOneWidget);

    await tester.tap(find.text('WebDAV'));
    await tester.pumpAndSettle();
    expect(find.text('添加 WebDAV'), findsOneWidget);
    expect(find.text('连接并保存'), findsOneWidget);

    await tester.tap(find.byTooltip('返回选择类型'));
    await tester.pumpAndSettle();
    expect(find.text('添加媒体源'), findsWidgets);
    expect(find.text('连接并保存'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceEditorPanel), findsNothing);

    await _cleanup(tester, db);
  });

  testWidgets('add source opens a right-side drawer on wide screens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = await _seededDb();
    await _pumpSources(tester, db);

    await tester.tap(find.text('添加媒体源'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('adaptive-panel-drawer')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('adaptive-panel-sheet')), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('SMB'), findsOneWidget);
    expect(find.text('本地目录'), findsOneWidget);

    // The drawer keeps a margin from the right edge so all corners stay
    // rounded and visible.
    final drawer = tester.getRect(
      find.byKey(const ValueKey('adaptive-panel-drawer')),
    );
    expect(drawer.right, closeTo(1190, 1));
    expect(drawer.height, greaterThan(700));

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(SourceEditorPanel), findsNothing);

    await _cleanup(tester, db);
  });

  testWidgets('adds a local directory source and groups it under local storage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final dir = Directory.systemTemp.createTempSync('mymedia_add_local_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    Directory('${dir.path}/Music').createSync();
    File('${dir.path}/Music/a.flac').writeAsBytesSync([1, 2, 3]);

    final originalAdapter = sourceAdapters[SourceKind.local]!;
    final fakeAdapter = _PassThroughAdapter(SourceKind.local);
    sourceAdapters[SourceKind.local] = fakeAdapter;
    addTearDown(() => sourceAdapters[SourceKind.local] = originalAdapter);

    final db = await _seededDb();
    await _pumpSources(tester, db);

    await tester.tap(find.text('添加媒体源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地目录'));
    await tester.pumpAndSettle();

    expect(find.text('添加本地目录'), findsOneWidget);
    expect(find.text('添加并保存'), findsOneWidget);
    // Field order: name, media directory, music subfolder, video subfolder.
    await tester.enterText(find.byType(TextFormField).at(1), dir.path);
    await tester.tap(find.text('添加并保存'));
    await _flushIo(tester);

    expect(fakeAdapter.verified, 1);
    expect(find.byType(SourceEditorPanel), findsNothing);
    expect(find.text('本地存储'), findsOneWidget);
    expect(find.text('本地媒体'), findsWidgets);

    final rows = await db.getSources();
    final local = rows.singleWhere((row) => row.kind == 'local');
    expect(local.baseUrl, dir.path);
    expect(local.rootPath, '/');

    await _cleanup(tester, db);
  });
}
