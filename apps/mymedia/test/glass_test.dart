import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/features/settings/theme_controller.dart';
import 'package:mymedia/ui/glass.dart';
import 'package:mymedia/ui/theme.dart';

void main() {
  testWidgets('GlassBackground follows the theme-wide mode', (tester) async {
    Future<void> pump(LiquidGlassMode mode) {
      return tester.pumpWidget(
        GlassScope(
          mode: mode,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: SizedBox(
                width: 120,
                height: 120,
                child: GlassBackground(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),
      );
    }

    await pump(LiquidGlassMode.none);
    expect(find.byType(BackdropFilter), findsNothing);

    await pump(LiquidGlassMode.standard);
    expect(find.byType(BackdropFilter), findsOneWidget);

    await pump(LiquidGlassMode.ultra);
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  test('glass mode defaults to standard and persists', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );

    expect(
      await container.read(glassModeControllerProvider.future),
      LiquidGlassMode.standard,
    );
    await container
        .read(glassModeControllerProvider.notifier)
        .setMode(LiquidGlassMode.ultra);
    expect(await db.getSetting('liquidGlass'), 'ultra');

    container.dispose();
    await db.close();
  });
}
