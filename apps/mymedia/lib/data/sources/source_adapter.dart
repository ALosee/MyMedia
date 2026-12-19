import '../../domain/media.dart';
import '../../domain/source_config.dart';
import 'local_source.dart';
import 'smb_source.dart';
import 'webdav_source.dart';

/// Builds a runtime [MediaSource] for one [SourceKind].
///
/// Every source type lives behind this small contract: the controller asks
/// the adapter to verify a draft before saving it, and [SourceService] asks
/// the adapter to open the saved source. Adding a new storage backend only
/// needs a new adapter in [sourceAdapters].
abstract class SourceAdapter {
  const SourceAdapter();

  SourceKind get kind;

  /// Whether a non-empty password is required (and changing the connection
  /// should force re-entering it). Local sources don't need one.
  bool get requiresSecret => false;

  Future<MediaSource> create(SourceConfig config, {String? secret});

  /// Opens the source and lists its root, surfacing auth/path errors before
  /// anything is persisted.
  Future<void> verify(SourceConfig config, {String? secret}) async {
    final source = await create(config, secret: secret);
    try {
      await source.list(config.rootPath);
    } finally {
      await source.dispose();
    }
  }
}

final Map<SourceKind, SourceAdapter> sourceAdapters = {
  SourceKind.webdav: const WebDavAdapter(),
  SourceKind.local: const LocalAdapter(),
  SourceKind.smb: const SmbAdapter(),
};

SourceAdapter? sourceAdapterFor(SourceKind kind) => sourceAdapters[kind];
