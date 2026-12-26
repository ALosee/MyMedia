import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:xml/xml.dart';

import '../../core/filename_parser.dart';
import '../../core/ids.dart';
import '../../core/text_decoder.dart';
import '../../domain/media.dart';
import '../source_exception.dart';

const _propfindBody = '''<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:">
  <d:prop>
    <d:resourcetype/>
    <d:getcontentlength/>
    <d:getlastmodified/>
    <d:getcontenttype/>
    <d:displayname/>
  </d:prop>
</d:propfind>''';

class WebDavEntry {
  const WebDavEntry({
    required this.name,
    required this.path,
    required this.isDir,
    this.size,
    this.modified,
    this.mimeType,
  });

  final String name;
  final String path;
  final bool isDir;
  final int? size;
  final DateTime? modified;
  final String? mimeType;

  MediaItem toMediaItem(String accountId) {
    final type = isDir
        ? MediaType.folder
        : isAudioPath(name)
        ? MediaType.audio
        : isVideoPath(name)
        ? MediaType.video
        : MediaType.unknown;
    return MediaItem(
      id: stableMediaId(accountId, path),
      accountId: accountId,
      path: path,
      name: name,
      type: type,
      size: size,
      mtime: modified,
      mimeType: mimeType,
    );
  }
}

/// A small WebDAV client covering what a media library needs: PROPFIND for
/// directory listings and authenticated GETs for sidecar text.
class WebDavClient {
  WebDavClient({
    required String baseUrl,
    String? username,
    String? password,
    Dio? dio,
    bool insecureTls = false,
  }) : baseUrl = normalizeBaseUrl(baseUrl),
       _dio = dio ?? _createDio(insecureTls: insecureTls),
       _ownsDio = dio == null {
    final user = username?.trim() ?? '';
    if (user.isNotEmpty) {
      final credentials = base64Encode(utf8.encode('$user:${password ?? ''}'));
      authHeaders = {'Authorization': 'Basic $credentials'};
    }
    _dio.options
      ..connectTimeout = const Duration(seconds: 15)
      ..sendTimeout = const Duration(seconds: 20)
      ..receiveTimeout = const Duration(seconds: 40)
      ..followRedirects = false;
    _dio.options.headers.addAll({
      'Accept': 'application/xml, text/xml, */*',
      ...authHeaders,
    });
  }

  final String baseUrl;
  final Dio _dio;
  final bool _ownsDio;
  Map<String, String> authHeaders = const {};

  static Dio _createDio({required bool insecureTls}) {
    final dio = Dio();
    if (insecureTls) {
      (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
        return HttpClient()
          ..badCertificateCallback = (certificate, host, port) => true;
      };
    }
    return dio;
  }

  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (value.isEmpty) return value;
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// Public URL of a virtual path (`/` is the WebDAV base URL itself). For
  /// directories [directory] adds the trailing slash servers expect in
  /// PROPFIND requests.
  Uri uriFor(String path, {bool directory = false}) {
    final base = Uri.parse(baseUrl);
    final baseSegments = base.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final pathSegments = path
        .replaceAll('\\', '/')
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.')
        .toList();
    final segments = [...baseSegments, ...pathSegments];
    if (directory && segments.isNotEmpty) {
      segments.add('');
    }
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      pathSegments: segments,
    );
  }

  Future<List<WebDavEntry>> list(String path) async {
    final normalized = _normalizeVirtualPath(path);
    final result = await _propfind(uriFor(normalized, directory: true));
    // After a redirect (usually adding a trailing slash), the collection's
    // own href follows the final URL, not the one we asked for.
    final baseSegments = Uri.parse(baseUrl)
        .pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final finalSegments = result.uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final relative = finalSegments.length >= baseSegments.length
        ? finalSegments.sublist(baseSegments.length)
        : finalSegments;
    final requestedPath = relative.isEmpty ? '/' : '/${relative.join('/')}';
    return _parseMultistatus(
      result.response.data ?? '',
      requestedPath: requestedPath,
    );
  }

  Future<({Response<String> response, Uri uri})> _propfind(
    Uri uri, {
    int redirects = 0,
  }) async {
    Response<String> response;
    try {
      response = await _dio.request<String>(
        uri.toString(),
        data: _propfindBody,
        options: Options(
          method: 'PROPFIND',
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            'Depth': '1',
            'Content-Type': 'application/xml; charset=utf-8',
            ...authHeaders,
          },
        ),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }

    if (_isRedirect(response.statusCode)) {
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location != null && location.isNotEmpty) {
        final target = uri.resolve(location);
        if (target == uri || redirects >= 4) {
          throw SourceException(
            'WebDAV 服务器重定向异常（HTTP ${response.statusCode}），请检查地址和路径前缀',
            statusCode: response.statusCode,
          );
        }
        return _propfind(target, redirects: redirects + 1);
      }
      throw SourceException(
        'WebDAV 服务器返回了重定向（HTTP ${response.statusCode}），但缺少目标地址',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode == 207 || response.statusCode == 200) {
      return (response: response, uri: uri);
    }
    throw _httpError(response.statusCode, response.data);
  }

  Future<String?> fetchText(Uri uri) async {
    try {
      // Read raw bytes: a `.lrc` sidecar may be UTF-8, UTF-16 or GBK, and
      // letting Dio decode it as UTF-8 would turn GBK lines into garbage.
      final response = await _dio.getUri<List<int>>(
        uri,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          validateStatus: (status) => status != null && status < 400,
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) return null;
      final text = decodeTextBytes(bytes);
      return text.trim().isEmpty ? null : text;
    } on DioException {
      return null;
    }
  }

  void close() {
    if (_ownsDio) {
      _dio.close(force: true);
    }
  }

  List<WebDavEntry> _parseMultistatus(
    String body, {
    required String requestedPath,
  }) {
    final trimmed = body.trimLeft();
    if (trimmed.isEmpty) {
      throw SourceException('WebDAV 服务器返回了空响应，请确认这是 WebDAV 地址');
    }
    if (trimmed.startsWith('<') &&
        (trimmed.toLowerCase().startsWith('<!doctype html') ||
            trimmed.toLowerCase().startsWith('<html'))) {
      throw SourceException('返回的是 HTML 网页，可能不是 WebDAV 地址或路径前缀不正确');
    }

    final XmlDocument document;
    try {
      document = XmlDocument.parse(body);
    } on XmlException catch (error) {
      throw SourceException('无法解析 WebDAV 响应：$error');
    }

    final base = Uri.parse(baseUrl);
    final requestedSegments = _segmentsOf(requestedPath);
    final entries = <WebDavEntry>[];

    for (final response in _elementsByLocal(document.rootElement, 'response')) {
      XmlElement? hrefElement;
      XmlElement? prop;
      for (final child in response.childElements) {
        switch (child.name.local) {
          case 'href':
            hrefElement = child;
          case 'propstat':
            final status = _firstChildText(child, 'status') ?? '';
            if (status.contains(' 200 ') || status.isEmpty) {
              prop ??= _firstElement(child, 'prop');
            }
          case 'prop':
            prop ??= child;
        }
      }
      final href = hrefElement?.innerText.trim() ?? '';
      if (href.isEmpty) continue;

      final segments = _relativeHrefSegments(href, base);
      if (segments == null) continue;
      if (_sameSegments(segments, requestedSegments)) {
        // The collection itself, not one of its children.
        continue;
      }
      if (segments.isEmpty) continue;

      final path = '/${segments.join('/')}';
      final name = segments.last;
      if (name.isEmpty) continue;

      final props = prop ?? response;
      final resourceType = _firstElement(props, 'resourcetype');
      final isDir =
          resourceType != null &&
          _elementsByLocal(resourceType, 'collection').isNotEmpty;
      final sizeText = _firstChildText(props, 'getcontentlength')?.trim();
      final size = isDir ? null : int.tryParse(sizeText ?? '');
      final modifiedText = _firstChildText(props, 'getlastmodified')?.trim();
      final modified = _parseHttpDate(modifiedText);
      final mime = _firstChildText(props, 'getcontenttype')?.trim();

      entries.add(
        WebDavEntry(
          name: name,
          path: path,
          isDir: isDir,
          size: size,
          modified: modified,
          mimeType: mime == null || mime.isEmpty ? null : mime,
        ),
      );
    }

    entries.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  /// Turns an href (absolute URL or absolute/relative path) into the path
  /// segments relative to the WebDAV base URL. Returns null when the href is
  /// outside the base URL.
  List<String>? _relativeHrefSegments(String href, Uri base) {
    Uri? parsed = Uri.tryParse(href);
    if (parsed == null) {
      try {
        parsed = Uri.parse(Uri.encodeFull(href));
      } on FormatException {
        return null;
      }
    }
    if (parsed.scheme.isNotEmpty && parsed.host.isNotEmpty) {
      if (parsed.host.toLowerCase() != base.host.toLowerCase()) return null;
    }
    final segments = parsed.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    final baseSegments = base.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (baseSegments.isEmpty) return segments;
    final isRelativePath =
        parsed.scheme.isEmpty &&
        parsed.host.isEmpty &&
        !href.trimLeft().startsWith('/');
    if (isRelativePath) return segments;
    if (segments.length < baseSegments.length) return null;
    for (var i = 0; i < baseSegments.length; i++) {
      if (segments[i] != baseSegments[i]) return null;
    }
    return segments.sublist(baseSegments.length);
  }

  SourceException _httpError(int? status, String? body) {
    final detail = _bodySummary(body);
    final suffix = detail == null ? '' : '：$detail';
    final code = status ?? 0;
    final message = switch (code) {
      401 || 403 => '登录被拒绝（HTTP $code）$suffix，请检查用户名和密码',
      404 =>
        '找不到 WebDAV 路径（HTTP 404）$suffix，请检查服务器地址、端口和路径前缀（例如 /dav）',
      405 =>
        '服务器不支持 WebDAV 的 PROPFIND 请求（HTTP 405）$suffix，请确认填写的地址是 WebDAV 入口',
      >= 500 => 'WebDAV 服务器错误（HTTP $code）$suffix',
      _ => 'WebDAV 请求失败（HTTP $code）$suffix',
    };
    if (code == 401 || code == 403) {
      return SourceAuthException(message, statusCode: status);
    }
    return SourceException(message, statusCode: status);
  }

  SourceException _mapDioError(DioException error) {
    final status = error.response?.statusCode;
    if (status != null) {
      return _httpError(status, error.response?.data?.toString());
    }
    final message = switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '连接 WebDAV 超时，请检查地址和网络',
      DioExceptionType.badCertificate => 'HTTPS 证书不受信任，可开启“忽略证书错误”后重试',
      DioExceptionType.connectionError => '无法连接 WebDAV 服务器，请检查地址、端口和网络',
      _ => error.message ?? '网络请求失败',
    };
    return SourceException(message);
  }

  String? _bodySummary(String? body) {
    if (body == null) return null;
    final text = body.trim();
    if (text.isEmpty) return null;
    if (text.startsWith('<')) {
      final title = RegExp(
        r'<title[^>]*>(.*?)</title>',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(text)?.group(1);
      if (title != null && title.trim().isNotEmpty) {
        return _clip(title.replaceAll(RegExp(r'\s+'), ' ').trim());
      }
      return null;
    }
    return _clip(text.replaceAll(RegExp(r'\s+'), ' '));
  }

  String _clip(String text, {int max = 140}) {
    return text.length <= max ? text : '${text.substring(0, max)}…';
  }

  static bool _isRedirect(int? status) =>
      status == 301 || status == 302 || status == 303 || status == 307 || status == 308;

  static String _normalizeVirtualPath(String path) {
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty && part != '.')
        .toList();
    return parts.isEmpty ? '/' : '/${parts.join('/')}';
  }

  static List<String> _segmentsOf(String path) =>
      path.split('/').where((segment) => segment.isNotEmpty).toList();

  static bool _sameSegments(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static DateTime? _parseHttpDate(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      return HttpDate.parse(value).toLocal();
    } on HttpException {
      return DateTime.tryParse(value);
    } on FormatException {
      return DateTime.tryParse(value);
    }
  }

  static Iterable<XmlElement> _elementsByLocal(XmlElement root, String local) {
    return root.descendants
        .whereType<XmlElement>()
        .where((element) => element.name.local == local);
  }

  static XmlElement? _firstElement(XmlElement root, String local) {
    for (final element in root.descendants.whereType<XmlElement>()) {
      if (element.name.local == local) return element;
    }
    return null;
  }

  static String? _firstChildText(XmlElement root, String local) {
    final element = _firstElement(root, local);
    return element?.innerText;
  }
}

/// The pieces of a WebDAV address the form edits separately.
///
/// Standard ports are omitted from the canonical URL: leaving the port empty
/// means 80 for http and 443 for https.
class WebDavAddress {
  const WebDavAddress({
    required this.scheme,
    required this.host,
    this.port,
    this.path = '',
  });

  const WebDavAddress.empty()
    : scheme = httpScheme,
      host = '',
      port = null,
      path = '';

  static const httpScheme = 'http';
  static const httpsScheme = 'https';

  final String scheme;
  final String host;
  final int? port;

  /// Path prefix such as `/dav`; empty when the WebDAV root is at `/`.
  final String path;

  factory WebDavAddress.fromBaseUrl(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return const WebDavAddress.empty();
    final uri = Uri.tryParse(WebDavClient.normalizeBaseUrl(value));
    if (uri == null || uri.host.isEmpty) {
      return WebDavAddress(scheme: httpScheme, host: value);
    }
    final scheme = uri.scheme == httpsScheme ? httpsScheme : httpScheme;
    final explicitPort = uri.hasPort ? uri.port : null;
    final defaultPort = scheme == httpsScheme ? 443 : 80;
    return WebDavAddress(
      scheme: scheme,
      host: uri.host,
      port: explicitPort == null || explicitPort == defaultPort
          ? null
          : explicitPort,
      path: normalizePath(uri.path),
    );
  }

  factory WebDavAddress.fromFields({
    required String scheme,
    required String host,
    String? port,
    String? path,
  }) {
    final normalizedScheme = scheme == httpsScheme ? httpsScheme : httpScheme;
    final typedPort = int.tryParse((port ?? '').trim());
    final defaultPort = normalizedScheme == httpsScheme ? 443 : 80;
    return WebDavAddress(
      scheme: normalizedScheme,
      host: host.trim(),
      port: typedPort == null || typedPort == defaultPort ? null : typedPort,
      path: normalizePath(path ?? ''),
    );
  }

  String get portText => port?.toString() ?? '';

  String get defaultPortText => scheme == httpsScheme ? '443' : '80';

  String get pathText => path.isEmpty ? '/' : path;

  bool sameEndpoint(WebDavAddress other) {
    return scheme == other.scheme &&
        host.toLowerCase() == other.host.toLowerCase() &&
        port == other.port &&
        path == other.path;
  }

  String toBaseUrl() {
    final cleanHost = host.trim();
    if (cleanHost.isEmpty) return '';
    final segments = path.split('/').where((part) => part.isNotEmpty).toList();
    final uri = Uri(
      scheme: scheme,
      host: cleanHost,
      port: port,
      pathSegments: segments,
    );
    return WebDavClient.normalizeBaseUrl(uri.toString());
  }

  /// Canonical path prefix: `/` becomes empty, trailing slashes are dropped.
  static String normalizePath(String raw) {
    var value = raw.trim().replaceAll('\\', '/');
    if (value.isEmpty) return '';
    if (!value.startsWith('/')) value = '/$value';
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value == '/' ? '' : value;
  }
}
