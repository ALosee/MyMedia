import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/features/player/now_playing_screen.dart';
import 'package:mymedia/features/player/player_controller.dart';
import 'package:mymedia/ui/theme.dart';

class FakePlayerController extends PlayerController {
  @override
  PlayerViewState build() {
    return PlayerViewState(
      queue: [DemoData.tracks.first],
      index: 0,
      isPlaying: true,
      position: const Duration(seconds: 2),
      duration: const Duration(seconds: 10),
      bufferedPosition: const Duration(seconds: 8),
    );
  }
}

void main() {
  testWidgets('renders now playing with a current track', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          playerControllerProvider.overrideWith(FakePlayerController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const NowPlayingScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('夜航'), findsOneWidget);
    expect(find.text('MyMedia Ensemble · Midnight Cinema'), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.text('0:02'), findsOneWidget);
    expect(find.text('0:10'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}
