import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/app/providers.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/domain/video.dart';
import 'package:mymedia/features/video/video_show_screen.dart';
import 'package:mymedia/ui/theme.dart';

VideoItem _episode(int season, int episode) {
  return VideoItem(
    id: 's${season}e$episode',
    accountId: 'src',
    path:
        '/shows/demo/S${season.toString().padLeft(2, '0')}E'
        '${episode.toString().padLeft(2, '0')}.mp4',
    title: 'Episode ${season}x$episode',
    kind: VideoKind.episode,
    showTitle: 'Demo Show',
    season: season,
    episode: episode,
    format: 'MP4',
  );
}

void main() {
  testWidgets('show detail switches seasons with the segment control', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final show = VideoShow(
      id: 'demo',
      title: 'Demo Show',
      episodes: [_episode(1, 1), _episode(1, 2), _episode(2, 1)],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: VideoShowScreen(show: show),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('第 1 季'), findsOneWidget);
    expect(find.text('第 2 季'), findsOneWidget);
    expect(find.text('S01E01'), findsOneWidget);
    expect(find.text('S01E02'), findsOneWidget);
    expect(find.text('S02E01'), findsNothing);

    await tester.tap(find.text('第 2 季'));
    await tester.pumpAndSettle();

    expect(find.text('S01E01'), findsNothing);
    expect(find.text('S02E01'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
