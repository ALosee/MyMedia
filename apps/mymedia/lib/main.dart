import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:media_kit/media_kit.dart';
import 'package:permission_handler/permission_handler.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'data/demo_seeder.dart';
import 'playback/media_session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // libmpv is shared by the music engine on desktop and the video engine on
  // every platform. `MediaKit.ensureInitialized` is idempotent, so the
  // platform-specific just_audio setup below can run afterwards.
  MediaKit.ensureInitialized();

  if (Platform.isWindows || Platform.isLinux) {
    JustAudioMediaKit.ensureInitialized();
  }

  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (error) {
      debugPrint('AudioSession configure failed: $error');
    }
  }

  final mediaSession = await createMediaSession();

  final container = ProviderContainer(
    overrides: [mediaSessionProvider.overrideWithValue(mediaSession)],
  );
  try {
    await DemoSeeder(container.read(databaseProvider)).seedIfNeeded();
  } catch (error) {
    debugPrint('Demo seeding failed: $error');
  }

  runApp(
    UncontrolledProviderScope(container: container, child: const MyMediaApp()),
  );

  if (Platform.isAndroid) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final status = await Permission.notification.status;
      if (status.isDenied) {
        await Permission.notification.request();
      }
    });
  }
}
