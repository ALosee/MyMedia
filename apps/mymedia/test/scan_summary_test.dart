import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/domain/scan.dart';
import 'package:mymedia/domain/video.dart';
import 'package:mymedia/features/sources/scan_summary.dart';

void main() {
  test('audio scan summary calls out removed entries', () {
    expect(
      ScanSummary.audio(
        const ScanResult(tracks: 12, directories: 3, removed: 2),
      ),
      '12 首 · 3 个目录 · 已移除 2 条',
    );
  });

  test('summary omits the removed part when nothing was removed', () {
    expect(
      ScanSummary.audio(const ScanResult(tracks: 12, directories: 3)),
      '12 首 · 3 个目录',
    );
    expect(
      ScanSummary.video(
        const VideoScanResult(videos: 5, directories: 2),
        const VideoScrapeResult(configured: true, scraped: 5, total: 5),
      ),
      '5 个视频 · 2 个目录 · TMDB 刮削 5/5',
    );
  });

  test('video scan summary covers scrape states and removals', () {
    const withRemoval = VideoScanResult(
      videos: 5,
      directories: 2,
      removed: 1,
    );
    expect(
      ScanSummary.video(
        withRemoval,
        const VideoScrapeResult(configured: true, scraped: 5, total: 5),
      ),
      '5 个视频 · 2 个目录 · TMDB 刮削 5/5 · 已移除 1 条',
    );
    expect(
      ScanSummary.video(
        const VideoScanResult(videos: 5, directories: 2),
        const VideoScrapeResult(configured: false),
      ),
      '5 个视频 · 2 个目录 · 未配置 TMDB',
    );
    expect(
      ScanSummary.video(const VideoScanResult(videos: 5, directories: 2), null),
      '5 个视频 · 2 个目录 · TMDB 刮削失败',
    );
  });

  test('combined summary adds audio and video removals together', () {
    expect(
      ScanSummary.all(
        const ScanResult(tracks: 10, directories: 2, removed: 1),
        const VideoScanResult(videos: 3, directories: 1, removed: 1),
        const VideoScrapeResult(configured: true, scraped: 3, total: 3),
      ),
      '音频 10 首 · 视频 3 个 · TMDB 刮削 3/3 · 已移除 2 条',
    );
  });
}
