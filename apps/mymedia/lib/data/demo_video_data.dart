import '../domain/media.dart';
import 'demo_data.dart';

/// The single demo source contains both the music albums and this video
/// folder. `legacySourceId` only exists to fold old installs back into it.
class DemoVideoData {
  static const legacySourceId = 'demo-video';

  static const folderPath = '/demo-videos';
  static const videoPath = '$folderPath/Sintel.2010.480p.mp4';
  static const videoFileName = 'Sintel.2010.480p.mp4';
  static const assetPath = 'assets/videos/demo.mp4';
  static const videoSize = 840616;

  static const folder = MediaItem(
    id: 'demo:video-folder',
    accountId: DemoData.sourceId,
    path: folderPath,
    name: '示例视频',
    type: MediaType.folder,
  );

  static const video = MediaItem(
    id: 'demo:sintel-trailer',
    accountId: DemoData.sourceId,
    path: videoPath,
    name: videoFileName,
    type: MediaType.video,
    size: videoSize,
  );
}
