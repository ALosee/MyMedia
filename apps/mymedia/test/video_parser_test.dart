import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/core/video_parser.dart';
import 'package:mymedia/domain/video.dart';

void main() {
  test('parses a movie title and year', () {
    final parsed = VideoNameParser.parse(
      '/Movies/Inception.2010.1080p.BluRay.x264-GROUP.mkv',
    );

    expect(parsed.kind, VideoKind.movie);
    expect(parsed.title, 'Inception');
    expect(parsed.year, 2010);
  });

  test('parses SxxExx episodes and groups the show', () {
    final parsed = VideoNameParser.parse(
      '/TV/Severance/Severance.S02E03.1080p.WEB-DL.mkv',
    );

    expect(parsed.kind, VideoKind.episode);
    expect(parsed.showTitle, 'Severance');
    expect(parsed.season, 2);
    expect(parsed.episode, 3);
    expect(parsed.title, 'S02E03');
  });

  test('parses 1x02 episodes', () {
    final parsed = VideoNameParser.parse(
      '/TV/Some.Show/Some.Show.1x04.HDTV.mkv',
    );

    expect(parsed.kind, VideoKind.episode);
    expect(parsed.showTitle, 'Some Show');
    expect(parsed.season, 1);
    expect(parsed.episode, 4);
  });

  test('uses season folders and leading episode numbers', () {
    final parsed = VideoNameParser.parse(
      '/TV/Breaking Bad/Season 03/05 - Fly.mkv',
    );

    expect(parsed.kind, VideoKind.episode);
    expect(parsed.showTitle, 'Breaking Bad');
    expect(parsed.season, 3);
    expect(parsed.episode, 5);
    expect(parsed.title, 'Fly');
  });

  test('parses Chinese episode and season markers', () {
    final parsed = VideoNameParser.parse('/剧集/庆余年/庆余年 第2季 第05集.mkv');

    expect(parsed.kind, VideoKind.episode);
    expect(parsed.showTitle, '庆余年');
    expect(parsed.season, 2);
    expect(parsed.episode, 5);
  });

  test('falls back to a movie title from a folder', () {
    final parsed = VideoNameParser.parse(
      '/Movies/Interstellar (2014)/Interstellar.mkv',
    );

    expect(parsed.kind, VideoKind.movie);
    expect(parsed.title, 'Interstellar');
    expect(parsed.year, 2014);
  });
}
