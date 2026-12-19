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

  test('parses SE01.01 episodes in show-numbered season folders', () {
    final first = VideoNameParser.parse('/绝命毒师1/SE01.01.mkv');
    final last = VideoNameParser.parse('/绝命毒师5/SE05.16.mkv');

    expect(first.kind, VideoKind.episode);
    expect(first.showTitle, '绝命毒师');
    expect(first.season, 1);
    expect(first.episode, 1);
    expect(first.title, 'S01E01');

    expect(last.kind, VideoKind.episode);
    expect(last.showTitle, '绝命毒师');
    expect(last.season, 5);
    expect(last.episode, 16);
  });

  test('parses Sxx.yy compact episodes and ignores quality tokens', () {
    final parsed = VideoNameParser.parse(
      '/TV/Some Show/Some.Show.S02.03.720p.WEB-DL.mkv',
    );
    final notEpisode = VideoNameParser.parse(
      '/Movies/Some.Show.S01.720p.WEB-DL.mkv',
    );

    expect(parsed.kind, VideoKind.episode);
    expect(parsed.showTitle, 'Some Show');
    expect(parsed.season, 2);
    expect(parsed.episode, 3);
    expect(notEpisode.kind, VideoKind.movie);
  });

  test('reads season numbers from show+season folder names', () {
    final bareNumber = VideoNameParser.parse('/绝命毒师1/01.mkv');
    final chineseSeason = VideoNameParser.parse(
      '/绝命毒师 第二季/03 - 特别篇.mkv',
    );
    final tagged = VideoNameParser.parse(
      '/Modern Family S09/S09E01.mkv',
    );

    expect(bareNumber.kind, VideoKind.episode);
    expect(bareNumber.showTitle, '绝命毒师');
    expect(bareNumber.season, 1);
    expect(bareNumber.episode, 1);

    expect(chineseSeason.kind, VideoKind.episode);
    expect(chineseSeason.showTitle, '绝命毒师');
    expect(chineseSeason.season, 2);
    expect(chineseSeason.episode, 3);
    expect(chineseSeason.title, '特别篇');

    expect(tagged.kind, VideoKind.episode);
    expect(tagged.showTitle, 'Modern Family');
    expect(tagged.season, 9);
    expect(tagged.episode, 1);
  });

  test('cleans release, source and subtitle tags from titles', () {
    final twilight = VideoNameParser.parse(
      '/暮光之城2008/暮光之城.Twilight.2008.BD1080P.YYeTs.中英双字.mp4',
    );
    final breakingDawn = VideoNameParser.parse(
      '/暮光之城4破晓(下)2012/'
      '暮光之城4：破晓（下）.The.Twilight.Saga.Breaking.Dawn.Part.2.2012.'
      'BD1080P.YYeTs.中英双字.mp4',
    );
    final episode = VideoNameParser.parse(
      '/Modern Family S09/'
      'Modern Family S09E01 1080p BluRay CHS&ENG CHAOSPACE.mp4',
    );

    expect(twilight.kind, VideoKind.movie);
    expect(twilight.title, '暮光之城 Twilight');
    expect(twilight.year, 2008);

    expect(breakingDawn.kind, VideoKind.movie);
    expect(breakingDawn.year, 2012);
    expect(breakingDawn.title, contains('暮光之城4：破晓（下）'));
    expect(breakingDawn.title, isNot(contains('BD1080P')));
    expect(breakingDawn.title, isNot(contains('YYeTs')));
    expect(breakingDawn.title, isNot(contains('中英双字')));

    expect(episode.title, 'S09E01');
  });

  test('keeps movie folders with trailing numbers as movies', () {
    final walle = VideoNameParser.parse(
      '/流浪地球2/流浪地球2.2023.1080p.BluRay.x264.mkv',
    );
    final se7en = VideoNameParser.parse('/Movies/Se7en.1995.1080p.BluRay.mkv');

    expect(walle.kind, VideoKind.movie);
    expect(walle.title, '流浪地球2');
    expect(walle.year, 2023);
    expect(se7en.kind, VideoKind.movie);
    expect(se7en.title, 'Se7en');
    expect(se7en.year, 1995);
  });
}
