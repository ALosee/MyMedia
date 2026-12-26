import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/mp4_boxes.dart';
import 'package:mymedia/data/metadata_service.dart';
import 'package:mymedia/domain/media.dart';

List<int> _u32(int value) => [
  (value >> 24) & 0xFF,
  (value >> 16) & 0xFF,
  (value >> 8) & 0xFF,
  value & 0xFF,
];

List<int> _u64(int value) => [
  ..._u32(value >> 32),
  ..._u32(value & 0xFFFFFFFF),
];

List<int> _box(String type, List<int> payload) => [
  ..._u32(8 + payload.length),
  ...latin1.encode(type),
  ...payload,
];

List<int> _dataBox(String text) {
  final bytes = utf8.encode(text);
  return _box('data', [..._u32(1), ..._u32(0), ...bytes]);
}

List<int> _tagBox(String type, String text) => _box(type, _dataBox(text));

// A 1x1 JPEG header is enough for mime sniffing by magic bytes.
final List<int> _fakeJpeg = [
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
  0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xD9,
];

List<int> _coverBox() => _box('covr', [
  ..._u32(16 + _fakeJpeg.length),
  ...latin1.encode('data'),
  ..._u32(13),
  ..._u32(0),
  ..._fakeJpeg,
]);

List<int> _mvhdBox() {
  final payload = Uint8List(100);
  final view = ByteData.sublistView(payload);
  view.setUint32(12, 1000); // timescale
  view.setUint32(16, 5000); // duration
  return _box('mvhd', payload);
}

List<int> _moovBox() {
  final ilst = _box('ilst', [
    ..._tagBox('©nam', '夜曲'),
    ..._tagBox('©ART', '周杰伦'),
    ..._tagBox('©alb', '十一月的萧邦'),
    ..._tagBox('©day', '2005'),
    ..._coverBox(),
  ]);
  final meta = _box('meta', [
    0, 0, 0, 0, // version + flags
    ..._box('hdlr', List.filled(24, 0)),
    ...ilst,
  ]);
  return _box('moov', [..._mvhdBox(), ..._box('udta', meta)]);
}

List<int> _ftypBox() => _box('ftyp', [
  ...latin1.encode('M4A '),
  ..._u32(0),
  ...latin1.encode('M4A '),
  ...latin1.encode('mp42'),
  ...latin1.encode('isom'),
]);

/// M4A with `moov` (tags + cover) after a large `mdat`: the layout produced
/// by encoders that do not move the index to the front.
Uint8List buildM4aWithTrailingMoov({int mdatPayloadBytes = 700 * 1024}) {
  final mdat = _box('mdat', List.filled(mdatPayloadBytes, 0x5A));
  return Uint8List.fromList([..._ftypBox(), ...mdat, ..._moovBox()]);
}

/// M4A with `moov` at the front followed by a large `mdat`.
Uint8List buildM4aWithLeadingMoov({int mdatPayloadBytes = 700 * 1024}) {
  final mdat = _box('mdat', List.filled(mdatPayloadBytes, 0x5A));
  return Uint8List.fromList([..._ftypBox(), ..._moovBox(), ...mdat]);
}

void main() {
  group('mp4 box helpers', () {
    test('walks boxes including 64-bit sizes', () {
      final bytes = Uint8List.fromList([
        ..._u32(1),
        ...latin1.encode('mdat'),
        ..._u64(16 + 100),
        ...List.filled(100, 0),
        ..._box('free', [1, 2, 3]),
      ]);
      final boxes = parseMp4Boxes(bytes);
      expect(boxes.map((box) => box.type).toList(), ['mdat', 'free']);
      expect(boxes.first.headerSize, 16);
      expect(boxes.first.size, 116);
      expect(boxes.last.end, bytes.length);
    });

    test('finds a trailing moov and ignores moov-like bytes in mdat', () {
      final mdat = _box('mdat', [
        ...List.filled(300 * 1024, 0x11),
        // A fake `moov` header sitting inside media data.
        ..._u32(40),
        ...latin1.encode('moov'),
        ..._u32(24),
        ...latin1.encode('free'),
        ...List.filled(8, 0),
        ...List.filled(200 * 1024, 0x22),
      ]);
      final moov = _moovBox();
      final file = Uint8List.fromList([..._ftypBox(), ...mdat, ...moov]);
      final tailOffset = file.length - 200 * 1024;
      final tail = Uint8List.sublistView(file, tailOffset);
      final found = findMoovBoxInTail(
        tail,
        tailOffset: tailOffset,
        totalSize: file.length,
      );
      expect(found, isNotNull);
      expect(found!.toList(), moov);
    });

    test('returns null when moov starts before the window', () {
      final file = buildM4aWithTrailingMoov();
      final moovSize = _moovBox().length;
      // Window only covers the last part of moov.
      final tailOffset = file.length - moovSize ~/ 2;
      final found = findMoovBoxInTail(
        Uint8List.sublistView(file, tailOffset),
        tailOffset: tailOffset,
        totalSize: file.length,
      );
      expect(found, isNull);
    });
  });

  group('MetadataService reads moov-at-tail files', () {
    late Directory temp;
    late MetadataService service;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('mymedia_m4a_');
      // The service writes the bytes it parses into its temp directory.
      service = MetadataService(tempDirectory: () async => temp);
    });

    tearDown(() async {
      await temp.delete(recursive: true);
    });

    test('reads a local file with the moov box at the end', () async {
      final file = File('${temp.path}/song.m4a');
      await file.writeAsBytes(buildM4aWithTrailingMoov(), flush: true);

      final metadata = await service.read(
        StreamInfo(uri: file.uri),
        pathHint: '/Music/song.m4a',
      );

      expect(metadata, isNotNull);
      expect(metadata!.title, '夜曲');
      expect(metadata.artist, '周杰伦');
      expect(metadata.album, '十一月的萧邦');
      expect(metadata.year, 2005);
      expect(metadata.coverBytes, _fakeJpeg);
      expect(metadata.coverMimeType, 'image/jpeg');
    });

    test(
      'reads tags and cover from a remote file whose moov is at the tail',
      () async {
        final file = buildM4aWithTrailingMoov();
        final server = await _RangeServer.start(file);
        addTearDown(server.close);

        final metadata = await service.read(
          StreamInfo(uri: server.uri),
          pathHint: '/Music/song.m4a',
          // Only a small prefix: the moov box lives in the last few KB.
          maxBytes: 64 * 1024,
        );

        expect(metadata, isNotNull);
        expect(metadata!.title, '夜曲');
        expect(metadata.artist, '周杰伦');
        expect(metadata.album, '十一月的萧邦');
        expect(metadata.year, 2005);
        expect(metadata.coverBytes, _fakeJpeg);
        // The prefix request plus at least one tail request were made.
        expect(server.requests.where((r) => r.contains('bytes=0-')).length, 1);
        expect(server.requests.any((r) => !r.contains('bytes=0-')), isTrue);
      },
    );

    test(
      'still reads a file whose leading moov is cut off by a huge mdat in the prefix',
      () async {
        final file = buildM4aWithLeadingMoov();
        final server = await _RangeServer.start(file);
        addTearDown(server.close);

        final metadata = await service.read(
          StreamInfo(uri: server.uri),
          pathHint: '/Music/song.m4a',
          maxBytes: 32 * 1024,
        );

        expect(metadata, isNotNull);
        expect(metadata!.title, '夜曲');
        expect(metadata.coverBytes, _fakeJpeg);
      },
    );

    test('uses a suffix range when the server hides the file length', () async {
      final file = buildM4aWithTrailingMoov();
      final server = await _RangeServer.start(file, hideTotal: true);
      addTearDown(server.close);

      final metadata = await service.read(
        StreamInfo(uri: server.uri),
        pathHint: '/Music/song.m4a',
        maxBytes: 64 * 1024,
      );

      expect(metadata, isNotNull);
      expect(metadata!.title, '夜曲');
      expect(server.requests.any((r) => r.startsWith('bytes=-')), isTrue);
    });

    test('returns null when the server fails', () async {
      final server = await _RangeServer.start(
        buildM4aWithTrailingMoov(),
        failStatus: 500,
      );
      addTearDown(server.close);

      final metadata = await service.read(
        StreamInfo(uri: server.uri),
        pathHint: '/Music/song.m4a',
      );
      expect(metadata, isNull);
    });
  });
}

/// Serves [bytes] with HTTP Range support (`bytes=a-b` and `bytes=-n`).
class _RangeServer {
  _RangeServer._(this._server, this.hideTotal);

  final HttpServer _server;
  final bool hideTotal;
  final List<String> requests = [];

  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/song.m4a');

  static Future<_RangeServer> start(
    Uint8List bytes, {
    bool hideTotal = false,
    int? failStatus,
  }) async {
    final httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final result = _RangeServer._(httpServer, hideTotal);
    httpServer.listen((request) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      result.requests.add(range ?? 'full');
      final response = request.response;
      if (failStatus != null) {
        response.statusCode = failStatus;
        await response.close();
        return;
      }

      if (range == null || !range.startsWith('bytes=')) {
        response.statusCode = HttpStatus.ok;
        response.headers.contentLength = bytes.length;
        response.add(bytes);
        await response.close();
        return;
      }

      final spec = range.substring('bytes='.length);
      int start;
      int end;
      if (spec.startsWith('-')) {
        final suffix = int.parse(spec.substring(1));
        start = bytes.length > suffix ? bytes.length - suffix : 0;
        end = bytes.length - 1;
      } else {
        final parts = spec.split('-');
        start = int.parse(parts[0]);
        end = parts.length > 1 && parts[1].isNotEmpty
            ? int.parse(parts[1])
            : bytes.length - 1;
        if (end >= bytes.length) end = bytes.length - 1;
      }
      if (start > end || start >= bytes.length) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/${hideTotal ? '*' : bytes.length}',
      );
      response.headers.contentLength = end - start + 1;
      response.add(Uint8List.sublistView(bytes, start, end + 1));
      await response.close();
    });
    return result;
  }

  Future<void> close() => _server.close(force: true);
}
