import '../../domain/media.dart';

/// A single video opened by the P0 test player.
class VideoP0Request {
  const VideoP0Request({required this.accountId, required this.item});

  final String accountId;
  final MediaItem item;
}
