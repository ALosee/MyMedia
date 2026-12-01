import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/ids.dart';
import '../../data/app_database.dart';
import '../../data/openlist_api.dart';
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

  Future<void> addOpenList({
    required String label,
    required String baseUrl,
    required String username,
    required String password,
    String? otp,
    required String rootPath,
    required String videoRootPath,
  }) async {
    final normalizedUrl = OpenListApi.normalizeBaseUrl(baseUrl);
    final normalizedUsername = username.trim();
    final normalizedRoot = rootPath.trim().isEmpty ? '/' : rootPath.trim();
    final normalizedVideoRoot = videoRootPath.trim().isEmpty
        ? '/'
        : videoRootPath.trim();
    final api = OpenListApi(baseUrl: normalizedUrl);

    try {
      final token = await api.login(normalizedUsername, password, otp: otp);
      await api.list(normalizedRoot);

      final id = newLocalId('openlist');
      final database = ref.read(databaseProvider);
      final tokens = ref.read(secureTokenStoreProvider);

      try {
        // Write the secret first. If it fails, no orphan source is left behind.
        await tokens.saveToken(id, token);
        await database.upsertSource(
          SourcesCompanion.insert(
            id: id,
            kind: SourceKind.openList.name,
            label: label.trim().isEmpty ? normalizedUrl : label.trim(),
            baseUrl: Value(normalizedUrl),
            username: Value(normalizedUsername),
            rootPath: Value(normalizedRoot),
            videoRootPath: Value(normalizedVideoRoot),
            lastConnectedAt: Value(DateTime.now()),
          ),
        );
        state = AsyncData(await _load());
      } catch (error) {
        await tokens.deleteToken(id);
        await database.deleteSource(id);
        rethrow;
      }
    } finally {
      api.close();
    }
  }

  Future<void> updateOpenList({
    required String id,
    required String label,
    required String baseUrl,
    required String username,
    required String password,
    String? otp,
    required String rootPath,
    required String videoRootPath,
  }) async {
    final database = ref.read(databaseProvider);
    final row = await database.getSource(id);
    if (row == null) {
      throw OpenListException('媒体源不存在，请重新添加');
    }

    final normalizedUrl = OpenListApi.normalizeBaseUrl(baseUrl);
    final normalizedUsername = username.trim();
    final normalizedRoot = rootPath.trim().isEmpty ? '/' : rootPath.trim();
    final normalizedVideoRoot = videoRootPath.trim().isEmpty
        ? '/'
        : videoRootPath.trim();
    final endpointChanged = !OpenListAddress.fromBaseUrl(normalizedUrl)
        .sameEndpoint(OpenListAddress.fromBaseUrl(row.baseUrl));
    final usernameChanged = normalizedUsername != (row.username ?? '');

    if ((endpointChanged || usernameChanged) && password.isEmpty) {
      throw SourceAuthException('修改地址或用户名后需要重新输入密码');
    }

    final tokens = ref.read(secureTokenStoreProvider);
    if (password.isNotEmpty) {
      final api = OpenListApi(baseUrl: normalizedUrl);
      try {
        final token = await api.login(normalizedUsername, password, otp: otp);
        await api.list(normalizedRoot);
        await tokens.saveToken(id, token);
      } finally {
        api.close();
      }
    }

    await database.updateSourceConnection(
      id: id,
      label: label.trim().isEmpty ? normalizedUrl : label.trim(),
      baseUrl: normalizedUrl,
      username: normalizedUsername,
      rootPath: normalizedRoot,
      videoRootPath: normalizedVideoRoot,
      lastConnectedAt: DateTime.now(),
    );
    await ref.read(sourceServiceProvider).evict(id);
    state = AsyncData(await _load());
  }

  Future<void> remove(String id) async {
    await ref.read(databaseProvider).deleteSource(id);
    await ref.read(databaseProvider).deleteTracksForAccount(id);
    await ref.read(databaseProvider).deleteVideosForAccount(id);
    await ref.read(databaseProvider).deleteVideoProgressForAccount(id);
    await ref.read(secureTokenStoreProvider).deleteToken(id);
    await ref.read(sourceServiceProvider).evict(id);
    state = AsyncData(await _load());
  }
}
