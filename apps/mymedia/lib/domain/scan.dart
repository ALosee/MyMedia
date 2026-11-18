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
  const ScanResult({required this.tracks, required this.directories});

  final int tracks;
  final int directories;
}
