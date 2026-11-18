import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/features/home/home_screen.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/widgets.dart';

void main() {
  testWidgets('edge scrollbar starts at the top of its track', (tester) async {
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

    final scrollbar = find.byType(EdgeScrollbar);
    final thumb = find.byKey(const ValueKey('edge-scrollbar-thumb'));
    expect(scrollbar, findsOneWidget);
    expect(thumb, findsOneWidget);

    final scrollbarRect = tester.getRect(scrollbar);
    final thumbRect = tester.getRect(thumb);
    expect((thumbRect.top - scrollbarRect.top).abs(), lessThan(1.0));

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pump();

    final scrolledThumbRect = tester.getRect(thumb);
    expect(scrolledThumbRect.top, greaterThan(thumbRect.top));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
