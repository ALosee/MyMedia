import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/app.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';

void main() {
  testWidgets('tab switch replaces the previous page immediately', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MyMediaApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('从这里开始'), findsOneWidget);

    await tester.tap(find.text('曲库'));
    await tester.pump();
    await tester.pump();

    expect(find.text('从这里开始'), findsNothing);
    expect(find.text('搜索歌曲、专辑、艺术家'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('navigation dock grows around its own center when pressed', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MyMediaApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    final surface = find.byKey(const ValueKey('navigation-dock-surface'));
    final beforeTopLeft = tester.getTopLeft(surface);
    final beforeBottomRight = tester.getBottomRight(surface);
    final beforeWidth = beforeBottomRight.dx - beforeTopLeft.dx;
    final beforeCenterX = (beforeTopLeft.dx + beforeBottomRight.dx) / 2;

    final gesture = await tester.startGesture(
      Offset(beforeCenterX, (beforeTopLeft.dy + beforeBottomRight.dy) / 2),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final topLeft = tester.getTopLeft(surface);
    final bottomRight = tester.getBottomRight(surface);
    final grownWidth = bottomRight.dx - topLeft.dx;
    expect(grownWidth, greaterThan(beforeWidth));
    expect(
      (((topLeft.dx + bottomRight.dx) / 2) - beforeCenterX).abs(),
      lessThan(1),
    );

    await gesture.cancel();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('bottom navigation switches pages when dragged', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MyMediaApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    final nav = find.byKey(const ValueKey('bottom-nav'));
    expect(nav, findsOneWidget);

    await tester.drag(nav, const Offset(240, 0));
    await tester.pump();
    await tester.pump();

    expect(find.text('外观'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
