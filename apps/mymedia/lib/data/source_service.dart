import '../domain/media.dart';
import 'app_database.dart';
import 'demo_data.dart';
import 'demo_source.dart';
import 'demo_video_data.dart';
import 'demo_video_source.dart';
import 'openlist_api.dart';
import 'openlist_source.dart';
import 'secure_token_store.dart';

class SourceService {
  SourceService(this._db, this._tokens);

  final AppDatabase _db;
  final SecureTokenStore _tokens;
  final Map<String, MediaSource> _cache = {};

  Future<MediaSource> sourceFor(String accountId) async {
    final cached = _cache[accountId];
    if (cached != null) return cached;

    if (accountId == DemoData.sourceId) {
      final source = DemoSource();
      _cache[accountId] = source;
      return source;
    }

    if (accountId == DemoVideoData.sourceId) {
      final source = DemoVideoSource();
      _cache[accountId] = source;
      return source;
    }

    final row = await _db.getSource(accountId);
    if (row == null) {
      throw OpenListException('媒体源不存在，请重新添加');
    }

    switch (row.kind) {
      case 'openList':
        final baseUrl = row.baseUrl;
        if (baseUrl == null || baseUrl.isEmpty) {
          throw OpenListException('OpenList 地址为空，请重新配置');
        }
        final token = await _tokens.readToken(accountId);
        if (token == null || token.isEmpty) {
          throw SourceAuthException('登录已失效，请重新添加 OpenList 源');
        }
        final source = OpenListSource(
          accountId: accountId,
          baseUrl: baseUrl,
          token: token,
          rootPath: row.rootPath,
        );
        _cache[accountId] = source;
        return source;
      default:
        throw OpenListException('暂不支持的媒体源类型：${row.kind}');
    }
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
