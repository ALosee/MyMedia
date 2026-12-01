import 'media.dart';

class SourceConfig {
  const SourceConfig({
    required this.id,
    required this.kind,
    required this.label,
    this.baseUrl,
    this.username,
    this.rootPath = '/',
    this.videoRootPath = '/',
    this.createdAt,
  });

  final String id;
  final SourceKind kind;
  final String label;
  final String? baseUrl;
  final String? username;
  final String rootPath;
  final String videoRootPath;
  final DateTime? createdAt;

  bool get isDemo => kind == SourceKind.demo;

  SourceConfig copyWith({
    String? label,
    String? baseUrl,
    String? username,
    String? rootPath,
    String? videoRootPath,
  }) {
    return SourceConfig(
      id: id,
      kind: kind,
      label: label ?? this.label,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      rootPath: rootPath ?? this.rootPath,
      videoRootPath: videoRootPath ?? this.videoRootPath,
      createdAt: createdAt,
    );
  }
}
