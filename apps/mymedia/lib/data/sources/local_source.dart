import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/filename_parser.dart';
import '../../core/ids.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../source_exception.dart';
import 'source_adapter.dart';

/// Reads a directory on the local machine (or an external drive) as a media
/// source. Virtual paths (`/Album/song.flac`) are mapped under the configured
/// root directory so the rest of the app sees the same shape as a remote
/// source.
class LocalSource implements MediaSource {
  LocalSource({
    required this.accountId,
    required String rootDirectory,
    this.rootPath = '/',
  }) : rootDirectory = p.normalize(rootDirectory);

  final String accountId;
  final String rootDirectory;
  final String rootPath;

  @override
  String get id => accountId;

  @override
  SourceKind get kind => SourceKind.local;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    canSearch: true,
    directLinkExpires: false,
    maxConcurrentStreams: 4,
  );

  @override
  Future<List<MediaItem>> list(String path) async {
    final normalized = _normalizeVirtual(path);
    final absolute = _absoluteFor(normalized);
    final directory = Directory(absolute);
    if (!await directory.exists()) {
      throw SourceException('本地目录不存在：$absolute');
    }

    final items = <MediaItem>[];
    try {
      await for (final entity in directory.list(followLinks: false)) {
        final name = p.basename(entity.path);
        if (name.isEmpty) continue;

        FileStat stat;
        var isDirectory = false;
        var isFile = false;
        if (entity is Directory) {
          isDirectory = true;
          stat = await entity.stat();
        } else if (entity is File) {
          isFile = true;
          stat = await entity.stat();
        } else if (entity is Link) {
          // Follow file links so linked media works, but never follow
          // directory links to avoid symlink loops while scanning.
          final targetType = await FileSystemEntity.type(
            entity.path,
            followLinks: true,
          );
          if (targetType != FileSystemEntityType.file) continue;
          isFile = true;
          stat = await File(entity.path).stat();
        } else {
          continue;
        }

        if (isDirectory && stat.type != FileSystemEntityType.directory) {
          continue;
        }
        if (isFile && stat.type != FileSystemEntityType.file) continue;

        final childPath = normalized == '/' ? '/$name' : '$normalized/$name';
        final type = isDirectory
            ? MediaType.folder
            : isAudioPath(name)
            ? MediaType.audio
            : isVideoPath(name)
            ? MediaType.video
            : MediaType.unknown;
        items.add(
          MediaItem(
            id: stableMediaId(accountId, childPath),
            accountId: accountId,
            path: childPath,
            name: name,
            type: type,
            size: isFile ? stat.size : null,
            mtime: stat.modified,
          ),
        );
      }
    } on FileSystemException catch (error) {
      throw SourceException('无法读取目录 $absolute：${error.message}');
    }

    items.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  @override
  Future<StreamInfo> resolve(MediaItem item) async {
    final absolute = _absoluteFor(item.path);
    final file = File(absolute);
    if (!await file.exists()) {
      throw SourceException('本地文件不存在：$absolute');
    }
    return StreamInfo(uri: Uri.file(absolute), supportsRange: true);
  }

  @override
  Future<StreamInfo> refresh(MediaItem item) => resolve(item);

  @override
  Future<List<MediaItem>> search(String keyword, {String? path}) async {
    final query = keyword.toLowerCase();
    final results = <MediaItem>[];
    final queue = <String>[path ?? rootPath];
    var visited = 0;
    while (queue.isNotEmpty && visited < 2000) {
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
    final file = File(_absoluteFor(item.path));
    try {
      if (!await file.exists()) return null;
      final length = await file.length();
      if (length == 0 || length > 2 * 1024 * 1024) return null;
      final bytes = await file.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);
      final cleaned = text.startsWith('\uFEFF') ? text.substring(1) : text;
      return cleaned.trim().isEmpty ? null : cleaned;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {}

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

  /// Resolves a virtual path against the configured root directory,
  /// throwing when it escapes the root.
  String absolutePathFor(String virtualPath) => _absoluteFor(virtualPath);

  String _absoluteFor(String virtualPath) {
    final normalized = _normalizeVirtual(virtualPath);
    final parts = normalized.split('/').where((part) => part.isNotEmpty);
    final absolute = p.normalize(p.joinAll([rootDirectory, ...parts]));
    final root = p.normalize(rootDirectory);
    if (absolute != root && !p.isWithin(root, absolute)) {
      throw SourceException('路径超出媒体目录范围：$virtualPath');
    }
    return absolute;
  }
}

class LocalAdapter extends SourceAdapter {
  const LocalAdapter();

  @override
  SourceKind get kind => SourceKind.local;

  @override
  Future<void> verify(SourceConfig config, {String? secret}) async {
    final path = config.localPath.trim();
    if (path.isEmpty) {
      throw SourceException('本地目录路径为空，请重新配置');
    }
    final source = LocalSource(accountId: config.id, rootDirectory: path);
    final absolute = source.absolutePathFor(config.rootPath);
    if (!FileSystemEntity.isDirectorySync(absolute)) {
      throw SourceException('本地目录不存在或不是文件夹：$absolute');
    }
  }

  @override
  Future<MediaSource> create(SourceConfig config, {String? secret}) async {
    final path = config.localPath.trim();
    if (path.isEmpty) {
      throw SourceException('本地目录路径为空，请重新配置');
    }
    return LocalSource(
      accountId: config.id,
      rootDirectory: path,
      rootPath: config.rootPath,
    );
  }
}
