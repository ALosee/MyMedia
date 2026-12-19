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
  // "SE01.01" / "S01.02" / "S01-02": season and episode separated only by a
  // delimiter. Common in Chinese scene releases. The lookahead keeps quality
  // tokens such as "720p" from being read as an episode number.
  static final RegExp _compactSeasonEpisode = RegExp(
    r'(?<![A-Za-z0-9])[sS][eE]?(\d{1,2})[\s._-]+(\d{1,3})(?![0-9pPiI])',
  );
  static final RegExp _xEpisode = RegExp(r'\b(\d{1,2})x(\d{1,3})\b');
  static final RegExp _chineseEpisode = RegExp(r'第\s*(\d{1,3})\s*[集话]');
  static final RegExp _chineseSeason = RegExp(
    r'第\s*(\d{1,2}|[一二三四五六七八九十]{1,3})\s*季',
  );
  static final RegExp _year = RegExp(r'(?<!\d)((?:19|20)\d{2})(?!\d)');
  static final RegExp _leadingEpisode = RegExp(r'^(\d{1,3})(?:[\s._-]+|$)');
  static final RegExp _leadingEpisodeE = RegExp(
    r'^[eE][pP]?(\d{1,3})(?:[\s._-]+|$)',
  );

  static final RegExp _seasonOnlyFolder = RegExp(
    r'^(?:season[\s._-]*(\d{1,2})|[sS][\s._-]*(\d{1,2})|'
    r'第\s*(\d{1,2}|[一二三四五六七八九十]{1,3})\s*季)$',
    caseSensitive: false,
  );
  static final RegExp _chineseSeasonFolder = RegExp(
    r'^(.+?)\s*第\s*(\d{1,2}|[一二三四五六七八九十]{1,3})\s*季$',
  );
  static final RegExp _taggedSeasonFolder = RegExp(
    r'^(.+?)([\s._-]+)?(?:season[\s._-]*(\d{1,2})|[sS](\d{1,2}))$',
    caseSensitive: false,
  );
  static final RegExp _numberedShowFolder = RegExp(r'^(.+?)(\s*)(\d{1,2})$');

  static final RegExp _urls = RegExp(
    r'(?:https?://|www\.)\S+',
    caseSensitive: false,
  );
  static final RegExp _resolutionTags = RegExp(
    r'(?<![A-Za-z0-9])(?:(?:bd|hd|fhd|uhd|fullhd)[\s._-]*)?'
    r'(?:2160[pi]|1080[pi]|720p|576p|480p|4k)(?![A-Za-z0-9])',
    caseSensitive: false,
  );
  static final RegExp _releaseTags = RegExp(
    r'\b(?:bluray|blu-ray|bdrip|brrip|webrip|web-dl|webdl|hdtv|hdrip|dvdrip|'
    r'remux|hdr10?|hdr|dolby|vision|atmos|truehd|dts(?:-hd)?|aac|'
    r'ac3|eac3|flac|x264|x265|h264|h265|hevc|avc|10bit|8bit|proper|repack|'
    r'extended|uncut|dubbed|subbed|multi|5[._]1|7[._]1|2[._]0|'
    r'chs&eng|chs&cht|cht&eng|chs|cht|eng|gb&big5|big5)\b',
    caseSensitive: false,
  );
  static final RegExp _sourceTags = RegExp(
    r'\b(?:AMZN|NF|DSNP|ATVP|HMAX|PCOK|HULU)\b',
  );
  static final RegExp _releaseGroups = RegExp(
    r'(?<![A-Za-z0-9])(?:YYeTs(?:字幕组)?|人人影视|CHAOSPACE|FRDS|CMCT)'
    r'(?![A-Za-z0-9])',
    caseSensitive: false,
  );
  static final RegExp _chineseTags = RegExp(
    r'(?:中英特效字幕|中英双字|中英字幕|中文字幕|双语字幕|中英双语|国粤双语|'
    r'内封字幕|内嵌字幕|特效字幕|简繁英字幕|简繁字幕|简繁|中字|双语|简体|繁体|'
    r'国语|粤语|字幕)',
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

    final compactSeasonEpisode = _compactSeasonEpisode.firstMatch(stem);
    if (compactSeasonEpisode != null) {
      return _episodeFrom(
        stem: stem,
        match: compactSeasonEpisode,
        parent: parent,
        grandParent: grandParent,
        year: year,
        season: int.tryParse(compactSeasonEpisode.group(1)!),
        episode: int.tryParse(compactSeasonEpisode.group(2)!),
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
            _parseNumber(seasonMatch?.group(1) ?? '') ??
            _folderInfo(parent)?.season,
        episode: int.tryParse(chineseEpisode.group(1)!),
      );
    }

    final folderSeason = _folderInfo(parent)?.season;
    if (folderSeason != null) {
      final leading =
          _leadingEpisode.firstMatch(stem) ?? _leadingEpisodeE.firstMatch(stem);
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
    final parentInfo = _folderInfo(parent);
    if (parentInfo != null) {
      final show = parentInfo.showTitle;
      if (show != null && show.isNotEmpty) return show;
      // A pure season folder ("Season 3"): the show name is one level up.
      final grandShow = _folderInfo(grandParent)?.showTitle;
      return grandShow != null && grandShow.isNotEmpty ? grandShow : null;
    }
    final grandShow = _folderInfo(grandParent)?.showTitle;
    return grandShow != null && grandShow.isNotEmpty ? grandShow : null;
  }

  /// Classifies a directory name.
  ///
  /// Recognizes pure season folders ("Season 3", "S03", "第3季"), folders that
  /// carry both show and season ("Modern Family S09", "绝命毒师1",
  /// "绝命毒师 第二季"), and plain show folders ("Breaking Bad").
  static _FolderInfo? _folderInfo(String? raw) {
    if (raw == null) return null;
    final folder = raw.trim();
    if (folder.isEmpty || _isGenericFolder(folder)) return null;

    final seasonOnly = _seasonOnlyFolder.firstMatch(folder);
    if (seasonOnly != null) {
      for (final group in [
        seasonOnly.group(1),
        seasonOnly.group(2),
        seasonOnly.group(3),
      ]) {
        final season = _parseNumber(group ?? '');
        if (season != null) {
          return _FolderInfo(season: season, seasonOnly: true);
        }
      }
      return null;
    }

    final chineseSeason = _chineseSeasonFolder.firstMatch(folder);
    if (chineseSeason != null) {
      final season = _parseNumber(chineseSeason.group(2) ?? '');
      final show = _clean(chineseSeason.group(1)!);
      if (season != null) {
        if (show.isEmpty) {
          return _FolderInfo(season: season, seasonOnly: true);
        }
        return _FolderInfo(showTitle: show, season: season);
      }
    }

    final tagged = _taggedSeasonFolder.firstMatch(folder);
    if (tagged != null) {
      final prefix = tagged.group(1)!;
      final separator = tagged.group(2);
      final season = _parseNumber(tagged.group(3) ?? tagged.group(4) ?? '');
      final runes = prefix.trimRight().runes;
      final joinedDirectly = separator == null || separator.isEmpty;
      // "iOS16" is not "iO" + season 16: without a separator, only a CJK
      // prefix may be glued to the season marker.
      final gluedToLatin =
          joinedDirectly &&
          runes.isNotEmpty &&
          _isAsciiLetter(runes.last);
      if (season != null && !gluedToLatin) {
        final show = _clean(prefix);
        if (show.isEmpty) {
          return _FolderInfo(season: season, seasonOnly: true);
        }
        return _FolderInfo(showTitle: show, season: season);
      }
    }

    // "绝命毒师1" / "Show 2": show name with a trailing season number.
    final numbered = _numberedShowFolder.firstMatch(folder);
    if (numbered != null) {
      final prefix = numbered.group(1)!;
      final separator = numbered.group(2)!;
      final season = int.tryParse(numbered.group(3)!);
      final runes = prefix.runes;
      if (season != null &&
          runes.isNotEmpty &&
          _endsLikeTitle(runes.last) &&
          (separator.isNotEmpty || !_isAsciiLetter(runes.last))) {
        final show = _clean(prefix);
        if (show.isNotEmpty) {
          return _FolderInfo(showTitle: show, season: season);
        }
      }
    }

    final show = _clean(folder);
    return show.isEmpty ? null : _FolderInfo(showTitle: show);
  }

  static int? _parseNumber(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final arabic = int.tryParse(value);
    if (arabic != null) return arabic;
    const digits = {
      '零': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    var total = 0;
    var current = 0;
    for (final char in value.split('')) {
      if (char == '十') {
        total += (current == 0 ? 1 : current) * 10;
        current = 0;
      } else if (digits.containsKey(char)) {
        current = digits[char]!;
      } else {
        return null;
      }
    }
    return total + current;
  }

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
      'tv shows',
      'tvshows',
      'media',
      'library',
      'download',
      'downloads',
      '影视',
      '影视资源',
      '电影',
      '视频',
      '剧集',
      '电视剧',
      '连续剧',
      '下载',
    }.contains(normalized);
  }

  static bool _isAsciiLetter(int rune) =>
      (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);

  static bool _endsLikeTitle(int rune) {
    if (_isAsciiLetter(rune)) return true;
    return (rune >= 0x4E00 && rune <= 0x9FFF) || // CJK
        (rune >= 0x3040 && rune <= 0x30FF) || // Kana
        (rune >= 0xAC00 && rune <= 0xD7AF) || // Hangul
        (rune >= 0x00C0 && rune <= 0x024F); // accented Latin
  }

  static int? _findYear(String? value) {
    if (value == null) return null;
    final match = _year.firstMatch(value);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static String _clean(String raw) {
    var value = raw.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    value = value.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    value = value.replaceAll(_urls, ' ');
    value = value.replaceAll(RegExp(r'[._]+'), ' ');
    value = value.replaceAll(_resolutionTags, ' ');
    value = value.replaceAll(_releaseTags, ' ');
    value = value.replaceAll(_sourceTags, ' ');
    value = value.replaceAll(_releaseGroups, ' ');
    value = value.replaceAll(_chineseTags, ' ');
    value = value.replaceAll(
      RegExp(r'第\s*(?:\d{1,2}|[一二三四五六七八九十]{1,3})\s*季'),
      ' ',
    );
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

class _FolderInfo {
  const _FolderInfo({this.showTitle, this.season, this.seasonOnly = false});

  final String? showTitle;
  final int? season;

  /// True for folders that only mark a season, such as "Season 3".
  final bool seasonOnly;
}
