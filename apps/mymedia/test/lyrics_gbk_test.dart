import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/data/lyrics_service.dart';
import 'package:mymedia/data/secure_token_store.dart';
import 'package:mymedia/data/source_service.dart';
import 'package:mymedia/domain/track.dart';

class _MemorySecrets extends SecureTokenStore {
  @override
  Future<void> saveSecret(String sourceId, String secret) async {}

  @override
  Future<String?> readSecret(String sourceId) async => null;

  @override
  Future<void> deleteSecret(String sourceId) async {}
}

/// "[00:01.00]夜曲\n[00:05.50]为你弹奏萧邦的夜曲\n" in GBK, produced
/// independently with Python (`str.encode('gbk')`).
const _gbkLrc = <int>[
  0x5B, 0x30, 0x30, 0x3A, 0x30, 0x31, 0x2E, 0x30, 0x30, 0x5D, 0xD2, 0xB9, 0xC7,
  0xFA, 0x0A, 0x5B, 0x30, 0x30, 0x3A, 0x30, 0x35, 0x2E, 0x35, 0x30, 0x5D, 0xCE,
  0xAA, 0xC4, 0xE3, 0xB5, 0xAF, 0xD7, 0xE0, 0xCF, 0xF4, 0xB0, 0xEE, 0xB5, 0xC4,
  0xD2, 0xB9, 0xC7, 0xFA, 0x0A,
];

void main() {
  test('LyricsService loads a GBK-encoded .lrc next to a local track', () async {
    final dir = Directory.systemTemp.createTempSync('mymedia_gbk_lrc_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    File('${dir.path}/夜曲.flac').writeAsBytesSync([0]);
    File('${dir.path}/夜曲.lrc').writeAsBytesSync(_gbkLrc);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertSource(
      SourcesCompanion.insert(
        id: 'local-1',
        kind: 'local',
        label: '本机',
        baseUrl: Value(dir.path),
      ),
    );
    final sources = SourceService(db, _MemorySecrets());
    addTearDown(sources.dispose);

    const track = Track(
      id: 't1',
      accountId: 'local-1',
      path: '/夜曲.flac',
      title: '夜曲',
    );
    final lyrics = await LyricsService(sources).load(track);

    expect(lyrics, isNotNull);
    expect(lyrics!.lines.map((line) => line.text).toList(), [
      '夜曲',
      '为你弹奏萧邦的夜曲',
    ]);
    expect(lyrics.lines.first.time, const Duration(seconds: 1));
  });
}
