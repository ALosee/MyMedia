import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/data/sources/local_source.dart';
import 'package:mymedia/data/sources/webdav_source.dart';
import 'package:mymedia/domain/media.dart';

class _MemorySecrets extends SecureTokenStore {
  final Map<String, String> secrets = {};

  @override
  Future<void> saveSecret(String sourceId, String secret) async {
    secrets[sourceId] = secret;
  }

  @override
  Future<String?> readSecret(String sourceId) async => secrets[sourceId];

  @override
  Future<void> deleteSecret(String sourceId) async {
    secrets.remove(sourceId);
  }
}

void main() {
  late AppDatabase db;
  late _MemorySecrets secrets;
  late SourceService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    secrets = _MemorySecrets();
    service = SourceService(db, secrets);
  });

  tearDown(() async {
    await service.dispose();
    await db.close();
  });

  test('opens a local source and lists its directory', () async {
    final dir = Directory.systemTemp.createTempSync('mymedia_service_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    File('${dir.path}/track.mp3').writeAsBytesSync([1, 2, 3]);

    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'local-1',
        kind: 'local',
        label: '本机',
        baseUrl: Value(dir.path),
      ),
    );

    final source = await service.sourceFor('local-1');
    expect(source, isA<LocalSource>());
    expect(source.kind, SourceKind.local);
    final items = await source.list('/');
    expect(items.single.name, 'track.mp3');
    expect(items.single.type, MediaType.audio);

    await service.evict('local-1');
    expect(await service.sourceFor('local-1'), isNot(same(source)));
  });

  test('opens a WebDAV source with the stored secret', () async {
    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'dav-1',
        kind: 'webdav',
        label: 'NAS',
        baseUrl: const Value('https://nas.local:5006/dav'),
        username: const Value('alice'),
      ),
    );
    await secrets.saveSecret('dav-1', 'secret');

    final source = await service.sourceFor('dav-1');
    expect(source, isA<WebDavSource>());
    expect(source.kind, SourceKind.webdav);
    final stream = await source.resolve(
      const MediaItem(
        id: 'song',
        accountId: 'dav-1',
        path: '/Music/song.flac',
        name: 'song.flac',
        type: MediaType.audio,
      ),
    );
    expect(stream.uri.toString(), 'https://nas.local:5006/dav/Music/song.flac');
    expect(
      stream.headers['Authorization'],
      'Basic ${base64Encode(utf8.encode('alice:secret'))}',
    );
  });

  test('reports a missing WebDAV secret instead of opening anonymously', () async {
    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'dav-2',
        kind: 'webdav',
        label: 'NAS',
        baseUrl: const Value('https://nas.local/dav'),
        username: const Value('alice'),
      ),
    );
    await expectLater(
      service.sourceFor('dav-2'),
      throwsA(
        isA<SourceAuthException>().having(
          (error) => error.message,
          'message',
          contains('密码'),
        ),
      ),
    );
  });

  test('rejects unknown source kinds and missing sources', () async {
    await db.upsertSource(
      SourcesCompanion.insert(id: 'ftp-1', kind: 'ftp', label: 'FTP'),
    );
    await expectLater(
      service.sourceFor('ftp-1'),
      throwsA(isA<SourceException>()),
    );
    await expectLater(
      service.sourceFor('missing'),
      throwsA(
        isA<SourceException>().having(
          (error) => error.message,
          'message',
          contains('不存在'),
        ),
      ),
    );
  });
}
