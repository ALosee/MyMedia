import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/filename_parser.dart';

void main() {
  test('parses track number, artist, title and parent album', () {
    final parsed = FilenameParser.parse(
      '/Music/Midnight Cinema/01 - MyMedia Ensemble - 夜航.flac',
    );

    expect(parsed.trackNo, 1);
    expect(parsed.artist, 'MyMedia Ensemble');
    expect(parsed.title, '夜航');
    expect(parsed.album, 'Midnight Cinema');
  });

  test('falls back to the file name and parent folder', () {
    final parsed = FilenameParser.parse('/Music/Paper Planets/纸行星.mp3');

    expect(parsed.trackNo, isNull);
    expect(parsed.artist, isNull);
    expect(parsed.title, '纸行星');
    expect(parsed.album, 'Paper Planets');
  });

  test('detects audio and lyric extensions', () {
    expect(isAudioPath('/a/b.flac'), isTrue);
    expect(isAudioPath('/a/b.LRC'), isFalse);
    expect(isLyricsPath('/a/b.LRC'), isTrue);
    expect(extensionOf('/a/b.M4A'), 'm4a');
  });
}
