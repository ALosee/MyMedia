import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/text_decoder.dart';
import 'package:mymedia/domain/lyrics.dart';

/// GBK bytes produced independently (Python `str.encode('gbk')`) for:
/// "[00:01.00]夜曲\n[00:05.50]为你弹奏萧邦的夜曲\n[00:09.00]纪念我死去的爱情\n"
const _gbkLyrics = <int>[
  0x5B, 0x30, 0x30, 0x3A, 0x30, 0x31, 0x2E, 0x30, 0x30, 0x5D, 0xD2, 0xB9, 0xC7,
  0xFA, 0x0A, 0x5B, 0x30, 0x30, 0x3A, 0x30, 0x35, 0x2E, 0x35, 0x30, 0x5D, 0xCE,
  0xAA, 0xC4, 0xE3, 0xB5, 0xAF, 0xD7, 0xE0, 0xCF, 0xF4, 0xB0, 0xEE, 0xB5, 0xC4,
  0xD2, 0xB9, 0xC7, 0xFA, 0x0A, 0x5B, 0x30, 0x30, 0x3A, 0x30, 0x39, 0x2E, 0x30,
  0x30, 0x5D, 0xBC, 0xCD, 0xC4, 0xEE, 0xCE, 0xD2, 0xCB, 0xC0, 0xC8, 0xA5, 0xB5,
  0xC4, 0xB0, 0xAE, 0xC7, 0xE9, 0x0A,
];

void main() {
  test('decodes a GBK LRC file into readable Chinese lines', () {
    final text = decodeTextBytes(_gbkLyrics);
    expect(text, contains('[00:01.00]夜曲'));
    expect(text, isNot(contains('\uFFFD')));

    final lyrics = LrcParser.parse(text);
    expect(lyrics.lines.map((line) => line.text).toList(), [
      '夜曲',
      '为你弹奏萧邦的夜曲',
      '纪念我死去的爱情',
    ]);
    expect(lyrics.lines.first.time, const Duration(seconds: 1));
  });

  test('keeps UTF-8 (with and without BOM) intact', () {
    const source = '[00:01.00]晴天\r\n[00:03.00]故事的小黄花\r\n';
    final utf8Bytes = utf8.encode(source);
    expect(decodeTextBytes(utf8Bytes), source);
    expect(
      decodeTextBytes(<int>[0xEF, 0xBB, 0xBF, ...utf8Bytes]),
      source,
    );
  });

  test('decodes UTF-16 files with a BOM', () {
    const source = '[00:02.00]简单爱';
    final le = <int>[
      0xFF, 0xFE,
      for (final unit in source.codeUnits) ...[unit & 0xFF, unit >> 8],
    ];
    final be = <int>[
      0xFE, 0xFF,
      for (final unit in source.codeUnits) ...[unit >> 8, unit & 0xFF],
    ];
    expect(decodeTextBytes(le), source);
    expect(decodeTextBytes(be), source);
  });

  test('never throws on malformed bytes or empty input', () {
    expect(decodeTextBytes(const []), '');
    expect(decodeTextBytes(Uint8List.fromList([0x41, 0xFF, 0xFF])), isNotEmpty);
  });
}
