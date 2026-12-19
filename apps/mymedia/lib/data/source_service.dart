import '../domain/media.dart';
import 'app_database.dart';
import 'demo_data.dart';
import 'demo_source.dart';
import 'secure_token_store.dart';
import 'source_exception.dart';
import 'sources/source_adapter.dart';

class SourceService {
  SourceService(this._db, this._secrets);

  final AppDatabase _db;
  final SecureTokenStore _secrets;
  final Map<String, MediaSource> _cache = {};

  Future<MediaSource> sourceFor(String accountId) async {
    final cached = _cache[accountId];
    if (cached != null) return cached;

    if (accountId == DemoData.sourceId) {
      final source = DemoSource();
      _cache[accountId] = source;
      return source;
    }

    final row = await _db.getSource(accountId);
    if (row == null) {
      throw SourceException('媒体源不存在，请重新添加');
    }

    final config = row.toDomain();
    final adapter = sourceAdapterFor(config.kind);
    if (adapter == null) {
      throw SourceException('暂不支持的媒体源类型：${row.kind}');
    }

    String? secret;
    if (config.kind == SourceKind.webdav || config.kind == SourceKind.smb) {
      secret = await _secrets.readSecret(accountId);
    }
    final source = await adapter.create(config, secret: secret);
    _cache[accountId] = source;
    return source;
  }

  Future<void> evict(String accountId) async {
    final source = _cache.remove(accountId);
    await source?.dispose();
  }

  Future<void> dispose() async {
    for (final source in _cache.values) {
      await source.dispose();
    }
    _cache.clear();
  }
}
