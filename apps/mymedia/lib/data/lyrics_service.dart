import 'package:flutter/services.dart';

import '../core/filename_parser.dart';
import '../domain/lyrics.dart';
import '../domain/track.dart';
import 'demo_data.dart';
import 'source_service.dart';

class LyricsService {
  LyricsService(this._sources);

  final SourceService _sources;

  Future<Lyrics?> load(Track track) async {
    if (track.accountId == DemoData.sourceId) {
      final text = await rootBundle.loadString('assets/lyrics/demo.lrc');
      return LrcParser.parse(text);
    }

    try {
      final source = await _sources.sourceFor(track.accountId);
      final parent = parentOf(track.path);
      final base = stemOf(track.path).toLowerCase();
      final entries = await source.list(parent);
      final candidates = entries
          .where(
            (entry) =>
                !entry.isFolder &&
                isLyricsPath(entry.name) &&
                stemOf(entry.name).toLowerCase().startsWith(base),
          )
          .toList();

      if (candidates.isEmpty) return null;
      final text = await source.readText(candidates.first);
      if (text == null || text.trim().isEmpty) return null;
      return LrcParser.parse(text);
    } catch (_) {
      return null;
    }
  }
}
