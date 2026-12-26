import 'dart:typed_data';

/// One ISO-BMFF (MP4 / M4A) box header placed at an absolute file offset.
class Mp4Box {
  const Mp4Box({
    required this.type,
    required this.offset,
    required this.size,
    required this.headerSize,
  });

  /// Four-character box type, e.g. `ftyp`, `mdat`, `moov`.
  final String type;

  /// Absolute file offset of the box header.
  final int offset;

  /// Total box size including its header.
  final int size;

  /// 8 for a normal box, 16 when a 64-bit `largesize` follows the type.
  final int headerSize;

  int get end => offset + size;
}

/// Parses the box headers that start inside [bytes].
///
/// [bytesOffset] is the absolute file offset of `bytes[0]`; [totalSize] is
/// the length of the whole file when known. A box whose declared size runs
/// past the window is still reported (its header is complete), then parsing
/// stops because the next header is not inside the window.
List<Mp4Box> parseMp4Boxes(
  Uint8List bytes, {
  int bytesOffset = 0,
  int? totalSize,
}) {
  final boxes = <Mp4Box>[];
  var cursor = 0;
  while (cursor + 8 <= bytes.length) {
    final type = String.fromCharCodes(bytes, cursor + 4, cursor + 8);
    if (!_plausibleType(type)) break;

    final size32 = _u32(bytes, cursor);
    var headerSize = 8;
    var size = size32;
    if (size32 == 1) {
      if (cursor + 16 > bytes.length) break;
      size = _u64(bytes, cursor + 8);
      headerSize = 16;
    } else if (size32 == 0) {
      if (totalSize == null) break;
      size = totalSize - (bytesOffset + cursor);
    }
    if (size < headerSize) break;

    final box = Mp4Box(
      type: type,
      offset: bytesOffset + cursor,
      size: size,
      headerSize: headerSize,
    );
    boxes.add(box);
    if (cursor + size > bytes.length) {
      break;
    }
    cursor += size;
  }
  return boxes;
}

/// Finds a complete `moov` box inside [tail], a window of a file that starts
/// at absolute offset [tailOffset].
///
/// Returns the raw bytes of that box (its own header included, unchanged) so
/// it can be parsed on its own, or null when no complete `moov` fits in the
/// window. When several candidates look valid, the last one that ends at the
/// end of the file wins, otherwise the last valid one.
Uint8List? findMoovBoxInTail(
  Uint8List tail, {
  required int tailOffset,
  int? totalSize,
}) {
  final candidates = <Mp4Box>[];

  for (var i = 4; i + 4 <= tail.length; i++) {
    if (tail[i] != 0x6D || // m
        tail[i + 1] != 0x6F || // o
        tail[i + 2] != 0x6F || // o
        tail[i + 3] != 0x76) {
      // v
      continue;
    }
    final start = i - 4;
    final size32 = _u32(tail, start);
    var headerSize = 8;
    var size = size32;
    if (size32 == 1) {
      if (start + 16 > tail.length) continue;
      size = _u64(tail, start + 8);
      headerSize = 16;
    } else if (size32 == 0) {
      if (totalSize == null) continue;
      size = totalSize - (tailOffset + start);
    }
    if (size < headerSize + 8) continue;
    if (start + size > tail.length) continue;
    final absStart = tailOffset + start;
    if (absStart < 0) continue;
    if (totalSize != null && absStart + size > totalSize) continue;
    if (!_looksLikeMoov(tail, start + headerSize, size - headerSize)) continue;

    final box = Mp4Box(
      type: 'moov',
      offset: absStart,
      size: size,
      headerSize: headerSize,
    );
    // A candidate that starts inside one that is already accepted is a
    // nested box, not a second top-level `moov`.
    if (candidates.any((c) => box.offset < c.end)) continue;
    candidates.add(box);
  }
  if (candidates.isEmpty) return null;

  var chosen = candidates.last;
  if (totalSize != null) {
    for (final candidate in candidates) {
      if (candidate.end == totalSize) {
        chosen = candidate;
        break;
      }
    }
  }
  return Uint8List.sublistView(
    tail,
    chosen.offset - tailOffset,
    chosen.end - tailOffset,
  );
}

/// Returns the raw bytes of the `moov` box when a complete one is found by
/// walking the top-level boxes of [bytes], which must start on a box
/// boundary (the start of the file, or the start of a fetched prefix).
///
/// Unlike [findMoovBoxInTail] this never scans inside media data: it only
/// looks at positions the box headers point to, so a `moov` header that sits
/// past a truncated `mdat` is not found here (the tail lookup handles it).
Uint8List? findMoovBoxAtBoundary(
  Uint8List bytes, {
  int bytesOffset = 0,
  int? totalSize,
}) {
  for (final box in parseMp4Boxes(
    bytes,
    bytesOffset: bytesOffset,
    totalSize: totalSize,
  )) {
    if (box.type != 'moov') continue;
    final start = box.offset - bytesOffset;
    final end = box.end - bytesOffset;
    if (start < 0 || end > bytes.length) return null;
    return Uint8List.sublistView(bytes, start, end);
  }
  return null;
}

/// Whether [bytes] begins with an MP4 family `ftyp` box.
bool looksLikeMp4(Uint8List bytes) {
  return bytes.length >= 8 &&
      bytes[4] == 0x66 && // f
      bytes[5] == 0x74 && // t
      bytes[6] == 0x79 && // y
      bytes[7] == 0x70; // p
}

/// Extracts the leading `ftyp` box bytes from [prefix], or null when the
/// prefix does not start with a complete `ftyp` box.
Uint8List? ftypBoxBytes(Uint8List prefix) {
  if (!looksLikeMp4(prefix)) return null;
  final size = _u32(prefix, 0);
  if (size < 8 || size > prefix.length) return null;
  return Uint8List.sublistView(prefix, 0, size);
}

/// A minimal `ftyp` box (`isom`) used when the original one is unknown.
final Uint8List minimalFtypBox = Uint8List.fromList([
  0, 0, 0, 16, // size: 16
  0x66, 0x74, 0x79, 0x70, // 'ftyp'
  0x69, 0x73, 0x6F, 0x6D, // major brand 'isom'
  0, 0, 2, 0, // minor version
]);

/// Builds a stand-alone, seekable MP4 that holds only the file type box and
/// the `moov` box. Metadata readers can parse its tags and cover without the
/// media data, wherever `moov` sat in the original file.
Uint8List buildMoovOnlyMp4(Uint8List? ftyp, Uint8List moov) {
  final head = (ftyp != null && ftyp.length >= 8) ? ftyp : minimalFtypBox;
  final out = Uint8List(head.length + moov.length);
  out.setRange(0, head.length, head);
  out.setRange(head.length, out.length, moov);
  return out;
}

bool _looksLikeMoov(Uint8List tail, int payloadStart, int payloadSize) {
  if (payloadSize < 8 || payloadStart + 8 > tail.length) return false;
  final childSize = _u32(tail, payloadStart);
  final childType = String.fromCharCodes(
    tail,
    payloadStart + 4,
    payloadStart + 8,
  );
  if (!_plausibleType(childType)) return false;
  return childSize >= 8 && childSize <= payloadSize;
}

bool _plausibleType(String type) {
  if (type.length != 4) return false;
  for (final unit in type.codeUnits) {
    final printable = unit >= 0x20 && unit <= 0x7E;
    // iTunes tag boxes start with `©` (0xA9 in Latin-1).
    if (!printable && unit != 0xA9) return false;
  }
  return true;
}

int _u32(Uint8List bytes, int offset) {
  return (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];
}

int _u64(Uint8List bytes, int offset) {
  return (_u32(bytes, offset) << 32) | _u32(bytes, offset + 4);
}
