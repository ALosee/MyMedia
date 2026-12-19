import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/domain/lyrics.dart';
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/features/player/lyrics_sheet.dart';
import 'package:mymedia/features/player/lyrics_view.dart';
import 'package:mymedia/features/player/now_playing_screen.dart';
import 'package:mymedia/features/player/player_controller.dart';
import 'package:mymedia/ui/spring_menu.dart';
import 'package:mymedia/ui/spring_press.dart';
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

Future<void> pumpNowPlaying(
  WidgetTester tester, {
  Size? size,
  Lyrics? lyrics,
}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  if (size != null) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        playerControllerProvider.overrideWith(FakePlayerController.new),
        if (lyrics != null)
          lyricsProvider.overrideWith((ref, track) async => lyrics),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const NowPlayingScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}

void main() {
  testWidgets('renders the immersive phone player', (tester) async {
    await pumpNowPlaying(tester, size: const Size(412, 915));

    expect(find.text('夜航'), findsOneWidget);
    // The artist is in the top context line and under the title.
    expect(find.text('MyMedia Ensemble'), findsNWidgets(2));
    expect(find.text('播放自「Midnight Cinema」'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    expect(find.byType(SpringMenuButton), findsOneWidget);
    // Play plus the transport controls all use the spring press.
    expect(find.byType(SpringPress), findsWidgets);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.text('0:02'), findsOneWidget);
    expect(find.text('0:10'), findsOneWidget);
  });

  testWidgets('phone more menu holds queue, lyrics and info', (tester) async {
    await pumpNowPlaying(tester);

    await tester.tap(find.byType(SpringMenuButton));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('播放列表'), findsOneWidget);
    expect(find.text('歌词'), findsOneWidget);
    expect(find.text('歌曲信息'), findsOneWidget);

    await tester.tap(find.text('歌词'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(LyricsSheet), findsOneWidget);
  });

  testWidgets('desktop shows inline lyrics and direct queue and info actions', (
    tester,
  ) async {
    await pumpNowPlaying(
      tester,
      size: const Size(1280, 820),
      lyrics: const Lyrics([
        LyricLine(time: Duration.zero, text: '夜色落在这座城市'),
        LyricLine(time: Duration(seconds: 4), text: '灯光沿着街道慢慢延伸'),
      ]),
    );
    await tester.pump();

    expect(find.byType(LyricsView), findsOneWidget);
    expect(find.text('歌词'), findsOneWidget);
    expect(find.text('夜色落在这座城市'), findsOneWidget);
    // The lyric column sits to the right of the artwork.
    expect(tester.getRect(find.text('歌词')).left, greaterThan(500));
    // Desktop puts queue and info on the top bar instead of an overflow menu.
    expect(find.byType(SpringMenuButton), findsNothing);
    expect(find.byIcon(Icons.queue_music_rounded), findsOneWidget);
    expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.queue_music_rounded));
    await tester.pumpAndSettle();
    expect(find.text('播放列表 · 1 首'), findsOneWidget);
  });
}
