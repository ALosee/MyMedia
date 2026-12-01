import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/data/demo_video_data.dart';
import 'package:mymedia/data/demo_video_source.dart';
import 'package:mymedia/domain/media.dart';

void main() {
  test(
    'demo video source exposes a folder and a playable video item',
    () async {
      final source = DemoVideoSource();
      addTearDown(source.dispose);

      final root = await source.list('/');
      expect(root.single.type, MediaType.folder);
      expect(root.single.path, DemoVideoData.folderPath);

      final folder = await source.list(DemoVideoData.folderPath);
      expect(folder.single.type, MediaType.video);
      expect(folder.single.name, DemoVideoData.videoFileName);
      expect(folder.single.isVideo, isTrue);
    },
  );

  test('seeder adds the video demo once and respects deletion', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await DemoSeeder(db).seedIfNeeded();

    final sources = await db.getSources();
    expect(
      sources.map((source) => source.id),
      containsAll([DemoData.sourceId, DemoVideoData.sourceId]),
    );
    expect((await db.getTracks()).length, DemoData.tracks.length);
    expect(await db.getSetting('demo_video_seeded'), 'true');

    await db.deleteSource(DemoVideoData.sourceId);
    await DemoSeeder(db).seedIfNeeded();

    expect(await db.getSource(DemoVideoData.sourceId), isNull);
  });
}
