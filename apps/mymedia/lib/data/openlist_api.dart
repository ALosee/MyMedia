import 'package:dio/dio.dart';

import '../core/filename_parser.dart';
import '../core/ids.dart';
import '../domain/media.dart';

class OpenListException implements Exception {
  OpenListException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class SourceAuthException extends OpenListException {
  SourceAuthException(super.message, {super.statusCode});
}

class SourceLinkException extends OpenListException {
  SourceLinkException(super.message, {super.statusCode});
}

class OpenListEntry {
  const OpenListEntry({
    required this.name,
    required this.isDir,
    this.size,
    this.modified,
    this.sign,
    this.type,
  });

  final String name;
  final bool isDir;
  final int? size;
  final DateTime? modified;
  final String? sign;
  final int? type;

  factory OpenListEntry.fromJson(Map<String, dynamic> json) {
    return OpenListEntry(
      name: json['name']?.toString() ?? '',
      isDir: _asBool(json['is_dir']),
      size: _asInt(json['size']),
      modified: _asDate(json['modified']),
      sign: json['sign']?.toString(),
      type: _asInt(json['type']),
    );
  }

  String pathIn(String parent) {
    final normalized = parent.endsWith('/')
        ? parent.substring(0, parent.length - 1)
        : parent;
    if (normalized.isEmpty || normalized == '/') return '/$name';
    return '$normalized/$name';
  }

  MediaItem toMediaItem(String accountId, String parent) {
    final path = pathIn(parent);
    final type = isDir
        ? MediaType.folder
        : (isAudioPath(name) ? MediaType.audio : MediaType.unknown);
    return MediaItem(
      id: stableMediaId(accountId, path),
      accountId: accountId,
      path: path,
      name: name,
      type: type,
      size: size,
      mtime: modified,
    );
  }
}

class OpenListFileInfo {
  const OpenListFileInfo({required this.uri, this.size, this.expiresAt});

  final Uri uri;
  final int? size;
  final DateTime? expiresAt;
}

class OpenListApi {
  OpenListApi({required String baseUrl, String? token, Dio? dio})
    : baseUrl = normalizeBaseUrl(baseUrl),
      _dio = dio ?? Dio() {
    _dio.options
      ..baseUrl = this.baseUrl
      ..connectTimeout = const Duration(seconds: 15)
      ..receiveTimeout = const Duration(seconds: 40)
      ..contentType = Headers.jsonContentType
      ..headers['Accept'] = 'application/json';

    if (token != null && token.isNotEmpty) {
      this.token = token;
      _applyToken();
    }
  }

  final String baseUrl;
  final Dio _dio;
  String? token;
  bool _bearerFallback = false;

  String get authorizationValue {
    final value = token;
    if (value == null || value.isEmpty) return '';
    return _bearerFallback ? 'Bearer $value' : value;
  }

  static String normalizeBaseUrl(String input) {
    var value = input.trim();
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static Uri resolveUri(String baseUrl, String rawUrl) {
    final parsed = Uri.tryParse(rawUrl);
    if (parsed != null && parsed.hasScheme) return parsed;
    return Uri.parse(normalizeBaseUrl(baseUrl)).resolve(rawUrl);
  }

  void _applyToken() {
    _bearerFallback = false;
    _dio.options.headers['Authorization'] = token;
  }

  Future<Response<dynamic>> _postWithAuth(
    String path,
    Map<String, dynamic> data,
  ) async {
    try {
      return await _dio.post(path, data: data);
    } on DioException catch (error) {
      if ((error.response?.statusCode == 401 ||
              error.response?.statusCode == 403) &&
          !_bearerFallback &&
          token != null &&
          token!.isNotEmpty) {
        _bearerFallback = true;
        _dio.options.headers['Authorization'] = 'Bearer $token';
        return _dio.post(path, data: data);
      }
      rethrow;
    }
  }

  Future<String> login(String username, String password, {String? otp}) async {
    try {
      final response = await _dio.post(
        '/api/auth/login',
        data: {
          'username': username,
          'password': password,
          if (otp != null && otp.isNotEmpty) 'otp_code': otp,
        },
      );
      final body = _asMap(response.data);
      _ensureOk(body);
      final data = _asMap(body['data']);
      final value = data['token']?.toString();
      if (value == null || value.isEmpty) {
        throw SourceAuthException('登录失败：服务端没有返回 token');
      }
      token = value;
      _applyToken();
      return value;
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  Future<List<OpenListEntry>> list(String path) async {
    try {
      final response = await _postWithAuth('/api/fs/list', {
        'path': path,
        'password': '',
        'page': 1,
        'per_page': 0,
        'refresh': false,
      });
      final body = _asMap(response.data);
      _ensureOk(body);
      final data = _asMap(body['data']);
      final content = _asList(data['content']);
      return content
          .map((entry) => OpenListEntry.fromJson(_asMap(entry)))
          .toList();
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  Future<OpenListFileInfo> getFile(String path) async {
    try {
      final response = await _postWithAuth('/api/fs/get', {
        'path': path,
        'password': '',
      });
      final body = _asMap(response.data);
      _ensureOk(body);
      final data = _asMap(body['data']);
      final rawUrl = data['raw_url']?.toString() ?? '';
      if (rawUrl.isEmpty) {
        throw SourceLinkException('无法获取播放地址，请检查 OpenList 驱动配置');
      }
      return OpenListFileInfo(
        uri: resolveUri(baseUrl, rawUrl),
        size: _asInt(data['size']),
        expiresAt: DateTime.now().add(const Duration(minutes: 30)),
      );
    } on DioException catch (error) {
      throw _mapDioError(error);
    }
  }

  Future<String?> fetchText(Uri uri) async {
    final sameHost = uri.host == Uri.parse(baseUrl).host;
    final client = sameHost ? _dio : Dio();
    try {
      final response = await client.getUri<String>(
        uri,
        options: Options(responseType: ResponseType.plain),
      );
      final text = response.data;
      return text == null || text.trim().isEmpty ? null : text;
    } on DioException {
      return null;
    } finally {
      if (!sameHost) client.close(force: true);
    }
  }

  void close() => _dio.close(force: true);

  void _ensureOk(Map<String, dynamic> body) {
    final code = _asInt(body['code']);
    if (code == null || code == 200) return;
    final message = body['message']?.toString() ?? 'OpenList 请求失败';
    if (code == 401 || code == 403) {
      throw SourceAuthException(message, statusCode: code);
    }
    throw OpenListException(message, statusCode: code);
  }

  OpenListException _mapDioError(DioException error) {
    final status = error.response?.statusCode;
    final body = _asMap(error.response?.data);
    final message = body['message']?.toString() ?? error.message ?? '网络请求失败';
    if (status == 401 || status == 403) {
      return SourceAuthException(message, statusCode: status);
    }
    return OpenListException(message, statusCode: status);
  }
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<dynamic> _asList(Object? value) => value is List ? value : const [];

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

bool _asBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final normalized = value?.toString().toLowerCase();
  return normalized == 'true' || normalized == '1';
}

DateTime? _asDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final normalized = value.contains(' ') && !value.contains('T')
      ? value.replaceFirst(' ', 'T')
      : value;
  return DateTime.tryParse(normalized);
}
