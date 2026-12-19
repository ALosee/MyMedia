import 'media.dart';

/// Broad buckets the source list groups by. Grouping is derived from the
/// source kind so new kinds slot into an existing section automatically.
enum SourceCategory { network, local, builtin }

extension SourceKindMeta on SourceKind {
  String get storageKey => name;

  SourceCategory get category => switch (this) {
    SourceKind.demo => SourceCategory.builtin,
    SourceKind.webdav || SourceKind.smb => SourceCategory.network,
    SourceKind.local => SourceCategory.local,
  };

  /// Reads the persisted kind, returning null for values written by older
  /// versions or by a newer build.
  static SourceKind? fromStorage(String value) => switch (value) {
    'demo' => SourceKind.demo,
    'webdav' => SourceKind.webdav,
    'local' => SourceKind.local,
    'smb' => SourceKind.smb,
    _ => null,
  };
}

/// Keys stored in [SourceConfig.options] for kind-specific settings.
abstract final class SourceOptionKeys {
  static const smbShare = 'share';
  static const smbDomain = 'domain';
  static const insecureTls = 'insecureTls';
}

class SourceConfig {
  const SourceConfig({
    required this.id,
    required this.kind,
    required this.label,
    this.baseUrl,
    this.username,
    this.rootPath = '/',
    this.videoRootPath = '/',
    this.options = const {},
    this.createdAt,
    this.lastConnectedAt,
  });

  final String id;
  final SourceKind kind;
  final String label;

  /// Endpoint of the source:
  /// - webdav: base URL such as `https://nas.local:5006/dav`
  /// - smb: host name or IP such as `192.168.1.10`
  /// - local: absolute directory path
  final String? baseUrl;
  final String? username;
  final String rootPath;
  final String videoRootPath;

  /// Kind-specific settings (SMB share/domain, WebDAV TLS option, ...).
  final Map<String, String> options;
  final DateTime? createdAt;
  final DateTime? lastConnectedAt;

  bool get isDemo => kind == SourceKind.demo;

  String get share => options[SourceOptionKeys.smbShare] ?? '';

  String get smbDomain => options[SourceOptionKeys.smbDomain] ?? '';

  bool get insecureTls => options[SourceOptionKeys.insecureTls] == 'true';

  String get localPath => baseUrl ?? '';

  /// Whether [other] points at the same endpoint with the same credentials,
  /// ignoring presentation and scan-scope fields.
  bool sameConnection(SourceConfig other) {
    if (kind != other.kind) return false;
    if ((baseUrl ?? '') != (other.baseUrl ?? '')) return false;
    if ((username ?? '') != (other.username ?? '')) return false;
    if (options.length != other.options.length) return false;
    for (final entry in options.entries) {
      if (other.options[entry.key] != entry.value) return false;
    }
    return true;
  }

  SourceConfig copyWith({
    String? label,
    String? baseUrl,
    String? username,
    String? rootPath,
    String? videoRootPath,
    Map<String, String>? options,
    DateTime? lastConnectedAt,
  }) {
    return SourceConfig(
      id: id,
      kind: kind,
      label: label ?? this.label,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      rootPath: rootPath ?? this.rootPath,
      videoRootPath: videoRootPath ?? this.videoRootPath,
      options: options ?? this.options,
      createdAt: createdAt,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
    );
  }
}

/// What the editor forms hand to [SourceController] before a source id is
/// assigned. Secrets travel separately so they never end up in the database.
class SourceDraft {
  const SourceDraft({
    required this.kind,
    required this.label,
    this.baseUrl,
    this.username,
    this.secret,
    this.rootPath = '/',
    this.videoRootPath = '/',
    this.options = const {},
  });

  final SourceKind kind;
  final String label;
  final String? baseUrl;
  final String? username;
  final String? secret;
  final String rootPath;
  final String videoRootPath;
  final Map<String, String> options;

  SourceConfig toConfig({required String id}) {
    return SourceConfig(
      id: id,
      kind: kind,
      label: label.trim(),
      baseUrl: baseUrl?.trim(),
      username: username?.trim(),
      rootPath: normalizeSourcePath(rootPath),
      videoRootPath: normalizeSourcePath(videoRootPath),
      options: Map.unmodifiable(options),
      lastConnectedAt: DateTime.now(),
    );
  }
}

/// Canonical form of a root path inside a source: leading slash, no trailing
/// slash, `/` for the root itself.
String normalizeSourcePath(String? raw) {
  var value = (raw ?? '').trim().replaceAll('\\', '/');
  if (value.isEmpty) return '/';
  if (!value.startsWith('/')) value = '/$value';
  while (value.length > 1 && value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  final parts = value.split('/').where((part) => part.isNotEmpty && part != '.');
  return parts.isEmpty ? '/' : '/${parts.join('/')}';
}
