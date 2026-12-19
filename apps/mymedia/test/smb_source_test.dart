import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/source_exception.dart';
import 'package:mymedia/data/sources/smb_source.dart';
import 'package:mymedia/domain/media.dart';

class _FakeReader implements SmbFileReader {
  _FakeReader(this._bytes);

  final Uint8List _bytes;
  bool closed = false;

  @override
  int get size => _bytes.length;

  @override
  Future<Uint8List> read({required int offset, required int length}) async {
    if (offset >= _bytes.length || length <= 0) return Uint8List(0);
    final end = math.min(_bytes.length, offset + length);
    return Uint8List.fromList(_bytes.sublist(offset, end));
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _FakeSession implements SmbSession {
  final Map<String, List<SmbEntry>> directories = {};
  final Map<String, Uint8List> files = {};
  bool disconnected = false;
  final List<String> listed = [];

  @override
  Future<List<SmbEntry>> listDirectory(String path) async {
    listed.add(path);
    final entries = directories[path];
    if (entries == null) {
      throw SourceException('找不到 SMB 共享或路径：$path');
    }
    return entries;
  }

  @override
  Future<SmbFileReader> openRead(String path) async {
    final data = files[path];
    if (data == null) {
      throw SourceException('file not found: $path');
    }
    return _FakeReader(data);
  }

  @override
  Future<void> disconnect() async {
    disconnected = true;
  }
}

void main() {
  late _FakeSession session;
  late SmbSource source;
  late Uint8List audioBytes;

  setUp(() {
    session = _FakeSession();
    audioBytes = Uint8List.fromList(
      List.generate(1000, (index) => index % 256),
    );
    session.directories[''] = const [
      SmbEntry(name: 'Music', isDirectory: true),
      SmbEntry(name: 'movie.mkv', isDirectory: false, size: 2048),
      SmbEntry(name: 'readme.txt', isDirectory: false, size: 12),
    ];
    session.directories['Music'] = const [
      SmbEntry(name: 'song.flac', isDirectory: false, size: 1000),
      SmbEntry(name: 'song.lrc', isDirectory: false, size: 12),
    ];
    session.files['Music/song.flac'] = audioBytes;
    session.files['Music/song.lrc'] = Uint8List.fromList(
      utf8.encode('[00:00.00]Hi'),
    );
    source = SmbSource(accountId: 'smb-1', session: session);
  });

  tearDown(() async {
    await source.dispose();
  });

  test('lists the share root as virtual paths with media types', () async {
    final items = await source.list('/');
    expect(session.listed.last, '');
    expect(items.first.type, MediaType.folder);
    expect(items.first.path, '/Music');
    expect(items.first.name, 'Music');
    expect(items.first.size, isNull);

    final movie = items.firstWhere((item) => item.name == 'movie.mkv');
    expect(movie.type, MediaType.video);
    expect(movie.path, '/movie.mkv');
    expect(movie.size, 2048);

    final readme = items.firstWhere((item) => item.name == 'readme.txt');
    expect(readme.type, MediaType.unknown);
  });

  test('lists nested folders with share-relative paths', () async {
    final items = await source.list('/Music');
    expect(session.listed.last, 'Music');
    final song = items.firstWhere((item) => item.name == 'song.flac');
    expect(song.type, MediaType.audio);
    expect(song.path, '/Music/song.flac');
    expect(song.size, 1000);
  });

  test('serves files through a loopback HTTP bridge with ranges', () async {
    final items = await source.list('/Music');
    final song = items.firstWhere((item) => item.name == 'song.flac');
    final stream = await source.resolve(song);
    expect(stream.uri.host, '127.0.0.1');
    expect(stream.uri.pathSegments.first, 'stream');
    expect(stream.supportsRange, isTrue);
    expect(stream.headers, isEmpty);

    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    // Full GET.
    final fullRequest = await client.getUrl(stream.uri);
    final fullResponse = await fullRequest.close();
    expect(fullResponse.statusCode, HttpStatus.ok);
    expect(fullResponse.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
    expect(fullResponse.headers.contentType?.mimeType, 'audio/flac');
    final fullBody = await _readAll(fullResponse);
    expect(fullBody, audioBytes);

    // Byte range.
    final rangeRequest = await client.getUrl(stream.uri);
    rangeRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=10-19');
    final rangeResponse = await rangeRequest.close();
    expect(rangeResponse.statusCode, HttpStatus.partialContent);
    expect(
      rangeResponse.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 10-19/1000',
    );
    expect(rangeResponse.contentLength, 10);
    final rangeBody = await _readAll(rangeResponse);
    expect(rangeBody, audioBytes.sublist(10, 20));

    // Open-ended range.
    final openRequest = await client.getUrl(stream.uri);
    openRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=995-');
    final openResponse = await openRequest.close();
    expect(openResponse.statusCode, HttpStatus.partialContent);
    expect(await _readAll(openResponse), audioBytes.sublist(995));

    // Suffix range.
    final suffixRequest = await client.getUrl(stream.uri);
    suffixRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=-4');
    final suffixResponse = await suffixRequest.close();
    expect(suffixResponse.statusCode, HttpStatus.partialContent);
    expect(
      suffixResponse.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 996-999/1000',
    );
    expect(await _readAll(suffixResponse), audioBytes.sublist(996));

    // Unsatisfiable range.
    final badRequest = await client.getUrl(stream.uri);
    badRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=2000-');
    final badResponse = await badRequest.close();
    expect(
      badResponse.statusCode,
      HttpStatus.requestedRangeNotSatisfiable,
    );
    expect(
      badResponse.headers.value(HttpHeaders.contentRangeHeader),
      'bytes */1000',
    );
    await badResponse.drain<void>();

    // HEAD.
    final headRequest = await client.openUrl('HEAD', stream.uri);
    final headResponse = await headRequest.close();
    expect(headResponse.statusCode, HttpStatus.ok);
    expect(headResponse.contentLength, 1000);
    expect(await _readAll(headResponse), isEmpty);

    // Unknown file token.
    final missing = await client.getUrl(
      stream.uri.replace(pathSegments: ['stream', 'missing', 'song.flac']),
    );
    final missingResponse = await missing.close();
    expect(missingResponse.statusCode, HttpStatus.notFound);
    await missingResponse.drain<void>();
  });

  test('reads text sidecars and searches directories', () async {
    final items = await source.list('/Music');
    final lrc = items.firstWhere((item) => item.name == 'song.lrc');
    expect(await source.readText(lrc), '[00:00.00]Hi');

    final results = await source.search('song');
    expect(results.map((item) => item.path), ['/Music/song.flac']);
  });

  test('dispose closes the bridge and disconnects the session', () async {
    final items = await source.list('/Music');
    final stream = await source.resolve(items.first);
    final port = stream.uri.port;
    await source.dispose();

    expect(session.disconnected, isTrue);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 1);
    addTearDown(() => client.close(force: true));
    await expectLater(
      () async {
        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:$port/stream/x/a.flac'),
        );
        await request.close();
      }(),
      throwsA(isA<Exception>()),
    );
  });

  test('discoverSmbShares validates the host before connecting', () async {
    await expectLater(
      discoverSmbShares(host: '  '),
      throwsA(isA<SourceException>()),
    );
  });
}

Future<Uint8List> _readAll(HttpClientResponse response) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}
