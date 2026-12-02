import '../../domain/media.dart';

/// Everything the video player needs to open one file.
class VideoPlayRequest {
  const VideoPlayRequest({
    required this.accountId,
    required this.item,
    this.startAt,
    this.diagnostics = false,
    this.playlist = const [],
    this.playlistIndex = 0,
  });

  final String accountId;
  final MediaItem item;
  final Duration? startAt;

  /// Shows the P0 diagnostics overlay and software-decode fallback.
  final bool diagnostics;

  /// The surrounding queue (a show's episodes, a movie list, a folder). The
  /// player shows it in its playlist panel and can switch between its items.
  final List<MediaItem> playlist;
  final int playlistIndex;
}
