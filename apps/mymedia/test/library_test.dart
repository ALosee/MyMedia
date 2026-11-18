import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/features/library/library_screen.dart';
import 'package:mymedia/ui/spring_menu.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/widgets.dart';

void main() {
  testWidgets('library opens on tracks and uses the glass track menu', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: LibraryScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('夜航'), findsWidgets);
    expect(find.text('曲目'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);

    await tester.tap(find.byType(SpringMenuButton).first);
    await tester.pumpAndSettle();

    expect(find.text('立即播放'), findsOneWidget);
    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('加入队列'), findsOneWidget);
    expect(find.text('解析元数据'), findsNothing);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);

    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    // The close animation starts on pointer down and is allowed to play.
    expect(find.text('立即播放'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('立即播放'), findsNothing);

    final tabs = find.byType(PillTabs<int>);
    final beforeTabSwitch = tester.getRect(tabs);
    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    final afterTabSwitch = tester.getRect(tabs);
    expect(afterTabSwitch.top, closeTo(beforeTabSwitch.top, 0.1));
    expect(afterTabSwitch.height, closeTo(beforeTabSwitch.height, 0.1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
