import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/features/home/home_screen.dart';
import 'package:mymedia/ui/spring_menu.dart';
import 'package:mymedia/ui/theme.dart';

void main() {
  testWidgets('spring menu is anchored to the more button', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    final button = find.byType(SpringMenuButton);
    expect(button, findsOneWidget);
    final buttonRect = tester.getRect(button);

    await tester.tap(button);
    await tester.pumpAndSettle();

    final menuItem = find.text('搜索曲库');
    expect(menuItem, findsOneWidget);
    final menu = find.byKey(const ValueKey('spring-menu-card'));
    final menuRect = tester.getRect(menu);

    expect((menuRect.right - buttonRect.right).abs(), lessThan(1.0));
    expect((menuRect.top - (buttonRect.top - 8)).abs(), lessThan(1.0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('menu opens upward when the anchor is near the bottom', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SpringMenuButton(
                items: [
                  SpringMenuItem(
                    icon: Icons.play_arrow_rounded,
                    label: '立即播放',
                    onTap: () {},
                  ),
                  SpringMenuItem(
                    icon: Icons.queue_music_rounded,
                    label: '加入队列',
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final button = find.byType(SpringMenuButton);
    final buttonRect = tester.getRect(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    final menuRect = tester.getRect(
      find.byKey(const ValueKey('spring-menu-card')),
    );
    expect((menuRect.bottom - (buttonRect.bottom + 8)).abs(), lessThan(1));
    expect(menuRect.top, lessThan(buttonRect.top));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('menu swells on press and rubber-bands past its edges', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: HomeScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    await tester.tap(find.byType(SpringMenuButton));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('spring-menu-card'));
    final rest = tester.getRect(card);
    final restTopLeft = tester.getTopLeft(card);

    final gesture = await tester.startGesture(rest.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final pressedTopLeft = tester.getTopLeft(card);
    final pressedWidth = tester.getBottomRight(card).dx - pressedTopLeft.dx;
    expect(pressedWidth, greaterThan(rest.width));

    // A move inside the card does not drag it; FlClash's menus only move once
    // the finger leaves their painted bounds.
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect((tester.getTopLeft(card).dx - pressedTopLeft.dx).abs(), lessThan(2));

    await gesture.moveBy(const Offset(160, 160));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final dragged = tester.getTopLeft(card);
    expect(dragged.dx - pressedTopLeft.dx, greaterThan(8));
    expect(dragged.dy - pressedTopLeft.dy, greaterThan(8));
    expect(dragged.dx - pressedTopLeft.dx, lessThan(160));

    await gesture.up();
    await tester.pumpAndSettle();
    final settled = tester.getTopLeft(card);
    expect((settled.dx - restTopLeft.dx).abs(), lessThan(1));
    expect((settled.dy - restTopLeft.dy).abs(), lessThan(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
