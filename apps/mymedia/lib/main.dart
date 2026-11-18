import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:permission_handler/permission_handler.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'data/demo_seeder.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isWindows || Platform.isLinux) {
    JustAudioMediaKit.ensureInitialized();
  }

  if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.mymedia.audio',
        androidNotificationChannelName: 'MyMedia 播放',
        androidNotificationChannelDescription: '音乐播放控制',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      );
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (error) {
      debugPrint('Background audio setup failed: $error');
    }
  }

  final container = ProviderContainer();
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
