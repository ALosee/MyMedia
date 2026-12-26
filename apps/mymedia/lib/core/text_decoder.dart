import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';

/// Decodes a small text sidecar (`.lrc`, `.srt`, …) whose encoding is not
/// declared anywhere.
///
/// Order of preference:
/// 1. BOM: UTF-8, UTF-16 LE or UTF-16 BE;
/// 2. strict UTF-8 (the common case);
/// 3. GBK / GB2312 / CP936 — where most Chinese desktop lyric tools save
///    `.lrc` files.
///
/// Malformed byte sequences never throw; they are replaced so a partially
/// broken file still shows its readable lines.
String decodeTextBytes(List<int> bytes) {
  if (bytes.isEmpty) return '';
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

  if (data.length >= 3 &&
      data[0] == 0xEF &&
      data[1] == 0xBB &&
      data[2] == 0xBF) {
    return _stripBom(utf8.decode(data.sublist(3), allowMalformed: true));
  }
  if (data.length >= 2 && data[0] == 0xFF && data[1] == 0xFE) {
    return _stripBom(_decodeUtf16(data, 2, littleEndian: true));
  }
  if (data.length >= 2 && data[0] == 0xFE && data[1] == 0xFF) {
    return _stripBom(_decodeUtf16(data, 2, littleEndian: false));
  }

  try {
    return _stripBom(utf8.decode(data));
  } on FormatException {
    // Not valid UTF-8: fall through to GBK.
  }

  return _stripBom(gbk.decode(data, allowMalformed: true));
}

String _decodeUtf16(
  Uint8List data,
  int offset, {
  required bool littleEndian,
}) {
  final units = <int>[];
  for (var i = offset; i + 1 < data.length; i += 2) {
    units.add(
      littleEndian
          ? data[i] | (data[i + 1] << 8)
          : (data[i] << 8) | data[i + 1],
    );
  }
  return String.fromCharCodes(units);
}

String _stripBom(String text) {
  return text.startsWith('\uFEFF') ? text.substring(1) : text;
}
