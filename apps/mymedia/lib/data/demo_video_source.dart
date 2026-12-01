import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../domain/media.dart';
import 'demo_video_data.dart';

/// Local stand-in for an OpenList video source. It exercises the same
/// list -> resolve -> StreamInfo path as [OpenListSource].
class DemoVideoSource implements MediaSource {
  Future<File>? _fileFuture;

  @override
  String get id => DemoVideoData.sourceId;

  @override
  SourceKind get kind => SourceKind.demo;

  @override
  SourceCapabilities get capabilities =>
      const SourceCapabilities(canSearch: true);

  @override
  Future<List<MediaItem>> list(String path) async {
    final normalized = path.trim().isEmpty ? '/' : path;
    if (normalized == '/') return const [DemoVideoData.folder];
    if (normalized == DemoVideoData.folderPath) {
      return const [DemoVideoData.video];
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
    final query = keyword.trim().toLowerCase();
    if (query.isEmpty) return const [];
    final video = DemoVideoData.video;
    return video.name.toLowerCase().contains(query) ? [video] : const [];
  }

  @override
  Future<String?> readText(MediaItem item) async => null;

  @override
  Future<void> dispose() async {}

  Future<File> _ensureFile() => _fileFuture ??= _prepare();

  Future<File> _prepare() async {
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
}
