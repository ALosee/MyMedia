import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../source_exception.dart';
import 'source_adapter.dart';
import 'webdav_client.dart';

class WebDavSource implements MediaSource {
  WebDavSource({
    required this.accountId,
    required this.client,
    this.rootPath = '/',
  });

  final String accountId;
  final String rootPath;
  final WebDavClient client;

  @override
  String get id => accountId;

  @override
  SourceKind get kind => SourceKind.webdav;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    canSearch: false,
    directLinkExpires: false,
    maxConcurrentStreams: 2,
  );

  @override
  Future<List<MediaItem>> list(String path) async {
    final entries = await client.list(path);
    return entries.map((entry) => entry.toMediaItem(accountId)).toList();
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) async {
    return StreamInfo(
      uri: client.uriFor(item.path),
      headers: Map.unmodifiable(client.authHeaders),
      supportsRange: true,
    );
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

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
    return client.fetchText(client.uriFor(item.path));
  }

  @override
  Future<void> dispose() async {
    client.close();
  }
}

class WebDavAdapter extends SourceAdapter {
  const WebDavAdapter();

  @override
  SourceKind get kind => SourceKind.webdav;

  @override
  bool get requiresSecret => true;

  @override
  Future<MediaSource> create(SourceConfig config, {String? secret}) async {
    final baseUrl = config.baseUrl?.trim() ?? '';
    if (baseUrl.isEmpty) {
      throw SourceException('WebDAV 地址为空，请重新配置');
    }
    final username = config.username?.trim() ?? '';
    final password = secret ?? '';
    if (username.isNotEmpty && password.isEmpty) {
      throw SourceAuthException('没有保存 WebDAV 密码，请重新编辑并保存该媒体源');
    }
    final client = WebDavClient(
      baseUrl: baseUrl,
      username: username,
      password: password,
      insecureTls: config.insecureTls,
    );
    return WebDavSource(
      accountId: config.id,
      client: client,
      rootPath: config.rootPath,
    );
  }
}
