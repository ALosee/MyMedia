import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/widgets.dart';

MouseCursor? _cursorOver(WidgetTester tester, Finder finder) {
  final ancestors = tester.widgetList<MouseRegion>(
    find.ancestor(of: finder, matching: find.byType(MouseRegion)),
  );
  if (ancestors.isNotEmpty) return ancestors.first.cursor;
  final descendants = tester.widgetList<MouseRegion>(
    find.descendant(of: finder, matching: find.byType(MouseRegion)),
  );
  return descendants.isEmpty ? null : descendants.first.cursor;
}

void main() {
  testWidgets('interactive controls resolve the hand pointer cursor', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Column(
            children: [
              FilledButton(onPressed: () {}, child: const Text('filled')),
              TextButton(
                onPressed: () {},
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                child: const Text('text'),
              ),
              IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
              InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: () {},
                child: const SizedBox(width: 40, height: 40),
              ),
              PillTabs<int>(
                tabs: const [
                  PillTab<int>(value: 0, label: 'A'),
                  PillTab<int>(value: 1, label: 'B'),
                ],
                value: 0,
                onChanged: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      _cursorOver(tester, find.text('filled')),
      SystemMouseCursors.click,
    );
    expect(_cursorOver(tester, find.text('text')), SystemMouseCursors.click);
    expect(
      _cursorOver(tester, find.byIcon(Icons.add)),
      SystemMouseCursors.click,
    );
    expect(
      _cursorOver(tester, find.byType(InkWell)),
      SystemMouseCursors.click,
    );
    expect(_cursorOver(tester, find.text('A')), SystemMouseCursors.click);
    expect(_cursorOver(tester, find.text('B')), SystemMouseCursors.click);
  });
}
