class LyricLine {
  const LyricLine({required this.time, required this.text});

  final Duration time;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines);

  final List<LyricLine> lines;

  bool get isEmpty => lines.isEmpty;

  int indexAt(Duration position) {
    if (lines.isEmpty) return -1;
    var current = 0;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].time <= position) {
        current = i;
      } else {
        break;
      }
    }
    return current;
  }
}

class LrcParser {
  static final _timestamp = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );

  static Lyrics parse(String source) {
    final lines = <LyricLine>[];
    var offset = Duration.zero;

    for (final rawLine in source.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final offsetMatch = RegExp(
        r'^\[offset:([+-]?\d+)\]$',
        caseSensitive: false,
      ).firstMatch(line);
      if (offsetMatch != null) {
        offset = Duration(
          milliseconds: int.tryParse(offsetMatch.group(1)!) ?? 0,
        );
        continue;
      }

      final matches = _timestamp.allMatches(line).toList();
      if (matches.isEmpty) continue;

      final text = line.replaceAll(_timestamp, '').trim();
      if (text.isEmpty) continue;

      for (final match in matches) {
        final minutes = int.parse(match.group(1)!);
        final seconds = int.parse(match.group(2)!);
        final fraction = match.group(3);
        final milliseconds = switch (fraction) {
          null => 0,
          _ when fraction.length == 1 => int.parse(fraction) * 100,
          _ when fraction.length == 2 => int.parse(fraction) * 10,
          _ => int.parse(fraction.substring(0, 3)),
        };
        final time =
            Duration(
              minutes: minutes,
              seconds: seconds,
              milliseconds: milliseconds,
            ) +
            offset;
        lines.add(LyricLine(time: time, text: text));
      }
    }

    lines.sort((a, b) => a.time.compareTo(b.time));
    return Lyrics(lines);
  }
}
