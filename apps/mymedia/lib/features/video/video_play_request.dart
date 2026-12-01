import '../../domain/media.dart';

/// Everything the video player needs to open one file.
class VideoPlayRequest {
  const VideoPlayRequest({
    required this.accountId,
    required this.item,
    this.startAt,
    this.diagnostics = false,
  });

  final String accountId;
  final MediaItem item;
  final Duration? startAt;

  /// Shows the P0 diagnostics overlay and software-decode fallback.
  final bool diagnostics;
}
