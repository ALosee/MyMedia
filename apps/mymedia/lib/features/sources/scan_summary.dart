import '../../domain/scan.dart';
import '../../domain/video.dart';

/// User-visible copy of the "scan finished" toast.
///
/// Every line calls out entries the scan removed because they vanished from
/// the source as「已移除 N 条」; when nothing was removed the line stays as it
/// was before cleanup existed.
class ScanSummary {
  const ScanSummary._();

  static String audio(ScanResult result) {
    return '${result.tracks} 首 · ${result.directories} 个目录'
        '${removed(result.removed)}';
  }

  static String video(VideoScanResult result, VideoScrapeResult? scrape) {
    return '${result.videos} 个视频 · ${result.directories} 个目录 · '
        '${scrapeText(scrape)}${removed(result.removed)}';
  }

  static String all(
    ScanResult audio,
    VideoScanResult video,
    VideoScrapeResult? scrape,
  ) {
    return '音频 ${audio.tracks} 首 · 视频 ${video.videos} 个 · '
        '${scrapeText(scrape)}${removed(audio.removed + video.removed)}';
  }

  static String removed(int count) {
    return count > 0 ? ' · 已移除 $count 条' : '';
  }

  static String scrapeText(VideoScrapeResult? scrape) {
    return switch (scrape) {
      null => 'TMDB 刮削失败',
      VideoScrapeResult(configured: false) => '未配置 TMDB',
      VideoScrapeResult(:final scraped, :final total) =>
        'TMDB 刮削 $scraped/$total',
    };
  }
}
