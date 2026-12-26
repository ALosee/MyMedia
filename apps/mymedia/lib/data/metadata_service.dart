import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/filename_parser.dart';
import '../core/mp4_boxes.dart';
import '../domain/media.dart';
import '../domain/metadata.dart';

/// ISO-BMFF containers: their tags live in the `moov` box, which many
/// encoders write *after* `mdat` (at the end of the file) instead of at the
/// front.
const _mp4Extensions = {'m4a', 'm4b', 'm4p', 'mp4', 'aac', 'mov', 'm4v', '3gp'};

class MetadataService {
  MetadataService({Future<Directory> Function()? tempDirectory})
    : _tempDirectory = tempDirectory ?? getTemporaryDirectory;

  final Future<Directory> Function() _tempDirectory;
  int _tempCounter = 0;

  /// Reads embedded tags and cover art from [stream].
  ///
  /// Remote sources only give us byte ranges. A prefix is fetched first; for
  /// MP4-family files whose `moov` box is not in that prefix (or is cut off
  /// by it), the box is located in the tail of the file and turned into a
  /// tiny stand-alone file that the metadata reader can parse.
  Future<TrackMetadata?> read(
    StreamInfo stream, {
    String? pathHint,
    int maxBytes = 8 * 1024 * 1024,
    int maxTailBytes = 8 * 1024 * 1024,
  }) async {
    if (stream.isLocalFile) {
      final file = File.fromUri(stream.uri);
      if (!await file.exists()) return null;
      return _readFile(file);
    }

    final extension = extensionOf(pathHint ?? stream.uri.path);
    final prefix = await _fetchPrefix(stream, maxBytes);
    if (prefix == null || prefix.bytes.isEmpty) return null;

    final fromPrefix = await _readBytes(prefix.bytes, extension);
    if (fromPrefix != null && fromPrefix.hasDisplayData) return fromPrefix;

    if (looksLikeMp4(prefix.bytes) || _mp4Extensions.contains(extension)) {
      final fromMoov = await _readMp4FromMoov(
        stream,
        prefix,
        maxTailBytes: maxTailBytes,
      );
      if (fromMoov != null && fromMoov.hasDisplayData) return fromMoov;
      if (fromPrefix == null) return fromMoov;
    }

    return fromPrefix;
  }

  Future<String?> saveCover(String trackId, TrackMetadata metadata) async {
    final bytes = metadata.coverBytes;
    if (bytes == null || bytes.isEmpty) return null;

    final directory = await getApplicationSupportDirectory();
    final covers = Directory(p.join(directory.path, 'covers'));
    if (!await covers.exists()) {
      await covers.create(recursive: true);
    }

    final extension = _coverExtension(metadata.coverMimeType);
    final file = File(p.join(covers.path, '$trackId.$extension'));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// Parses `moov` from the prefix when it is fully there, otherwise fetches
  /// progressively larger tail windows until the `moov` box fits.
  Future<TrackMetadata?> _readMp4FromMoov(
    StreamInfo stream,
    _FetchedBytes prefix, {
    required int maxTailBytes,
  }) async {
    final ftyp = ftypBoxBytes(prefix.bytes);

    final localMoov = findMoovBoxAtBoundary(
      prefix.bytes,
      totalSize: prefix.totalSize,
    );
    if (localMoov != null) {
      final synthetic = buildMoovOnlyMp4(ftyp, localMoov);
      final metadata = await _readBytes(synthetic, 'm4a');
      if (metadata != null) return metadata;
    }

    // The whole file was already in the prefix; there is no tail to read.
    final total = prefix.totalSize;
    if (total != null && prefix.rangeStart == 0 && prefix.rangeEnd >= total) {
      return null;
    }

    for (final window in _tailWindows(total, maxTailBytes)) {
      final tail = await _fetchTail(stream, window, totalSize: total);
      if (tail == null || tail.bytes.isEmpty) continue;
      final moov = findMoovBoxInTail(
        tail.bytes,
        tailOffset: tail.rangeStart,
        totalSize: tail.totalSize ?? total,
      );
      if (moov == null) continue;
      final synthetic = buildMoovOnlyMp4(ftyp, moov);
      final metadata = await _readBytes(synthetic, 'm4a');
      if (metadata != null) return metadata;
    }
    return null;
  }

  Iterable<int> _tailWindows(int? totalSize, int maxTailBytes) sync* {
    var window = 512 * 1024;
    while (true) {
      final clamped = totalSize != null && totalSize < window
          ? totalSize
          : window;
      if (clamped > 0) yield clamped;
      if (window >= maxTailBytes ||
          (totalSize != null && clamped >= totalSize)) {
        break;
      }
      window = window * 4;
    }
  }

  TrackMetadata? _readFile(File file) {
    try {
      final metadata = readMetadata(file, getImage: true);
      final pictures = metadata.pictures;
      return TrackMetadata(
        title: metadata.title,
        artist: metadata.artist,
        album: metadata.album,
        trackNo: metadata.trackNumber,
        discNo: metadata.discNumber,
        year: metadata.year?.year,
        duration: metadata.duration,
        coverBytes: pictures.isEmpty ? null : pictures.first.bytes,
        coverMimeType: pictures.isEmpty ? null : pictures.first.mimetype,
      );
    } catch (_) {
      return null;
    }
  }

  Future<TrackMetadata?> _readBytes(Uint8List bytes, String extension) async {
    final directory = await _tempDirectory();
    final file = File(
      p.join(
        directory.path,
        'mymedia_meta_${DateTime.now().microsecondsSinceEpoch}_${_tempCounter++}.${extension.isEmpty ? 'bin' : extension}',
      ),
    );

    try {
      await file.writeAsBytes(bytes, flush: true);
      return _readFile(file);
    } catch (_) {
      return null;
    } finally {
      try {
        await file.delete();
      } catch (_) {
        // Best effort cleanup.
      }
    }
  }

  Future<_FetchedBytes?> _fetchPrefix(StreamInfo stream, int maxBytes) {
    return _fetchRange(stream, start: 0, end: maxBytes - 1, maxBytes: maxBytes);
  }

  /// Fetches the last [window] bytes of the file, using a suffix range when
  /// the file length is unknown (the server reports the real offsets in
  /// `Content-Range`).
  Future<_FetchedBytes?> _fetchTail(
    StreamInfo stream,
    int window, {
    int? totalSize,
  }) {
    if (totalSize != null && totalSize > 0) {
      final start = totalSize > window ? totalSize - window : 0;
      return _fetchRange(stream, start: start, end: totalSize - 1);
    }
    return _fetchRange(stream, suffixLength: window);
  }

  Future<_FetchedBytes?> _fetchRange(
    StreamInfo stream, {
    int? start,
    int? end,
    int? suffixLength,
    int? maxBytes,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(stream.uri);
      for (final header in stream.headers.entries) {
        request.headers.set(header.key, header.value);
      }
      final rangeHeader = suffixLength != null
          ? 'bytes=-$suffixLength'
          : 'bytes=$start-$end';
      request.headers.set(HttpHeaders.rangeHeader, rangeHeader);

      final response = await request.close();
      if (response.statusCode >= 400) {
        await response.drain<void>();
        return null;
      }

      final partial = response.statusCode == HttpStatus.partialContent;
      final range = _parseContentRange(
        response.headers.value(HttpHeaders.contentRangeHeader),
      );
      // A server that ignores `Range` answers 200 with the whole body from
      // byte 0. That is only usable for a prefix request, and even then only
      // if the body is small enough.
      if (!partial && (start ?? 0) > 0) {
        await response.drain<void>();
        return null;
      }

      final int rangeStart;
      final int? totalSize;
      final int limit;
      if (partial) {
        rangeStart = range?.start ?? start ?? 0;
        totalSize = range?.total;
        limit = range != null
            ? range.end - range.start + 1
            : (end != null ? end - (start ?? 0) + 1 : (maxBytes ?? 1 << 30));
      } else {
        rangeStart = 0;
        totalSize = response.contentLength >= 0
            ? response.contentLength
            : null;
        limit = maxBytes ?? 1 << 30;
      }

      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
        if (builder.length >= limit) break;
      }
      final bytes = builder.takeBytes();
      final trimmed = bytes.length > limit
          ? Uint8List.sublistView(bytes, 0, limit)
          : bytes;
      return _FetchedBytes(
        bytes: trimmed,
        rangeStart: rangeStart,
        totalSize: totalSize,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  String _coverExtension(String? mimeType) {
    return switch (mimeType?.toLowerCase()) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      'image/gif' => 'gif',
      _ => 'jpg',
    };
  }
}

class _FetchedBytes {
  const _FetchedBytes({
    required this.bytes,
    required this.rangeStart,
    this.totalSize,
  });

  final Uint8List bytes;

  /// Absolute offset in the resource of `bytes[0]`.
  final int rangeStart;

  /// Length of the whole resource when the server reported it.
  final int? totalSize;

  int get rangeEnd => rangeStart + bytes.length;
}

class _ContentRange {
  const _ContentRange({required this.start, required this.end, this.total});

  final int start;
  final int end;
  final int? total;
}

/// Parses `Content-Range: bytes 0-1023/4096` (the total may be `*`).
_ContentRange? _parseContentRange(String? header) {
  if (header == null) return null;
  final match = RegExp(
    r'bytes\s+(\d+)-(\d+)/(\d+|\*)',
    caseSensitive: false,
  ).firstMatch(header.trim());
  if (match == null) return null;
  final start = int.tryParse(match.group(1)!);
  final end = int.tryParse(match.group(2)!);
  if (start == null || end == null || end < start) return null;
  final total = match.group(3) == '*' ? null : int.tryParse(match.group(3)!);
  return _ContentRange(start: start, end: end, total: total);
}
