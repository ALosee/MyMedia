import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/filename_parser.dart';
import '../core/ids.dart';
import '../domain/media.dart';
import 'demo_data.dart';

class DemoSource implements MediaSource {
  Future<File>? _fileFuture;

  @override
  String get id => DemoData.sourceId;

  @override
  SourceKind get kind => SourceKind.demo;

  @override
  SourceCapabilities get capabilities =>
      const SourceCapabilities(canSearch: true);

  @override
  Future<List<MediaItem>> list(String path) async {
    final normalized = path.isEmpty ? '/' : path;
    if (normalized == '/') {
      final albums = DemoData.tracks
          .map((track) => track.album ?? '未知专辑')
          .toSet();
      return albums
          .map(
            (album) => MediaItem(
              id: stableMediaId(id, '/demo/$album'),
              accountId: id,
              path: '/demo/$album',
              name: album,
              type: MediaType.folder,
            ),
          )
          .toList();
    }

    if (normalized.startsWith('/demo/')) {
      final album = normalized.substring('/demo/'.length);
      return DemoData.itemsForAlbum(album);
    }

    return const [];
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) async {
    final file = await _ensureFile();
    return StreamInfo(uri: Uri.file(file.path));
  }

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    final query = keyword.toLowerCase();
    return DemoData.tracks
        .where(
          (track) => '${track.title} ${track.artist} ${track.album}'
              .toLowerCase()
              .contains(query),
        )
        .map((track) => track.toMediaItem())
        .toList();
  }

  @override
  Future<String?> readText(MediaItem item) async {
    if (!isLyricsPath(item.path)) return null;
    return rootBundle.loadString('assets/lyrics/demo.lrc');
  }

  @override
  Future<void> dispose() async {}

  Future<File> _ensureFile() => _fileFuture ??= _prepare();

  Future<File> _prepare() async {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/mymedia_demo.wav');
    if (await file.exists() && await file.length() > 0) return file;

    final data = await rootBundle.load('assets/audio/demo.wav');
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return file;
  }
}
