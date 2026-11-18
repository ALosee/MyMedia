import 'dart:typed_data';

class TrackMetadata {
  const TrackMetadata({
    this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.trackNo,
    this.discNo,
    this.year,
    this.duration,
    this.coverBytes,
    this.coverMimeType,
  });

  final String? title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final int? trackNo;
  final int? discNo;
  final int? year;
  final Duration? duration;
  final Uint8List? coverBytes;
  final String? coverMimeType;

  bool get hasDisplayData =>
      (title?.trim().isNotEmpty ?? false) ||
      (artist?.trim().isNotEmpty ?? false) ||
      (album?.trim().isNotEmpty ?? false) ||
      coverBytes != null;

  TrackMetadata copyWith({
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    int? trackNo,
    int? discNo,
    int? year,
    Duration? duration,
    Uint8List? coverBytes,
    String? coverMimeType,
  }) {
    return TrackMetadata(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumArtist: albumArtist ?? this.albumArtist,
      trackNo: trackNo ?? this.trackNo,
      discNo: discNo ?? this.discNo,
      year: year ?? this.year,
      duration: duration ?? this.duration,
      coverBytes: coverBytes ?? this.coverBytes,
      coverMimeType: coverMimeType ?? this.coverMimeType,
    );
  }
}
