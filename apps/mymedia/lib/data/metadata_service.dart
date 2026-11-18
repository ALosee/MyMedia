import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/filename_parser.dart';
import '../domain/media.dart';
import '../domain/metadata.dart';

class MetadataService {
  Future<TrackMetadata?> read(
    StreamInfo stream, {
    String? pathHint,
    int maxBytes = 8 * 1024 * 1024,
  }) async {
    if (stream.isLocalFile) {
      final file = File.fromUri(stream.uri);
      if (!await file.exists()) return null;
      return _readFile(file);
    }

    final bytes = await _fetchPrefix(stream, maxBytes);
    if (bytes == null || bytes.isEmpty) return null;

    final directory = await getTemporaryDirectory();
    final extension = extensionOf(pathHint ?? stream.uri.path);
    final file = File(
      p.join(
        directory.path,
        'mymedia_meta_${DateTime.now().microsecondsSinceEpoch}.${extension.isEmpty ? 'bin' : extension}',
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

  Future<Uint8List?> _fetchPrefix(StreamInfo stream, int maxBytes) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(stream.uri);
      for (final header in stream.headers.entries) {
        request.headers.set(header.key, header.value);
      }
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${maxBytes - 1}');

      final response = await request.close();
      if (response.statusCode >= 400) return null;

      final builder = BytesBuilder(copy: false);
      await for (final chunk in response) {
        builder.add(chunk);
        if (builder.length >= maxBytes) break;
      }
      return builder.takeBytes();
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
