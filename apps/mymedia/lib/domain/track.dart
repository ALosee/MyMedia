import 'media.dart';

enum MetadataState { pending, ok, failed }

class Track {
  const Track({
    required this.id,
    required this.accountId,
    required this.path,
    required this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.trackNo,
    this.discNo,
    this.year,
    this.duration,
    this.format,
    this.bitrate,
    this.sampleRate,
    this.coverPath,
    this.size,
    this.mtime,
    this.metadataState = MetadataState.ok,
  });

  final String id;
  final String accountId;
  final String path;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final int? trackNo;
  final int? discNo;
  final int? year;
  final Duration? duration;
  final String? format;
  final int? bitrate;
  final int? sampleRate;
  final String? coverPath;
  final int? size;
  final DateTime? mtime;
  final MetadataState metadataState;

  String get displayTitle {
    final value = title.trim();
    return value.isEmpty ? _basename(path) : value;
  }

  String get displayArtist {
    final value = artist?.trim();
    return value == null || value.isEmpty ? '未知艺术家' : value;
  }

  String get displayAlbum {
    final value = album?.trim();
    return value == null || value.isEmpty ? '未知专辑' : value;
  }

  String get albumKey => '${album ?? '未知专辑'}::${albumArtist ?? artist ?? ''}';

  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      accountId: accountId,
      path: path,
      name: displayTitle,
      type: MediaType.audio,
      size: size,
      mtime: mtime,
    );
  }

  Track copyWith({
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    int? trackNo,
    int? discNo,
    int? year,
    Duration? duration,
    String? format,
    int? bitrate,
    int? sampleRate,
    String? coverPath,
    MetadataState? metadataState,
  }) {
    return Track(
      id: id,
      accountId: accountId,
      path: path,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumArtist: albumArtist ?? this.albumArtist,
      trackNo: trackNo ?? this.trackNo,
      discNo: discNo ?? this.discNo,
      year: year ?? this.year,
      duration: duration ?? this.duration,
      format: format ?? this.format,
      bitrate: bitrate ?? this.bitrate,
      sampleRate: sampleRate ?? this.sampleRate,
      coverPath: coverPath ?? this.coverPath,
      size: size,
      mtime: mtime,
      metadataState: metadataState ?? this.metadataState,
    );
  }

  @override
  bool operator ==(Object other) => other is Track && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

class Album {
  const Album({
    required this.id,
    required this.name,
    required this.tracks,
    this.artist,
  });

  final String id;
  final String name;
  final String? artist;
  final List<Track> tracks;

  Track get first => tracks.first;

  Duration get totalDuration => tracks.fold(
    Duration.zero,
    (total, track) => total + (track.duration ?? Duration.zero),
  );
}

class Artist {
  const Artist({required this.name, required this.tracks});

  final String name;
  final List<Track> tracks;
}

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  final name = index == -1 ? normalized : normalized.substring(index + 1);
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}
