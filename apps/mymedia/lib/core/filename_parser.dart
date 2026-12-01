const audioExtensions = {
  'mp3',
  'flac',
  'm4a',
  'aac',
  'ogg',
  'opus',
  'wav',
  'ape',
  'wma',
  'aiff',
  'aif',
  'dsf',
  'dff',
};

const videoExtensions = {
  'mp4',
  'm4v',
  'mkv',
  'avi',
  'mov',
  'wmv',
  'flv',
  'webm',
  'mpg',
  'mpeg',
  'm2v',
  'ts',
  'm2ts',
  'mts',
  'rm',
  'rmvb',
  '3gp',
  'ogv',
  'asf',
  'vob',
  'divx',
  'f4v',
};

const subtitleExtensions = {'srt', 'ass', 'ssa', 'vtt', 'sub'};

const lyricsExtensions = {'lrc', 'txt'};

bool isAudioPath(String path) => audioExtensions.contains(extensionOf(path));

bool isVideoPath(String path) => videoExtensions.contains(extensionOf(path));

bool isSubtitlePath(String path) =>
    subtitleExtensions.contains(extensionOf(path));

bool isLyricsPath(String path) => lyricsExtensions.contains(extensionOf(path));

String extensionOf(String path) {
  final normalized = path.replaceAll('\\', '/');
  final name = normalized.split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

String basenameOf(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index == -1 ? normalized : normalized.substring(index + 1);
}

String stemOf(String path) {
  final name = basenameOf(path);
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String parentOf(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  if (index <= 0) return '/';
  return normalized.substring(0, index);
}

class ParsedFilename {
  const ParsedFilename({
    required this.title,
    this.artist,
    this.album,
    this.trackNo,
  });

  final String title;
  final String? artist;
  final String? album;
  final int? trackNo;
}

class FilenameParser {
  static ParsedFilename parse(String path) {
    final segments = path
        .replaceAll('\\', '/')
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    final fileName = segments.isEmpty ? path : segments.last;
    var stem = stemOf(fileName);
    int? trackNo;

    final trackMatch = RegExp(r'^(\d{1,3})[\s._-]+').firstMatch(stem);
    if (trackMatch != null) {
      trackNo = int.tryParse(trackMatch.group(1)!);
      stem = stem.substring(trackMatch.end);
    }

    String? artist;
    final parts = stem.split(' - ');
    if (parts.length >= 2) {
      artist = parts.first.trim();
      stem = parts.sublist(1).join(' - ').trim();
    }

    final parent = segments.length >= 2 ? segments[segments.length - 2] : null;
    return ParsedFilename(
      title: stem.trim().isEmpty ? stemOf(fileName) : stem.trim(),
      artist: artist,
      album: parent == null || parent == 'Music' ? null : parent,
      trackNo: trackNo,
    );
  }
}
