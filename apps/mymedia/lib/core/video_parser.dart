import '../domain/video.dart';
import 'filename_parser.dart';

class ParsedVideo {
  const ParsedVideo({
    required this.title,
    required this.kind,
    this.showTitle,
    this.season,
    this.episode,
    this.year,
  });

  final String title;
  final VideoKind kind;
  final String? showTitle;
  final int? season;
  final int? episode;
  final int? year;
}

/// Turns a video filename/path into a library entry.
///
/// This is intentionally local and deterministic: the first video library
/// version classifies movies and TV episodes from names and folders, without
/// external metadata. Scraping posters/overviews can fill the same model
/// later.
class VideoNameParser {
  static final RegExp _seasonEpisode = RegExp(
    r'[sS](\d{1,2})[\s._-]*[eE](\d{1,3})',
  );
  static final RegExp _xEpisode = RegExp(r'\b(\d{1,2})x(\d{1,3})\b');
  static final RegExp _chineseEpisode = RegExp(r'第\s*(\d{1,3})\s*[集话]');
  static final RegExp _chineseSeason = RegExp(r'第\s*(\d{1,2})\s*季');
  static final RegExp _year = RegExp(r'(?<!\d)((?:19|20)\d{2})(?!\d)');
  static final RegExp _leadingEpisode = RegExp(r'^(\d{1,3})[\s._-]+');
  static final RegExp _seasonFolder = RegExp(
    r'^(?:season[\s._-]*\d{1,2}|s\d{1,2}|第\s*\d{1,2}\s*季)$',
    caseSensitive: false,
  );
  static final RegExp _releaseTags = RegExp(
    r'\b(?:2160p|1080p|720p|480p|4k|uhd|bluray|blu-ray|webrip|web-dl|webdl|'
    r'hdtv|hdrip|remux|hdr10?|dolby|vision|atmos|truehd|dts(?:-hd)?|aac|'
    r'ac3|eac3|flac|x264|x265|h264|h265|hevc|avc|10bit|8bit|proper|repack|'
    r'extended|uncut|dubbed|subbed|multi|5[._]1|7[._]1|2[._]0)\b',
    caseSensitive: false,
  );

  static ParsedVideo parse(String path) {
    final segments = path
        .replaceAll('\\', '/')
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .toList();
    final fileName = segments.isEmpty ? path : segments.last;
    final stem = stemOf(fileName);
    final parent = segments.length >= 2 ? segments[segments.length - 2] : null;
    final grandParent = segments.length >= 3
        ? segments[segments.length - 3]
        : null;
    final year = _findYear(stem) ?? _findYear(parent);

    final seasonEpisode = _seasonEpisode.firstMatch(stem);
    if (seasonEpisode != null) {
      return _episodeFrom(
        stem: stem,
        match: seasonEpisode,
        parent: parent,
        grandParent: grandParent,
        year: year,
        season: int.tryParse(seasonEpisode.group(1)!),
        episode: int.tryParse(seasonEpisode.group(2)!),
      );
    }

    final xEpisode = _xEpisode.firstMatch(stem);
    if (xEpisode != null) {
      return _episodeFrom(
        stem: stem,
        match: xEpisode,
        parent: parent,
        grandParent: grandParent,
        year: year,
        season: int.tryParse(xEpisode.group(1)!),
        episode: int.tryParse(xEpisode.group(2)!),
      );
    }

    final chineseEpisode = _chineseEpisode.firstMatch(stem);
    if (chineseEpisode != null) {
      final seasonMatch = _chineseSeason.firstMatch(stem);
      return _episodeFrom(
        stem: stem,
        match: chineseEpisode,
        parent: parent,
        grandParent: grandParent,
        year: year,
        season:
            int.tryParse(seasonMatch?.group(1) ?? '') ??
            _findFolderSeason(parent),
        episode: int.tryParse(chineseEpisode.group(1)!),
      );
    }

    final folderSeason = _findFolderSeason(parent);
    if (folderSeason != null) {
      final leading = _leadingEpisode.firstMatch(stem);
      if (leading != null) {
        final episode = int.tryParse(leading.group(1)!);
        final rest = _clean(stem.substring(leading.end));
        return ParsedVideo(
          title: rest.isEmpty ? _episodeLabel(folderSeason, episode) : rest,
          kind: VideoKind.episode,
          showTitle: _showFromFolders(parent, grandParent),
          season: folderSeason,
          episode: episode,
          year: year,
        );
      }
    }

    var title = _clean(stem);
    if (title.isEmpty) {
      title = parent == null ? stem : _clean(parent);
    }
    return ParsedVideo(
      title: title.isEmpty ? stem : title,
      kind: VideoKind.movie,
      year: year,
    );
  }

  static ParsedVideo _episodeFrom({
    required String stem,
    required RegExpMatch match,
    required String? parent,
    required String? grandParent,
    required int? year,
    required int? season,
    required int? episode,
  }) {
    final before = _clean(stem.substring(0, match.start));
    final after = _clean(stem.substring(match.end));
    final show = before.isNotEmpty
        ? before
        : _showFromFolders(parent, grandParent);

    return ParsedVideo(
      title: after.isEmpty ? _episodeLabel(season, episode) : after,
      kind: VideoKind.episode,
      showTitle: show == null || show.isEmpty ? null : show,
      season: season,
      episode: episode,
      year: year,
    );
  }

  static String? _showFromFolders(String? parent, String? grandParent) {
    if (parent != null &&
        !_isSeasonFolder(parent) &&
        !_isGenericFolder(parent)) {
      return _clean(parent);
    }
    if (grandParent != null &&
        !_isSeasonFolder(grandParent) &&
        !_isGenericFolder(grandParent)) {
      return _clean(grandParent);
    }
    return parent == null ? null : _clean(parent);
  }

  static int? _findFolderSeason(String? folder) {
    if (folder == null) return null;
    final match = RegExp(
      r'^(?:season[\s._-]*(\d{1,2})|s(\d{1,2})|第\s*(\d{1,2})\s*季)$',
      caseSensitive: false,
    ).firstMatch(folder.trim());
    if (match == null) return null;
    for (final group in [match.group(1), match.group(2), match.group(3)]) {
      final value = int.tryParse(group ?? '');
      if (value != null) return value;
    }
    return null;
  }

  static bool _isSeasonFolder(String value) =>
      _seasonFolder.hasMatch(value.trim());

  static bool _isGenericFolder(String value) {
    final normalized = value.trim().toLowerCase();
    return const {
      'movie',
      'movies',
      'film',
      'films',
      'video',
      'videos',
      'tv',
      'shows',
      'series',
      '影视',
      '电影',
      '视频',
      '剧集',
    }.contains(normalized);
  }

  static int? _findYear(String? value) {
    if (value == null) return null;
    final match = _year.firstMatch(value);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static String _clean(String raw) {
    var value = raw.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    value = value.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    value = value.replaceAll(RegExp(r'[._]+'), ' ');
    value = value.replaceAll(_releaseTags, ' ');
    value = value.replaceAll(RegExp(r'第\s*\d{1,2}\s*季'), ' ');
    value = value.replaceAll(_year, ' ');
    value = value.replaceAll(RegExp(r'\s+-\s*[A-Za-z0-9]{2,}\s*$'), ' ');
    value = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    value = value.replaceAll(RegExp(r'^[\s\-–—_]+|[\s\-–—_]+$'), '');
    return value.trim();
  }

  static String _episodeLabel(int? season, int? episode) {
    final s = season?.toString().padLeft(2, '0');
    final e = episode?.toString().padLeft(2, '0');
    if (s == null && e == null) return '未命名剧集';
    if (s == null) return 'E$e';
    return 'S${s}E$e';
  }
}
