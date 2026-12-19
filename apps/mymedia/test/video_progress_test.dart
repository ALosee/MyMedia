import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/video_progress_service.dart';
import 'package:mymedia/domain/media.dart';

void main() {
  late AppDatabase db;
  late VideoProgressService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = VideoProgressService(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('stores, resumes and filters completed video progress', () async {
    const item = MediaItem(
      id: 'video-1',
      accountId: 'account-1',
      path: '/Movies/video-1.mp4',
      name: 'video-1.mp4',
      type: MediaType.video,
    );

    await service.save(
      item: item,
      position: const Duration(seconds: 30),
      duration: const Duration(minutes: 10),
    );

    final saved = await service.get('video-1');
    expect(saved?.position, const Duration(seconds: 30));
    expect(saved?.fraction, closeTo(0.05, 0.001));
    expect((await service.watchContinueWatching().first).single.id, 'video-1');

    await service.save(
      item: item,
      position: const Duration(minutes: 9, seconds: 58),
      duration: const Duration(minutes: 10),
    );

    expect((await service.get('video-1'))?.completed, isTrue);
    expect(await service.watchContinueWatching().first, isEmpty);
  });

  test('persists the source video root separately from music', () async {
    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'source-1',
        kind: 'webdav',
        label: 'Test',
        baseUrl: const Value('http://192.168.1.10:5244/dav'),
        rootPath: const Value('/Music'),
        videoRootPath: const Value('/Movies'),
      ),
    );

    final source = await db.getSource('source-1');
    expect(source?.toDomain().rootPath, '/Music');
    expect(source?.toDomain().videoRootPath, '/Movies');
  });
}
