import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/demo_data.dart';
import 'package:mymedia/data/demo_seeder.dart';
import 'package:mymedia/data/demo_source.dart';
import 'package:mymedia/data/demo_video_data.dart';
import 'package:mymedia/domain/media.dart';

void main() {
  test('demo source combines music albums and the video folder', () async {
    final source = DemoSource();
    addTearDown(source.dispose);

    final root = await source.list('/');
    expect(root.any((entry) => entry.path == DemoVideoData.folderPath), isTrue);
    expect(root.where((entry) => entry.isFolder).length, 4);

    final folder = await source.list(DemoVideoData.folderPath);
    expect(folder.single.type, MediaType.video);
    expect(folder.single.name, DemoVideoData.videoFileName);
    expect(folder.single.isVideo, isTrue);
  });

  test('seeder folds an old demo-video source into the demo source', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await db.upsertSource(
      SourcesCompanion.insert(
        id: DemoData.sourceId,
        kind: 'demo',
        label: '演示曲库',
        rootPath: const Value('/'),
      ),
    );
    await db.upsertSource(
      SourcesCompanion.insert(
        id: DemoVideoData.legacySourceId,
        kind: 'demo',
        label: '演示视频',
        rootPath: const Value('/'),
      ),
    );
    await db.upsertVideos([
      VideosCompanion.insert(
        id: 'demo-video:sintel-trailer',
        accountId: DemoVideoData.legacySourceId,
        path: DemoVideoData.video.path,
        title: 'Sintel',
        kind: const Value('movie'),
        metadataState: const Value('local'),
        lastSeenAt: Value(DateTime.now()),
      ),
    ]);

    await DemoSeeder(db).seedIfNeeded();

    final sources = await db.getSources();
    expect(sources.length, 1);
    expect(sources.single.id, DemoData.sourceId);
    expect(sources.single.label, DemoData.source.label);

    final videos = await db.getVideos();
    expect(videos.single.id, DemoVideoData.video.id);
    expect(videos.single.accountId, DemoData.sourceId);
  });

  test('seeder merges demo media into one source', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    await DemoSeeder(db).seedIfNeeded();

    final sources = await db.getSources();
    expect(sources.length, 1);
    expect(sources.single.id, DemoData.sourceId);
    expect(sources.single.label, DemoData.source.label);
    expect((await db.getTracks()).length, DemoData.tracks.length);

    final videos = await db.getVideos();
    expect(videos.single.id, DemoVideoData.video.id);
    expect(videos.single.accountId, DemoData.sourceId);
    expect(await db.getSetting('demo_media_merged'), 'true');

    await db.deleteSource(DemoData.sourceId);
    await DemoSeeder(db).seedIfNeeded();

    expect(await db.getSource(DemoData.sourceId), isNull);
  });
}
