import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/features/home/home_screen.dart';
import 'package:mymedia/features/library/library_screen.dart';
import 'package:mymedia/features/player/now_playing_screen.dart';
import 'package:mymedia/features/settings/settings_screen.dart';
import 'package:mymedia/features/sources/sources_screen.dart';
import 'package:mymedia/ui/theme.dart';

Future<void> pumpScreen(
  WidgetTester tester,
  AppDatabase db,
  Widget screen,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await DemoSeeder(db).seedIfNeeded();
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('renders the main screens with seeded data', (tester) async {
    await pumpScreen(tester, db, const HomeScreen());
    expect(find.text('从这里开始'), findsOneWidget);

    await pumpScreen(tester, db, const LibraryScreen());
    expect(find.text('搜索歌曲、专辑、艺术家'), findsOneWidget);
    expect(find.text('艺术家'), findsOneWidget);

    await pumpScreen(tester, db, const SourcesScreen());
    expect(find.text('添加媒体源'), findsOneWidget);
    expect(find.text('演示媒体'), findsOneWidget);
    expect(find.text('内置'), findsWidgets);

    await pumpScreen(tester, db, const SettingsScreen());
    expect(find.text('外观'), findsOneWidget);
    expect(find.text('主题'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('now playing shows an empty state without a current track', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('还没有正在播放的歌曲'), findsOneWidget);
  });
}
