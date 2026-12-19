import 'package:material_ui/material_ui.dart';

import '../../domain/media.dart';
import '../../domain/source_config.dart';
import '../../ui/theme.dart';

/// Presentation metadata for each source kind. Kept out of the domain so
/// `domain/` stays free of Flutter imports.
extension SourceKindUi on SourceKind {
  String get displayName => switch (this) {
    SourceKind.webdav => 'WebDAV',
    SourceKind.smb => 'SMB',
    SourceKind.local => '本地目录',
    SourceKind.demo => '内置演示',
  };

  String get shortName => switch (this) {
    SourceKind.webdav => 'WebDAV',
    SourceKind.smb => 'SMB',
    SourceKind.local => '本地',
    SourceKind.demo => '内置',
  };

  String get defaultLabel => switch (this) {
    SourceKind.webdav => '我的 WebDAV',
    SourceKind.smb => 'NAS 共享',
    SourceKind.local => '本地媒体',
    SourceKind.demo => '演示媒体',
  };

  IconData get icon => switch (this) {
    SourceKind.webdav => Icons.cloud_outlined,
    SourceKind.smb => Icons.lan_outlined,
    SourceKind.local => Icons.folder_outlined,
    SourceKind.demo => Icons.auto_awesome_rounded,
  };

  Color accentColor(AppColors colors) => switch (this) {
    SourceKind.webdav => colors.accent,
    SourceKind.smb => const Color(0xFF3B82F6),
    SourceKind.local => colors.success,
    SourceKind.demo => colors.muted,
  };
}

extension SourceCategoryUi on SourceCategory {
  String get title => switch (this) {
    SourceCategory.network => '网络存储',
    SourceCategory.local => '本地存储',
    SourceCategory.builtin => '内置',
  };

  String get subtitle => switch (this) {
    SourceCategory.network => 'WebDAV · SMB',
    SourceCategory.local => '本机磁盘目录',
    SourceCategory.builtin => '随应用提供',
  };

  IconData get icon => switch (this) {
    SourceCategory.network => Icons.cloud_queue_rounded,
    SourceCategory.local => Icons.storage_rounded,
    SourceCategory.builtin => Icons.auto_awesome_rounded,
  };
}

const _categoryOrder = [
  SourceCategory.network,
  SourceCategory.local,
  SourceCategory.builtin,
];

List<SourceCategory> get sourceCategoryOrder => _categoryOrder;

String sourceKindSubtitle(SourceConfig source) {
  switch (source.kind) {
    case SourceKind.demo:
      return '内置演示 · 无需账号';
    case SourceKind.webdav:
      final user = source.username;
      return user == null || user.isEmpty ? 'WebDAV · 匿名访问' : 'WebDAV · $user';
    case SourceKind.smb:
      final user = source.username;
      return user == null || user.isEmpty ? 'SMB · 访客' : 'SMB · $user';
    case SourceKind.local:
      return '本地目录 · 直接读取';
  }
}

String sourceLocationLabel(SourceConfig source) {
  switch (source.kind) {
    case SourceKind.demo:
      return '内置演示数据';
    case SourceKind.webdav:
      return source.baseUrl ?? '未配置地址';
    case SourceKind.smb:
      final host = source.baseUrl ?? '';
      final share = source.share;
      if (host.isEmpty) return '未配置主机';
      return share.isEmpty ? 'smb://$host' : 'smb://$host/$share';
    case SourceKind.local:
      return source.localPath.isEmpty ? '未选择目录' : source.localPath;
  }
}
