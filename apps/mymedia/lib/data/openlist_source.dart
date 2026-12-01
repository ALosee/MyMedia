import '../domain/media.dart';
import 'openlist_api.dart';
import 'resolver_cache.dart';

class OpenListSource implements MediaSource {
  OpenListSource({
    required this.accountId,
    required String baseUrl,
    required String token,
    this.rootPath = '/',
    OpenListApi? api,
  }) : _api = api ?? OpenListApi(baseUrl: baseUrl, token: token);

  final String accountId;
  final String rootPath;
  final OpenListApi _api;
  final ResolverCache _cache = ResolverCache();

  @override
  String get id => accountId;

  @override
  SourceKind get kind => SourceKind.openList;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    canSearch: false,
    directLinkExpires: true,
    maxConcurrentStreams: 2,
  );

  @override
  Future<List<MediaItem>> list(String path) async {
    final entries = await _api.list(path);
    return entries.map((entry) => entry.toMediaItem(accountId, path)).toList();
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) {
    return _cache.get(item.id, () async {
      final info = await _api.getFile(item.path);
      final headers = <String, String>{};
      final baseHost = Uri.tryParse(_api.baseUrl)?.host;
      if (baseHost != null && info.uri.host == baseHost) {
        final auth = _api.authorizationValue;
        if (auth.isNotEmpty) headers['Authorization'] = auth;
      }
      return StreamInfo(
        uri: info.uri,
        headers: headers,
        expiresAt: info.expiresAt,
        supportsRange: true,
      );
    });
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) {
    _cache.invalidate(item.id);
    return resolve(item);
  }

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    final items = await list(path ?? rootPath);
    final query = keyword.toLowerCase();
    return items
        .where((item) => item.name.toLowerCase().contains(query))
        .toList();
  }

  @override
  Future<String?> readText(MediaItem item) async {
    final stream = await resolve(item);
    return _api.fetchText(stream.uri);
  }

  @override
  Future<void> dispose() async {
    _cache.clear();
    _api.close();
  }
}
