import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/domain/lyrics.dart';

void main() {
  test('parses timestamps, offsets and multiple timestamps per line', () {
    final lyrics = LrcParser.parse('''
[offset:100]
[00:01.50]第一行
[00:02]第二行
[00:03.00][00:05.00]副歌
[ar:Artist]
''');

    expect(lyrics.lines.length, 4);
    expect(lyrics.lines[0].text, '第一行');
    expect(lyrics.lines[0].time, const Duration(milliseconds: 1600));
    expect(lyrics.lines[1].time, const Duration(milliseconds: 2100));
    expect(lyrics.lines[2].text, '副歌');
    expect(lyrics.lines[2].time, const Duration(milliseconds: 3100));
    expect(lyrics.lines[3].time, const Duration(milliseconds: 5100));
  });

  test('indexAt returns the latest line at or before the position', () {
    final lyrics = LrcParser.parse('''
[00:00.00]A
[00:02.00]B
[00:04.00]C
''');

    expect(lyrics.indexAt(const Duration(seconds: 1)), 0);
    expect(lyrics.indexAt(const Duration(seconds: 2)), 1);
    expect(lyrics.indexAt(const Duration(seconds: 3)), 1);
    expect(lyrics.indexAt(const Duration(seconds: 9)), 2);
  });

  test('ignores metadata-only and malformed lines', () {
    final lyrics = LrcParser.parse('''
[ti:Song]
[ar:Artist]
not a lyric
[99:99.999]
''');

    expect(lyrics.isEmpty, isTrue);
  });
}
