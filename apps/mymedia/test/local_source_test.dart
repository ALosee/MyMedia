import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/sources/local_source.dart';
import 'package:mymedia/domain/media.dart';
import 'package:mymedia/domain/source_config.dart';

void main() {
  late Directory temp;
  late LocalSource source;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('mymedia_local_test_');
    await Directory('${temp.path}/Album').create();
    await File(
      '${temp.path}/Album/01 - Intro.flac',
    ).writeAsBytes(List.filled(10, 1));
    await File(
      '${temp.path}/Album/01 - Intro.lrc',
    ).writeAsString('[00:00.00]Hi');
    await File('${temp.path}/movie.mp4').writeAsBytes(List.filled(20, 2));
    await File('${temp.path}/notes.txt').writeAsString('notes');
    await Directory('${temp.path}/.hidden').create();
    source = LocalSource(accountId: 'local-1', rootDirectory: temp.path);
  });

  tearDown(() async {
    await source.dispose();
    await temp.delete(recursive: true);
  });

  test('lists directories first with virtual paths and media types', () async {
    final entries = await source.list('/');
    final album = entries.firstWhere((entry) => entry.name == 'Album');
    expect(album.type, MediaType.folder);
    expect(album.path, '/Album');
    expect(album.size, isNull);
    expect(entries.first.type, MediaType.folder);

    final movie = entries.firstWhere((entry) => entry.name == 'movie.mp4');
    expect(movie.type, MediaType.video);
    expect(movie.path, '/movie.mp4');
    expect(movie.size, 20);
    expect(movie.id, isNotEmpty);
    expect(movie.mtime, isNotNull);

    final notes = entries.firstWhere((entry) => entry.name == 'notes.txt');
    expect(notes.type, MediaType.unknown);
    expect(
      entries.where((entry) => entry.name == '.hidden').single.isFolder,
      isTrue,
    );
  });

  test('lists nested directories', () async {
    final entries = await source.list('/Album');
    final track = entries.firstWhere((entry) => entry.name.endsWith('.flac'));
    expect(track.type, MediaType.audio);
    expect(track.path, '/Album/01 - Intro.flac');
    expect(track.size, 10);
  });

  test('resolves files as local file uris', () async {
    final entries = await source.list('/Album');
    final track = entries.firstWhere((entry) => entry.type == MediaType.audio);
    final stream = await source.resolve(track);
    expect(stream.isLocalFile, isTrue);
    expect(stream.headers, isEmpty);
    final file = File.fromUri(stream.uri);
    expect(file.existsSync(), isTrue);
    expect(file.readAsBytesSync().length, 10);
  });

  test('reads lyric sidecars and strips a UTF-8 BOM', () async {
    final entries = await source.list('/Album');
    final lrc = entries.firstWhere((entry) => entry.name.endsWith('.lrc'));
    expect(await source.readText(lrc), '[00:00.00]Hi');

    await File('${temp.path}/Album/01 - Intro.lrc').writeAsString(
      '\uFEFF[00:01.00]Bom',
    );
    expect(await source.readText(lrc), '[00:01.00]Bom');
  });

  test('search walks subdirectories and skips hidden folders', () async {
    final results = await source.search('intro');
    expect(results.map((item) => item.path), ['/Album/01 - Intro.flac']);

    await File('${temp.path}/.hidden/secret.mp3').writeAsBytes([1, 2, 3]);
    final hidden = await source.search('secret');
    expect(hidden, isEmpty);
  });

  test('rejects traversal, missing folders and missing files', () async {
    await expectLater(source.list('/../etc'), throwsA(isA<SourceException>()));
    await expectLater(
      source.list('/Missing'),
      throwsA(isA<SourceException>()),
    );
    final missing = MediaItem(
      id: 'x',
      accountId: 'local-1',
      path: '/Music/missing.mp3',
      name: 'missing.mp3',
      type: MediaType.audio,
    );
    await expectLater(source.resolve(missing), throwsA(isA<SourceException>()));
  });

  test('adapter verifies a real directory before saving', () async {
    const adapter = LocalAdapter();
    final config = SourceConfig(
      id: 'local-2',
      kind: SourceKind.local,
      label: '测试目录',
      baseUrl: null,
    );
    await expectLater(
      adapter.verify(config),
      throwsA(isA<SourceException>()),
    );

    final valid = SourceConfig(
      id: 'local-2',
      kind: SourceKind.local,
      label: '测试目录',
      baseUrl: temp.path,
      rootPath: '/Album',
      videoRootPath: '/',
    );
    await adapter.verify(valid);
  });
}
