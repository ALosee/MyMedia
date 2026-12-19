enum MediaType { audio, video, image, folder, unknown }

/// The storage technologies the app can read from.
///
/// Each kind has its own adapter in `data/sources/` and its own form in
/// `features/sources/`. Adding a source type means adding a value here, an
/// adapter to `sourceAdapters`, and a form branch.
enum SourceKind { demo, webdav, local, smb }

/// A single entry returned by a [MediaSource].
class MediaItem {
  const MediaItem({
    required this.id,
    required this.accountId,
    required this.path,
    required this.name,
    required this.type,
    this.size,
    this.mtime,
    this.mimeType,
    this.remoteId,
  });

  final String id;
  final String accountId;
  final String path;
  final String name;
  final MediaType type;
  final int? size;
  final DateTime? mtime;
  final String? mimeType;
  final String? remoteId;

  bool get isAudio => type == MediaType.audio;
  bool get isVideo => type == MediaType.video;
  bool get isFolder => type == MediaType.folder;
}

/// Everything the player needs to open a stream.
class StreamInfo {
  const StreamInfo({
    required this.uri,
    this.headers = const {},
    this.expiresAt,
    this.supportsRange = true,
  });

  final Uri uri;
  final Map<String, String> headers;
  final DateTime? expiresAt;
  final bool supportsRange;

  bool get isLocalFile => uri.scheme == 'file';
}

class SourceCapabilities {
  const SourceCapabilities({
    this.canSearch = false,
    this.canRange = true,
    this.directLinkExpires = false,
    this.maxConcurrentStreams = 2,
    this.needsProxyForPlayback = false,
  });

  final bool canSearch;
  final bool canRange;
  final bool directLinkExpires;
  final int maxConcurrentStreams;
  final bool needsProxyForPlayback;
}

/// A source of media. Keep this interface free of Flutter and provider types.
abstract class MediaSource {
  String get id;
  SourceKind get kind;
  SourceCapabilities get capabilities;

  Future<List<MediaItem>> list(String path);

  Future<StreamInfo> resolve(MediaItem item);

  /// Resolves a fresh stream URL after a 403 / expired link. Sources with a
  /// resolver cache should invalidate the item first.
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  Future<List<MediaItem>> search(String keyword, {String? path});

  /// Reads a small text sidecar (for example a .lrc file).
  Future<String?> readText(MediaItem item) async => null;

  Future<void> dispose();
}
