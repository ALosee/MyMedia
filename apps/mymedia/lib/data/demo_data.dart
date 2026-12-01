import '../domain/media.dart';
import '../domain/source_config.dart';
import '../domain/track.dart';

class DemoData {
  static const sourceId = 'demo';

  static const source = SourceConfig(
    id: sourceId,
    kind: SourceKind.demo,
    label: '演示媒体',
    rootPath: '/',
  );

  static const tracks = <Track>[
    Track(
      id: 'demo:midnight-1',
      accountId: sourceId,
      path: '/demo/Midnight Cinema/01 - 夜航.flac',
      title: '夜航',
      artist: 'MyMedia Ensemble',
      album: 'Midnight Cinema',
      albumArtist: 'MyMedia Ensemble',
      trackNo: 1,
      duration: Duration(seconds: 10),
      format: 'WAV',
      bitrate: 1411,
      sampleRate: 44100,
      metadataState: MetadataState.ok,
    ),
    Track(
      id: 'demo:midnight-2',
      accountId: sourceId,
      path: '/demo/Midnight Cinema/02 - 霓虹雨.flac',
      title: '霓虹雨',
      artist: 'MyMedia Ensemble',
      album: 'Midnight Cinema',
      albumArtist: 'MyMedia Ensemble',
      trackNo: 2,
      duration: Duration(seconds: 10),
      format: 'WAV',
      bitrate: 1411,
      sampleRate: 44100,
      metadataState: MetadataState.ok,
    ),
    Track(
      id: 'demo:paper-1',
      accountId: sourceId,
      path: '/demo/Paper Planets/01 - 纸行星.flac',
      title: '纸行星',
      artist: 'Lin & The Satellites',
      album: 'Paper Planets',
      albumArtist: 'Lin & The Satellites',
      trackNo: 1,
      duration: Duration(seconds: 10),
      format: 'WAV',
      bitrate: 1411,
      sampleRate: 44100,
      metadataState: MetadataState.ok,
    ),
    Track(
      id: 'demo:paper-2',
      accountId: sourceId,
      path: '/demo/Paper Planets/02 - 低轨道.flac',
      title: '低轨道',
      artist: 'Lin & The Satellites',
      album: 'Paper Planets',
      albumArtist: 'Lin & The Satellites',
      trackNo: 2,
      duration: Duration(seconds: 10),
      format: 'WAV',
      bitrate: 1411,
      sampleRate: 44100,
      metadataState: MetadataState.ok,
    ),
    Track(
      id: 'demo:city-1',
      accountId: sourceId,
      path: '/demo/城市慢速/01 - 末班车.flac',
      title: '末班车',
      artist: '城市慢速',
      album: '城市慢速',
      albumArtist: '城市慢速',
      trackNo: 1,
      duration: Duration(seconds: 10),
      format: 'WAV',
      bitrate: 1411,
      sampleRate: 44100,
      metadataState: MetadataState.ok,
    ),
    Track(
      id: 'demo:city-2',
      accountId: sourceId,
      path: '/demo/城市慢速/02 - 凌晨四点.flac',
      title: '凌晨四点',
      artist: '城市慢速',
      album: '城市慢速',
      albumArtist: '城市慢速',
      trackNo: 2,
      duration: Duration(seconds: 10),
      format: 'WAV',
      bitrate: 1411,
      sampleRate: 44100,
      metadataState: MetadataState.ok,
    ),
  ];

  static List<MediaItem> itemsForAlbum(String album) {
    return tracks
        .where((track) => (track.album ?? '未知专辑') == album)
        .map((track) => track.toMediaItem())
        .toList();
  }
}
