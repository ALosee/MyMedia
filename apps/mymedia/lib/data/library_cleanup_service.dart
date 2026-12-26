import 'app_database.dart';
import '../domain/scan.dart';

/// How many indexed rows a source still holds that its last completed scans no
/// longer saw.
class StaleEntryCount {
  const StaleEntryCount({required this.tracks, required this.videos});

  static const zero = StaleEntryCount(tracks: 0, videos: 0);

  final int tracks;
  final int videos;

  int get total => tracks + videos;
}

/// Finds and removes the entries of a source that are gone from the source
/// itself, without running a scan first.
///
/// A scan already cleans up after itself when it completes in full and sees at
/// least one entry. What it deliberately never does is delete anything for a
/// scan that saw *nothing*: an empty (or misconfigured) source must not wipe
/// the library. This service is the user-driven escape hatch for exactly that
/// case — a source that was legitimately emptied.
///
/// "Gone" is measured against the start time of the last scan that completed
/// in full ([LibraryService] and [VideoLibraryService] record it when they
/// finish, even when they saw nothing): any row of the source whose
/// `lastSeenAt` is older than that scan start — or NULL, for rows indexed
/// before the column was populated — was not seen by it. A source that has
/// never completed a scan has no marker, so nothing counts as gone.
///
/// Favourited tracks are never removed: they stay in the library marked as
/// missing so the user can decide. Removing a track also drops its playlist
/// references (empty playlists are kept); removing a video also drops its
/// resume progress.
class LibraryCleanupService {
  LibraryCleanupService(this._db);

  final AppDatabase _db;

  /// Counts what [cleanupStale] would remove for [accountId]. Pass [media]
  /// to look at one scanner only (for example right after a 0-entry audio
  /// scan); leaving it null covers both.
  Future<StaleEntryCount> countStale(
    String accountId, {
    ScanMedia? media,
  }) async {
    final audioScan = media == ScanMedia.video
        ? null
        : await _db.lastScanStartedAt(accountId, ScanMedia.audio);
    final videoScan = media == ScanMedia.audio
        ? null
        : await _db.lastScanStartedAt(accountId, ScanMedia.video);
    return StaleEntryCount(
      tracks: audioScan == null
          ? 0
          : await _db.countStaleTracks(accountId, audioScan),
      videos: videoScan == null
          ? 0
          : await _db.countStaleVideos(accountId, videoScan),
    );
  }

  /// Removes every entry of [accountId] that is gone from the source and
  /// returns how many rows were actually removed. [media] limits this to one
  /// scanner, matching [countStale].
  Future<StaleEntryCount> cleanupStale(
    String accountId, {
    ScanMedia? media,
  }) async {
    final audioScan = media == ScanMedia.video
        ? null
        : await _db.lastScanStartedAt(accountId, ScanMedia.audio);
    final videoScan = media == ScanMedia.audio
        ? null
        : await _db.lastScanStartedAt(accountId, ScanMedia.video);
    return StaleEntryCount(
      tracks: audioScan == null
          ? 0
          : await _db.deleteStaleTracks(accountId, audioScan),
      videos: videoScan == null
          ? 0
          : await _db.deleteStaleVideos(accountId, videoScan),
    );
  }
}
