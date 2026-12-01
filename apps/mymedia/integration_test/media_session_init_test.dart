import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mymedia/domain/playback.dart';
import 'package:mymedia/playback/media_session.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('platform media session attaches to audio_service', (
    tester,
  ) async {
    if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) {
      return;
    }
    final session = await createMediaSession();
    expect(session, isA<AudioServiceMediaSession>());

    session.startTrack(
      const PlaybackMetadata(id: 'probe', title: 'Probe', artist: 'MyMedia'),
    );
    session.updateDuration(const Duration(seconds: 10));
    session.updatePlayback(
      const AudioEngineState(
        processingState: AudioProcessingState.ready,
        playing: true,
        position: Duration(seconds: 1),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    await session.stop();
    await session.dispose();
  });
}
