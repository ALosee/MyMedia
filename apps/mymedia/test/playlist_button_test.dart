import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/features/home/home_screen.dart';
import 'package:mymedia/features/player/playlist_button.dart';
import 'package:mymedia/ui/theme.dart';

void main() {
  testWidgets('home playlist button opens the queue as a bottom sheet', (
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

    expect(find.byType(PlaylistButton), findsOneWidget);
    await tester.tap(find.byType(PlaylistButton));
    await tester.pumpAndSettle();

    expect(find.text('播放列表 · 0 首'), findsOneWidget);
    expect(find.text('队列是空的'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });

  testWidgets('home playlist button opens a side drawer on desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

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

    await tester.tap(find.byType(PlaylistButton));
    await tester.pumpAndSettle();

    expect(find.text('播放列表 · 0 首'), findsOneWidget);
    expect(find.text('队列是空的'), findsOneWidget);
    // The drawer is aligned to the right edge, not the bottom sheet's full
    // width.
    final title = tester.getRect(find.text('播放列表 · 0 首'));
    expect(title.left, greaterThan(1200 * 0.5));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
