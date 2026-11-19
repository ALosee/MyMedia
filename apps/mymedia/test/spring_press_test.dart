import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/ui/spring_press.dart';
import 'package:mymedia/ui/theme.dart';

void main() {
  testWidgets('spring press grows by the FlClash amplitude and claims taps', (
    tester,
  ) async {
    final childKey = GlobalKey();
    var taps = 0;
    var parentTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(
            child: GestureDetector(
              onTap: () => parentTaps++,
              child: SpringPress(
                side: 52,
                onTap: () => taps++,
                child: Container(
                  key: childKey,
                  width: 52,
                  height: 52,
                  color: Colors.orange,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final rest = tester.getRect(find.byKey(childKey));
    final gesture = await tester.startGesture(rest.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final scaledWidth =
        tester.getBottomRight(find.byKey(childKey)).dx -
        tester.getTopLeft(find.byKey(childKey)).dx;
    // FlClash grows a 52dp control by min(0.25, 16 / 52) = 0.25.
    expect(scaledWidth, closeTo(52 * 1.25, 1));

    await gesture.up();
    await tester.pumpAndSettle();

    expect(taps, 1);
    expect(parentTaps, 0);

    final settledWidth =
        tester.getBottomRight(find.byKey(childKey)).dx -
        tester.getTopLeft(find.byKey(childKey)).dx;
    expect(settledWidth, closeTo(52, 1));
  });
}
