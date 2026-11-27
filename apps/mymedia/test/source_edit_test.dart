import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/features/sources/openlist_source_dialog.dart';
import 'package:mymedia/features/sources/sources_screen.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/widgets.dart';

Future<AppDatabase> _dbWithSource() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertSource(
    SourcesCompanion.insert(
      id: 'ol-1',
      kind: 'openList',
      label: '客厅 NAS',
      baseUrl: const Value('http://192.168.1.10:5244'),
      username: const Value('admin'),
      rootPath: const Value('/Music'),
    ),
  );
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
  await tester.pump(const Duration(milliseconds: 400));
}

Finder _fieldWithText(String text) => find.byWidgetPredicate(
  (widget) => widget is EditableText && widget.controller.text == text,
);

Future<void> _openEditor(WidgetTester tester, String label) async {
  final card = find.ancestor(
    of: find.text(label),
    matching: find.byType(SurfaceCard),
  );
  await tester.tap(
    find.descendant(of: card, matching: find.byTooltip('媒体源操作')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('编辑媒体源'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('source form fits a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: OpenListSourceSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(OpenListSourceForm), findsOneWidget);
    expect(find.text('http'), findsOneWidget);
    expect(find.text('IP 或域名'), findsOneWidget);
    expect(find.text('端口可留空：http 使用 5244，https 使用 443。'), findsOneWidget);
    expect(tester.getSize(find.byType(PopupMenuButton<String>)).height, 48);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('https').last);
    await tester.pumpAndSettle();

    expect(find.text('443'), findsOneWidget);
  });

  testWidgets('edits a source from the card menu without re-login', (
    tester,
  ) async {
    final db = await _dbWithSource();
    await _pumpSources(tester, db);

    expect(find.text('客厅 NAS'), findsOneWidget);
    await _openEditor(tester, '客厅 NAS');

    expect(find.byType(OpenListSourceSheet), findsOneWidget);
    expect(find.text('编辑 OpenList'), findsOneWidget);
    expect(_fieldWithText('192.168.1.10'), findsOneWidget);
    expect(_fieldWithText('5244'), findsOneWidget);
    expect(_fieldWithText('admin'), findsOneWidget);
    expect(_fieldWithText('/Music'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '书房 NAS');
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    expect(find.byType(OpenListSourceSheet), findsNothing);
    final row = await db.getSource('ol-1');
    expect(row?.label, '书房 NAS');
    expect(row?.baseUrl, 'http://192.168.1.10:5244');
    expect(row?.username, 'admin');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('asks for the password when the address changes', (tester) async {
    final db = await _dbWithSource();
    await _pumpSources(tester, db);

    await _openEditor(tester, '客厅 NAS');

    await tester.enterText(find.byType(TextFormField).at(1), '192.168.1.11');
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    expect(find.text('修改地址或用户名后需重新输入密码'), findsOneWidget);
    expect(find.byType(OpenListSourceSheet), findsOneWidget);

    final row = await db.getSource('ol-1');
    expect(row?.baseUrl, 'http://192.168.1.10:5244');

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
