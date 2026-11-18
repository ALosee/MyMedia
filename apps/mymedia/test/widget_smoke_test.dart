import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/ui/theme.dart';
import 'package:mymedia/ui/widgets.dart';

void main() {
  testWidgets('renders a track tile with demo data', (tester) async {
    final track = DemoData.tracks.first;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: TrackTile(track: track, isFavorite: true, onFavorite: () {}),
        ),
      ),
    );

    expect(find.text('夜航'), findsOneWidget);
    expect(find.text('MyMedia Ensemble · Midnight Cinema'), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
  });

  testWidgets('renders cover fallback without a file', (tester) async {
    final track = DemoData.tracks.first;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(child: CoverArt(track: track, size: 120)),
        ),
      ),
    );

    expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
  });
}
