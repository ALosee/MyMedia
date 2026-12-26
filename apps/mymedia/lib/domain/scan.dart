/// Which scanner a source's last completed scan marker belongs to. Audio and
/// video roots are scanned independently, so each keeps its own marker.
enum ScanMedia { audio, video }

class ScanProgress {
  const ScanProgress({
    this.directories = 0,
    this.files = 0,
    this.tracks = 0,
    this.currentPath = '',
  });

  final int directories;
  final int files;
  final int tracks;
  final String currentPath;

  ScanProgress copyWith({
    int? directories,
    int? files,
    int? tracks,
    String? currentPath,
  }) {
    return ScanProgress(
      directories: directories ?? this.directories,
      files: files ?? this.files,
      tracks: tracks ?? this.tracks,
      currentPath: currentPath ?? this.currentPath,
    );
  }
}

class ScanResult {
  const ScanResult({
    required this.tracks,
    required this.directories,
    this.removed = 0,
  });

  final int tracks;
  final int directories;

  /// Tracks deleted because the scan no longer saw them (only set when the
  /// scan completed in full and saw at least one track).
  final int removed;
}
