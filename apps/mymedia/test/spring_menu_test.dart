import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/ui/spring_menu.dart';
import 'package:mymedia/ui/theme.dart';

Widget _fixture({
  Alignment alignment = Alignment.topRight,
  List<SpringMenuItem>? items,
}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(
      body: Align(
        alignment: alignment,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SpringMenuButton(
            items:
                items ??
                [
                  SpringMenuItem(
                    icon: Icons.library_music_rounded,
                    label: '搜索曲库',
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
  );
}

void main() {
  testWidgets('spring menu is anchored to the more button', (tester) async {
    await tester.pumpWidget(_fixture());
    await tester.pump();

    final button = find.byType(SpringMenuButton);
    final buttonRect = tester.getRect(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('搜索曲库'), findsOneWidget);
    final menuRect = tester.getRect(
      find.byKey(const ValueKey('spring-menu-card')),
    );
    expect((menuRect.right - buttonRect.right).abs(), lessThan(1.0));
    expect((menuRect.top - (buttonRect.top - 8)).abs(), lessThan(1.0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('menu opens upward when the anchor is near the bottom', (
    tester,
  ) async {
    await tester.pumpWidget(_fixture(alignment: Alignment.bottomRight));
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
    await tester.pumpWidget(_fixture());
    await tester.pump();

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
  });
}
