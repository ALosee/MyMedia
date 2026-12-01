import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/filename_parser.dart';
import '../core/ids.dart';
import '../domain/media.dart';
import 'demo_data.dart';
import 'demo_video_data.dart';

class DemoSource implements MediaSource {
  Future<File>? _fileFuture;
  Future<File>? _videoFileFuture;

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
      return [
        ...albums.map(
          (album) => MediaItem(
            id: stableMediaId(id, '/demo/$album'),
            accountId: id,
            path: '/demo/$album',
            name: album,
            type: MediaType.folder,
          ),
        ),
        DemoVideoData.folder,
      ];
    }

    if (normalized == DemoVideoData.folderPath) {
      return const [DemoVideoData.video];
    }

    if (normalized.startsWith('/demo/')) {
      final album = normalized.substring('/demo/'.length);
      return DemoData.itemsForAlbum(album);
    }

    return const [];
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) async {
    if (item.isVideo) {
      final file = await _ensureVideoFile();
      return StreamInfo(uri: Uri.file(file.path));
    }
    final file = await _ensureFile();
    return StreamInfo(uri: Uri.file(file.path));
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    final query = keyword.toLowerCase();
    final results = DemoData.tracks
        .where(
          (track) => '${track.title} ${track.artist} ${track.album}'
              .toLowerCase()
              .contains(query),
        )
        .map((track) => track.toMediaItem())
        .toList();
    if (DemoVideoData.video.name.toLowerCase().contains(query)) {
      results.add(DemoVideoData.video);
    }
    return results;
  }

  @override
  Future<String?> readText(MediaItem item) async {
    if (!isLyricsPath(item.path)) return null;
    return rootBundle.loadString('assets/lyrics/demo.lrc');
  }

  @override
  Future<void> dispose() async {}

  Future<File> _ensureFile() => _fileFuture ??= _prepare();

  Future<File> _ensureVideoFile() => _videoFileFuture ??= _prepareVideo();

  Future<File> _prepareVideo() async {
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/mymedia_demo_video.mp4');
    if (await file.exists() && await file.length() == DemoVideoData.videoSize) {
      return file;
    }

    final data = await rootBundle.load(DemoVideoData.assetPath);
    await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return file;
  }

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
