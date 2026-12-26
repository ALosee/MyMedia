import 'media.dart';

enum VideoKind { movie, episode }

/// Where a video's TMDB metadata stands: `local` (only the filename was
/// parsed), `scraped` (matched) or `failed` (no match / request failed — the
/// entry can be re-scraped or bound to another title by hand).
enum VideoMetadataState { local, scraped, failed }

VideoMetadataState videoMetadataStateFromName(String? value) {
  return switch (value) {
    'scraped' => VideoMetadataState.scraped,
    'failed' => VideoMetadataState.failed,
    _ => VideoMetadataState.local,
  };
}

/// One indexed video file. The library is folder-free: the player and UI use
/// this model, while the original path is kept only for resolving the stream.
class VideoItem {
  const VideoItem({
    required this.id,
    required this.accountId,
    required this.path,
    required this.title,
    required this.kind,
    this.showTitle,
    this.showDisplayTitle,
    this.season,
    this.episode,
    this.year,
    this.size,
    this.mtime,
    this.format,
    this.duration,
    this.posterPath,
    this.overview,
    this.tmdbId,
    this.metadataState = VideoMetadataState.local,
  });

  final String id;
  final String accountId;
  final String path;
  final String title;
  final VideoKind kind;
  final String? showTitle;
  final String? showDisplayTitle;
  final int? season;
  final int? episode;
  final int? year;
  final int? size;
  final DateTime? mtime;
  final String? format;
  final Duration? duration;
  final String? posterPath;
  final String? overview;
  final int? tmdbId;
  final VideoMetadataState metadataState;

  bool get isEpisode => kind == VideoKind.episode;

  /// True when TMDB matching failed and the entry needs a manual re-scrape
  /// or a manual binding.
  bool get needsRescrape => metadataState == VideoMetadataState.failed;

  String get displayTitle {
    if (!isEpisode) return title;
    final localized = showDisplayTitle?.trim();
    final original = showTitle?.trim();
    final show = localized != null && localized.isNotEmpty
        ? localized
        : original;
    final label = episodeLabel;
    if (show == null || show.isEmpty) return label.isEmpty ? title : label;
    return label.isEmpty ? show : '$show $label';
  }

  String get episodeLabel {
    final s = season;
    final e = episode;
    if (s == null && e == null) return '';
    final seasonPart = s == null ? '' : 'S${s.toString().padLeft(2, '0')}';
    final episodePart = e == null ? '' : 'E${e.toString().padLeft(2, '0')}';
    return '$seasonPart$episodePart';
  }

  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      accountId: accountId,
      path: path,
      name: displayTitle,
      type: MediaType.video,
      size: size,
      mtime: mtime,
    );
  }
}

/// A TV show derived from indexed episodes. No separate show table yet; the
/// grouping lives in a provider.
class VideoShow {
  const VideoShow({
    required this.id,
    required this.title,
    required this.episodes,
    this.year,
    this.posterPath,
  });

  final String id;
  final String title;
  final List<VideoItem> episodes;
  final int? year;
  final String? posterPath;

  /// Combined metadata state of the show's episodes: failed as soon as any
  /// episode failed, scraped only when every episode is scraped.
  VideoMetadataState get metadataState {
    if (episodes.isEmpty) return VideoMetadataState.local;
    if (episodes.every(
      (episode) => episode.metadataState == VideoMetadataState.scraped,
    )) {
      return VideoMetadataState.scraped;
    }
    if (episodes.any(
      (episode) => episode.metadataState == VideoMetadataState.failed,
    )) {
      return VideoMetadataState.failed;
    }
    return VideoMetadataState.local;
  }

  bool get needsRescrape => metadataState == VideoMetadataState.failed;

  Set<int> get seasons => {
    for (final episode in episodes)
      if (episode.season != null) episode.season!,
  };

  int get seasonCount => seasons.isEmpty ? 1 : seasons.length;

  VideoItem? get firstEpisode => episodes.isEmpty ? null : episodes.first;
}

class VideoScanProgress {
  const VideoScanProgress({
    this.directories = 0,
    this.files = 0,
    this.videos = 0,
    this.metadataDone = 0,
    this.metadataTotal = 0,
    this.stage = 'scanning',
    this.currentPath,
  });

  final int directories;
  final int files;
  final int videos;
  final int metadataDone;
  final int metadataTotal;
  final String stage;
  final String? currentPath;
}

class VideoScanResult {
  const VideoScanResult({
    required this.videos,
    required this.directories,
    this.removed = 0,
  });

  final int videos;
  final int directories;

  /// Videos deleted because the scan no longer saw them (only set when the
  /// scan completed in full and saw at least one video).
  final int removed;
}

class VideoScrapeResult {
  const VideoScrapeResult({
    required this.configured,
    this.scraped = 0,
    this.failed = 0,
    this.total = 0,
  });

  final bool configured;
  final int scraped;
  final int failed;
  final int total;
}

/// Saved position for a video item. Used by the player and Continue
/// Watching; it is intentionally separate from the music library.
class VideoProgressEntry {
  const VideoProgressEntry({
    required this.id,
    required this.accountId,
    required this.path,
    required this.title,
    required this.position,
    this.duration,
    this.completed = false,
    this.updatedAt,
  });

  final String id;
  final String accountId;
  final String path;
  final String title;
  final Duration position;
  final Duration? duration;
  final bool completed;
  final DateTime? updatedAt;

  double get fraction {
    final total = duration?.inMilliseconds ?? 0;
    if (total <= 0) return 0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Duration get remaining {
    final total = duration;
    if (total == null) return Duration.zero;
    final value = total - position;
    return value.isNegative ? Duration.zero : value;
  }

  MediaItem toMediaItem() {
    return MediaItem(
      id: id,
      accountId: accountId,
      path: path,
      name: title,
      type: MediaType.video,
    );
  }
}
