import '../domain/media.dart';
import '../domain/source_config.dart';

/// A tiny video source that behaves like OpenList for the P0 player:
/// list a folder, resolve a file, play it. No account or network required.
class DemoVideoData {
  static const sourceId = 'demo-video';

  static const source = SourceConfig(
    id: sourceId,
    kind: SourceKind.demo,
    label: '演示视频',
    rootPath: '/',
  );

  static const folderPath = '/demo-videos';
  static const videoPath = '$folderPath/Sintel 预告片 12s.mp4';
  static const videoFileName = 'Sintel 预告片 12s.mp4';
  static const assetPath = 'assets/videos/demo.mp4';
  static const videoSize = 840616;

  static const folder = MediaItem(
    id: 'demo-video:folder',
    accountId: sourceId,
    path: folderPath,
    name: '示例视频',
    type: MediaType.folder,
  );

  static const video = MediaItem(
    id: 'demo-video:sintel-trailer',
    accountId: sourceId,
    path: videoPath,
    name: videoFileName,
    type: MediaType.video,
    size: videoSize,
  );
}
