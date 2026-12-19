import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/ids.dart';
import '../../data/app_database.dart';
import '../../data/source_exception.dart';
import '../../data/sources/smb_source.dart' show discoverSmbShares;
import '../../data/sources/source_adapter.dart';
import '../../data/sources/webdav_client.dart';
import '../../domain/media.dart';
import '../../domain/source_config.dart';

final sourceControllerProvider =
    AsyncNotifierProvider<SourceController, List<SourceConfig>>(
      SourceController.new,
    );

class SourceController extends AsyncNotifier<List<SourceConfig>> {
  @override
  Future<List<SourceConfig>> build() => _load();

  Future<List<SourceConfig>> _load() async {
    final rows = await ref.read(databaseProvider).getSources();
    return rows.map((row) => row.toDomain()).toList();
  }

  SourceAdapter _adapter(SourceKind kind) {
    final adapter = sourceAdapterFor(kind);
    if (adapter == null) {
      throw SourceException('暂不支持的媒体源类型：${kind.name}');
    }
    return adapter;
  }

  Future<void> add(SourceDraft draft) async {
    final adapter = _adapter(draft.kind);
    final id = newLocalId(draft.kind.storageKey);
    final config = _configFromDraft(draft, id);
    final secret = draft.secret ?? '';
    if (adapter.requiresSecret && secret.isEmpty) {
      throw SourceAuthException('请输入密码');
    }

    await adapter.verify(config, secret: secret.isEmpty ? null : secret);

    final database = ref.read(databaseProvider);
    final secrets = ref.read(secureTokenStoreProvider);
    var savedSecret = false;
    try {
      // Write the secret first. If it fails, no orphan source is left behind.
      if (secret.isNotEmpty) {
        await secrets.saveSecret(id, secret);
        savedSecret = true;
      }
      await database.upsertSource(
        SourcesCompanion.insert(
          id: id,
          kind: config.kind.storageKey,
          label: config.label,
          baseUrl: Value(config.baseUrl),
          username: Value(config.username),
          rootPath: Value(config.rootPath),
          videoRootPath: Value(config.videoRootPath),
          configJson: Value(encodeSourceOptions(config.options)),
          lastConnectedAt: Value(DateTime.now()),
        ),
      );
      state = AsyncData(await _load());
    } catch (error) {
      if (savedSecret) await secrets.deleteSecret(id);
      await database.deleteSource(id);
      rethrow;
    }
  }

  Future<void> updateSource(String id, SourceDraft draft) async {
    final database = ref.read(databaseProvider);
    final row = await database.getSource(id);
    if (row == null) {
      throw SourceException('媒体源不存在，请重新添加');
    }
    final existing = row.toDomain();
    if (existing.kind != draft.kind) {
      throw SourceException('不能修改媒体源类型，请移除后重新添加');
    }
    final adapter = _adapter(existing.kind);
    final secrets = ref.read(secureTokenStoreProvider);
    final oldSecret = await secrets.readSecret(id);
    final config = _configFromDraft(draft, id);
    final connectionChanged = !existing.sameConnection(config);
    final enteredSecret = draft.secret ?? '';

    if (adapter.requiresSecret && connectionChanged && enteredSecret.isEmpty) {
      throw SourceAuthException('修改连接地址或用户名后需要重新输入密码');
    }
    final effectiveSecret = enteredSecret.isNotEmpty
        ? enteredSecret
        : oldSecret;
    await adapter.verify(config, secret: effectiveSecret);

    final shouldSaveSecret =
        enteredSecret.isNotEmpty && enteredSecret != (oldSecret ?? '');
    var savedNewSecret = false;
    try {
      if (shouldSaveSecret) {
        await secrets.saveSecret(id, enteredSecret);
        savedNewSecret = true;
      }
      await database.updateSourceConnection(
        id: id,
        label: config.label,
        baseUrl: config.baseUrl,
        username: config.username,
        rootPath: config.rootPath,
        videoRootPath: config.videoRootPath,
        configJson: encodeSourceOptions(config.options),
        lastConnectedAt: DateTime.now(),
      );
    } catch (error) {
      if (savedNewSecret) {
        try {
          if (oldSecret == null) {
            await secrets.deleteSecret(id);
          } else {
            await secrets.saveSecret(id, oldSecret);
          }
        } catch (_) {
          // Best effort rollback; the original error matters more.
        }
      }
      rethrow;
    }
    await ref.read(sourceServiceProvider).evict(id);
    state = AsyncData(await _load());
  }

  Future<void> remove(String id) async {
    await ref.read(databaseProvider).deleteSource(id);
    await ref.read(databaseProvider).deleteTracksForAccount(id);
    await ref.read(databaseProvider).deleteVideosForAccount(id);
    await ref.read(databaseProvider).deleteVideoProgressForAccount(id);
    await ref.read(secureTokenStoreProvider).deleteSecret(id);
    await ref.read(sourceServiceProvider).evict(id);
    state = AsyncData(await _load());
  }

  Future<List<String>> listSmbShares({
    required String host,
    String? username,
    String? password,
    String? domain,
    String? sourceId,
  }) async {
    var secret = password ?? '';
    if (secret.isEmpty && sourceId != null) {
      secret = await ref.read(secureTokenStoreProvider).readSecret(sourceId) ?? '';
    }
    return discoverSmbShares(
      host: host,
      username: username,
      password: secret,
      domain: domain,
    );
  }

  SourceConfig _configFromDraft(SourceDraft draft, String id) {
    final kind = draft.kind;
    final baseUrl = _normalizeBaseUrl(kind, draft.baseUrl);
    final username = _normalizeUsername(kind, draft.username);
    final options = _normalizeOptions(kind, draft.options);
    final rawLabel = draft.label.trim();
    final label = rawLabel.isEmpty ? _fallbackLabel(draft, baseUrl, options) : rawLabel;
    return SourceConfig(
      id: id,
      kind: kind,
      label: label,
      baseUrl: baseUrl,
      username: username,
      rootPath: normalizeSourcePath(draft.rootPath),
      videoRootPath: normalizeSourcePath(draft.videoRootPath),
      options: options,
    );
  }

  String? _normalizeBaseUrl(SourceKind kind, String? raw) {
    final value = (raw ?? '').trim();
    switch (kind) {
      case SourceKind.webdav:
        final normalized = WebDavClient.normalizeBaseUrl(value);
        if (normalized.isEmpty) {
          throw SourceException('请填写 WebDAV 地址');
        }
        final uri = Uri.tryParse(normalized);
        if (uri == null || uri.host.isEmpty) {
          throw SourceException('WebDAV 地址格式不正确');
        }
        return WebDavAddress.fromBaseUrl(normalized).toBaseUrl();
      case SourceKind.smb:
        if (value.isEmpty) throw SourceException('请填写 SMB 主机地址');
        return value.replaceFirst(RegExp(r'^smb://', caseSensitive: false), '').replaceAll('/', '');
      case SourceKind.local:
        if (value.isEmpty) throw SourceException('请填写本地目录路径');
        return value;
      case SourceKind.demo:
        return value.isEmpty ? null : value;
    }
  }

  String? _normalizeUsername(SourceKind kind, String? raw) {
    if (kind != SourceKind.webdav && kind != SourceKind.smb) return null;
    final value = (raw ?? '').trim();
    return value.isEmpty ? null : value;
  }

  Map<String, String> _normalizeOptions(
    SourceKind kind,
    Map<String, String> raw,
  ) {
    switch (kind) {
      case SourceKind.webdav:
        final insecure = raw[SourceOptionKeys.insecureTls] == 'true';
        return {if (insecure) SourceOptionKeys.insecureTls: 'true'};
      case SourceKind.smb:
        final share = (raw[SourceOptionKeys.smbShare] ?? '').trim();
        if (share.isEmpty) {
          throw SourceException('请填写共享名');
        }
        final domain = (raw[SourceOptionKeys.smbDomain] ?? '').trim();
        return {
          SourceOptionKeys.smbShare: share,
          if (domain.isNotEmpty) SourceOptionKeys.smbDomain: domain,
        };
      case SourceKind.local:
      case SourceKind.demo:
        return const {};
    }
  }

  String _fallbackLabel(
    SourceDraft draft,
    String? baseUrl,
    Map<String, String> options,
  ) {
    switch (draft.kind) {
      case SourceKind.webdav:
        final host = baseUrl == null ? '' : Uri.tryParse(baseUrl)?.host ?? '';
        return host.isEmpty ? '我的 WebDAV' : host;
      case SourceKind.smb:
        final share = options[SourceOptionKeys.smbShare] ?? '';
        if (share.isNotEmpty) return share;
        return (baseUrl ?? '').isEmpty ? 'NAS 共享' : baseUrl!;
      case SourceKind.local:
        final path = baseUrl ?? '';
        final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
        return parts.isEmpty ? '本地媒体' : parts.last;
      case SourceKind.demo:
        return '内置演示';
    }
  }
}
