import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_smb2/dart_smb2.dart';

import '../../core/filename_parser.dart';
import '../../core/ids.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../source_exception.dart';
import 'source_adapter.dart';

class SmbEntry {
  const SmbEntry({
    required this.name,
    required this.isDirectory,
    this.size = 0,
    this.modified,
  });

  final String name;
  final bool isDirectory;
  final int size;
  final DateTime? modified;
}

/// A read handle over one SMB file. Opening keeps the server handle alive so
/// a streaming HTTP response can read chunk after chunk cheaply.
abstract class SmbFileReader {
  int get size;

  Future<Uint8List> read({required int offset, required int length});

  Future<void> close();
}

/// The subset of SMB operations the media source needs, kept abstract so the
/// bridge, listing and tests don't depend on a live server.
abstract class SmbSession {
  Future<List<SmbEntry>> listDirectory(String path);

  Future<SmbFileReader> openRead(String path);

  Future<void> disconnect();
}

class DartSmbSession implements SmbSession {
  DartSmbSession({
    required this.host,
    required this.share,
    this.user,
    this.password,
    this.domain,
    this.workers = 2,
    this.timeout = const Duration(seconds: 20),
  });

  final String host;
  final String share;
  final String? user;
  final String? password;
  final String? domain;
  final int workers;
  final Duration timeout;

  Future<Smb2Pool>? _pool;

  Future<Smb2Pool> _connect() {
    return _pool ??= () async {
      try {
        return await Smb2Pool.connect(
          host: host,
          share: share,
          user: user,
          password: password,
          domain: domain,
          workers: workers,
          timeout: timeout,
        );
      } catch (error) {
        _pool = null;
        throw _mapSmbError(error);
      }
    }();
  }

  @override
  Future<List<SmbEntry>> listDirectory(String path) async {
    final pool = await _connect();
    try {
      final entries = await pool.listDirectory(path);
      return [
        for (final entry in entries)
          if (entry.name.isNotEmpty &&
              entry.name != '.' &&
              entry.name != '..')
            SmbEntry(
              name: entry.name,
              isDirectory: entry.isDirectory,
              size: entry.size,
              modified: entry.stat.modified.toLocal(),
            ),
      ];
    } catch (error) {
      throw _mapSmbError(error);
    }
  }

  @override
  Future<SmbFileReader> openRead(String path) async {
    final pool = await _connect();
    try {
      final (handle, size) = await pool.openFileWithSize(path);
      return _DartSmbFileReader(pool, handle, size);
    } catch (error) {
      throw _mapSmbError(error);
    }
  }

  @override
  Future<void> disconnect() async {
    final pending = _pool;
    _pool = null;
    if (pending == null) return;
    try {
      final pool = await pending;
      await pool.disconnect();
    } catch (_) {
      // Best effort teardown.
    }
  }
}

class _DartSmbFileReader implements SmbFileReader {
  _DartSmbFileReader(this._pool, this._handle, this.size);

  final Smb2Pool _pool;
  final Smb2PoolHandle _handle;
  @override
  final int size;
  bool _closed = false;

  @override
  Future<Uint8List> read({required int offset, required int length}) async {
    if (_closed || length <= 0 || offset >= size) return Uint8List(0);
    try {
      return await _pool.readFromHandle(
        _handle,
        offset: offset,
        length: length,
      );
    } catch (error) {
      throw _mapSmbError(error);
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _pool.closeHandle(_handle);
    } catch (_) {
      // Closing is best effort; the handle is closed with the pool anyway.
    }
  }
}

SourceException _mapSmbError(Object error) {
  if (error is SourceException) return error;
  if (error is Smb2Exception) {
    final detail = error.message;
    return switch (error.type) {
      Smb2ErrorType.auth ||
      Smb2ErrorType.accessDenied => SourceAuthException(
        'SMB 登录被拒绝，请检查用户名、密码和域（$detail）',
      ),
      Smb2ErrorType.notFound => SourceException(
        '找不到 SMB 共享或路径，请检查共享名和目录（$detail）',
      ),
      Smb2ErrorType.timeout => SourceException(
        '连接 SMB 服务器超时，请检查地址和网络（$detail）',
      ),
      Smb2ErrorType.connection => SourceException(
        '无法连接到 SMB 服务器，请检查主机地址、网络和 445 端口（$detail）',
      ),
      Smb2ErrorType.notSupported => SourceException(
        'SMB 服务器不支持所需的能力或协议（$detail）',
      ),
      Smb2ErrorType.notADirectory => SourceException('路径不是文件夹（$detail）'),
      Smb2ErrorType.isADirectory => SourceException('目标是一个文件夹（$detail）'),
      Smb2ErrorType.inUse => SourceException('SMB 文件正被占用，请稍后重试（$detail）'),
      _ => SourceException('SMB 请求失败：$detail'),
    };
  }
  return SourceException('SMB 请求失败：$error');
}

/// Plays SMB files through a loopback HTTP server, because none of the
/// playback engines speak SMB directly. The bridge forwards byte ranges from
/// the open SMB handle, so seeking and streaming work like any HTTP source.
class SmbSource implements MediaSource {
  SmbSource({
    required this.accountId,
    required this.session,
    this.rootPath = '/',
  });

  final String accountId;
  final SmbSession session;
  final String rootPath;

  final Map<String, String> _paths = {};
  Future<HttpServer>? _server;
  bool _disposed = false;

  @override
  String get id => accountId;

  @override
  SourceKind get kind => SourceKind.smb;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    canSearch: true,
    directLinkExpires: false,
    maxConcurrentStreams: 2,
    needsProxyForPlayback: true,
  );

  @override
  Future<List<MediaItem>> list(String path) async {
    final normalized = _normalizeVirtual(path);
    final entries = await session.listDirectory(_toSharePath(normalized));
    final items = <MediaItem>[];
    for (final entry in entries) {
      if (entry.name.isEmpty ||
          entry.name == '.' ||
          entry.name == '..' ||
          entry.name.contains('/') ||
          entry.name.contains('\\')) {
        continue;
      }
      final childPath = normalized == '/' ? '/${entry.name}' : '$normalized/${entry.name}';
      final type = entry.isDirectory
          ? MediaType.folder
          : isAudioPath(entry.name)
          ? MediaType.audio
          : isVideoPath(entry.name)
          ? MediaType.video
          : MediaType.unknown;
      items.add(
        MediaItem(
          id: stableMediaId(accountId, childPath),
          accountId: accountId,
          path: childPath,
          name: entry.name,
          type: type,
          size: entry.isDirectory ? null : entry.size,
          mtime: entry.modified,
        ),
      );
    }
    items.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) async {
    final server = await _ensureServer();
    final virtualPath = _normalizeVirtual(item.path);
    _paths[item.id] = _toSharePath(virtualPath);
    final fileName = basenameOf(virtualPath);
    final uri = Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      pathSegments: ['stream', item.id, fileName],
    );
    return StreamInfo(uri: uri, supportsRange: true);
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    final query = keyword.toLowerCase();
    final results = <MediaItem>[];
    final queue = <String>[path ?? rootPath];
    var visited = 0;
    while (queue.isNotEmpty && visited < 1000) {
      if (results.length >= 200) break;
      final current = queue.removeAt(0);
      final entries = await list(current);
      visited++;
      for (final entry in entries) {
        if (entry.name.startsWith('.')) continue;
        if (entry.isFolder) {
          if (current.split('/').where((s) => s.isNotEmpty).length < 12) {
            queue.add(entry.path);
          }
          continue;
        }
        if (entry.type == MediaType.unknown) continue;
        if (entry.name.toLowerCase().contains(query)) {
          results.add(entry);
          if (results.length >= 200) break;
        }
      }
    }
    return results;
  }

  @override
  Future<String?> readText(MediaItem item) async {
    final virtualPath = _normalizeVirtual(item.path);
    SmbFileReader? reader;
    try {
      reader = await session.openRead(_toSharePath(virtualPath));
      if (reader.size == 0 || reader.size > 2 * 1024 * 1024) return null;
      final builder = BytesBuilder(copy: false);
      var offset = 0;
      while (offset < reader.size) {
        final chunk = await reader.read(
          offset: offset,
          length: math.min(256 * 1024, reader.size - offset),
        );
        if (chunk.isEmpty) break;
        builder.add(chunk);
        offset += chunk.length;
      }
      final text = utf8.decode(builder.takeBytes(), allowMalformed: true);
      final cleaned = text.startsWith('\uFEFF') ? text.substring(1) : text;
      return cleaned.trim().isEmpty ? null : cleaned;
    } catch (_) {
      return null;
    } finally {
      await reader?.close();
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final pending = _server;
    _server = null;
    if (pending != null) {
      try {
        final server = await pending;
        await server.close(force: true);
      } catch (_) {
        // Best effort teardown.
      }
    }
    _paths.clear();
    await session.disconnect();
  }

  Future<HttpServer> _ensureServer() {
    if (_disposed) {
      return Future.error(SourceException('媒体源已关闭，请重新打开'));
    }
    return _server ??= _startServer();
  }

  Future<HttpServer> _startServer() async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (error) {
      throw SourceException('无法启动本地 SMB 播放桥接：$error');
    }
    server.autoCompress = false;
    server.listen((request) {
      unawaited(_handle(request));
    });
    return server;
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    SmbFileReader? reader;
    try {
      final segments = request.uri.pathSegments;
      if (segments.length < 2 || segments[0] != 'stream') {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final id = segments[1];
      final fileName = segments.length > 2 ? segments[2] : '';
      final sharePath = _paths[id];
      if (sharePath == null) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await response.close();
        return;
      }

      reader = await session.openRead(sharePath);
      final total = reader.size;
      ({int start, int end})? range;
      var invalidRange = false;
      try {
        range = _resolveRange(request.headers.value(HttpHeaders.rangeHeader), total);
      } on RangeError {
        invalidRange = true;
      }
      if (invalidRange) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await response.close();
        return;
      }

      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(
        HttpHeaders.contentTypeHeader,
        _contentTypeFor(extensionOf(fileName)),
      );
      final start = range?.start ?? 0;
      final end = range?.end ?? (total - 1);
      final length = total == 0 ? 0 : end - start + 1;
      if (range != null) {
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$total',
        );
      } else {
        response.statusCode = HttpStatus.ok;
      }
      response.contentLength = length;
      if (request.method == 'HEAD' || length == 0) {
        await response.close();
        return;
      }

      var offset = start;
      while (offset <= end) {
        final want = math.min(512 * 1024, end - offset + 1);
        final chunk = await reader.read(offset: offset, length: want);
        if (chunk.isEmpty) break;
        response.add(chunk);
        offset += chunk.length;
        await response.flush();
      }
      await response.close();
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } catch (_) {
        // The player closed the connection while we were sending.
      }
    } finally {
      await reader?.close();
    }
  }

  String _normalizeVirtual(String input) {
    final parts = input
        .trim()
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty && part != '.')
        .toList();
    if (parts.any((part) => part == '..')) {
      throw SourceException('路径无效：$input');
    }
    return parts.isEmpty ? '/' : '/${parts.join('/')}';
  }

  String _toSharePath(String virtualPath) {
    final normalized = _normalizeVirtual(virtualPath);
    if (normalized == '/') return '';
    return normalized.substring(1);
  }
}

({int start, int end})? _resolveRange(String? header, int total) {
  if (header == null) return null;
  final value = header.trim();
  if (!value.toLowerCase().startsWith('bytes=')) return null;
  final spec = value.substring(6).split(',').first.trim();
  if (spec.isEmpty) return null;
  final dash = spec.indexOf('-');
  if (dash < 0) throw RangeError('invalid range');
  final startText = spec.substring(0, dash).trim();
  final endText = spec.substring(dash + 1).trim();
  if (total <= 0) throw RangeError('empty file');

  if (startText.isEmpty) {
    // Suffix range: last N bytes.
    final suffix = int.tryParse(endText);
    if (suffix == null || suffix <= 0) throw RangeError('invalid suffix');
    final start = math.max(0, total - suffix);
    return (start: start, end: total - 1);
  }

  final start = int.tryParse(startText);
  if (start == null || start < 0 || start >= total) {
    throw RangeError('range start out of bounds');
  }
  if (endText.isEmpty) {
    return (start: start, end: total - 1);
  }
  final parsedEnd = int.tryParse(endText);
  if (parsedEnd == null || parsedEnd < start) {
    throw RangeError('range end invalid');
  }
  return (start: start, end: math.min(parsedEnd, total - 1));
}

String _contentTypeFor(String extension) {
  return switch (extension) {
    'mp3' => 'audio/mpeg',
    'flac' => 'audio/flac',
    'm4a' => 'audio/mp4',
    'aac' => 'audio/aac',
    'ogg' || 'opus' => 'audio/ogg',
    'wav' => 'audio/wav',
    'ape' => 'audio/ape',
    'wma' => 'audio/x-ms-wma',
    'aif' || 'aiff' => 'audio/aiff',
    'mp4' || 'm4v' => 'video/mp4',
    'mkv' => 'video/x-matroska',
    'webm' => 'video/webm',
    'mov' => 'video/quicktime',
    'avi' => 'video/x-msvideo',
    'ts' || 'm2ts' || 'mts' => 'video/mp2t',
    'wmv' => 'video/x-ms-wmv',
    'flv' => 'video/x-flv',
    'mpg' || 'mpeg' => 'video/mpeg',
    'lrc' || 'txt' => 'text/plain; charset=utf-8',
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    _ => 'application/octet-stream',
  };
}

class SmbAdapter extends SourceAdapter {
  const SmbAdapter();

  @override
  SourceKind get kind => SourceKind.smb;

  @override
  Future<MediaSource> create(SourceConfig config, {String? secret}) async {
    final host = (config.baseUrl ?? '').trim();
    if (host.isEmpty) {
      throw SourceException('SMB 主机地址为空，请重新配置');
    }
    final share = config.share.trim();
    if (share.isEmpty) {
      throw SourceException('SMB 共享名为空，请重新配置');
    }
    final username = config.username?.trim() ?? '';
    final hasUser = username.isNotEmpty;
    final session = DartSmbSession(
      host: host,
      share: share,
      user: hasUser ? username : null,
      password: hasUser ? (secret ?? '') : null,
      domain: config.smbDomain.trim().isEmpty ? null : config.smbDomain.trim(),
    );
    return SmbSource(
      accountId: config.id,
      session: session,
      rootPath: config.rootPath,
    );
  }
}

/// Lists the disk shares of an SMB host for the editor's share picker.
Future<List<String>> discoverSmbShares({
  required String host,
  String? username,
  String? password,
  String? domain,
}) async {
  final normalizedHost = host.trim();
  if (normalizedHost.isEmpty) {
    throw SourceException('请先填写主机地址');
  }
  final user = username?.trim() ?? '';
  try {
    final shares = await Smb2Pool.listSharesOn(
      host: normalizedHost,
      user: user.isEmpty ? null : user,
      password: user.isEmpty ? null : (password ?? ''),
      domain: (domain == null || domain.trim().isEmpty) ? null : domain.trim(),
      timeout: const Duration(seconds: 15),
    );
    final names = shares
        .where((share) => share.isDisk && !share.isHidden)
        .map((share) => share.name)
        .toSet()
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  } catch (error) {
    throw _mapSmbError(error);
  }
}
