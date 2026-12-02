import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

const githubOwner = 'ALosee';
const githubRepo = 'MyMedia';
const githubRepoUrl = 'https://github.com/$githubOwner/$githubRepo';
const githubLatestReleaseApiUrl =
    'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

typedef DownloadProgressCallback = void Function(
  int receivedBytes,
  int totalBytes,
);

enum UpdatePlatform { android, macos, windows, linux, unsupported }

UpdatePlatform get currentUpdatePlatform {
  if (Platform.isAndroid) return UpdatePlatform.android;
  if (Platform.isMacOS) return UpdatePlatform.macos;
  if (Platform.isWindows) return UpdatePlatform.windows;
  if (Platform.isLinux) return UpdatePlatform.linux;
  return UpdatePlatform.unsupported;
}

/// ABI suffix used in Android release asset names, e.g. `android-arm64.apk`.
/// Release builds publish one APK per ABI, so the updater must pick the one
/// matching the running app.
String? get currentAndroidAbiName {
  if (!Platform.isAndroid) return null;
  return switch (Abi.current()) {
    Abi.androidArm64 => 'arm64',
    Abi.androidArm => 'armv7',
    Abi.androidX64 => 'x86_64',
    Abi.androidIA32 => 'x86',
    _ => null,
  };
}

class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

class UpdateAsset {
  const UpdateAsset({required this.name, required this.url, this.size = 0});

  factory UpdateAsset.fromJson(Map<String, dynamic> json) {
    return UpdateAsset(
      name: (json['name'] as String? ?? '').trim(),
      url: Uri.parse(json['browser_download_url'] as String? ?? ''),
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }

  final String name;
  final Uri url;
  final int size;
}

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.tagName,
    required this.title,
    required this.notes,
    required this.releasePage,
    this.publishedAt,
    this.asset,
  });

  /// Normalized version without the `v` prefix, e.g. `0.2.0`.
  final String version;
  final String tagName;
  final String title;
  final String notes;
  final Uri releasePage;
  final DateTime? publishedAt;
  final UpdateAsset? asset;
}

class UpdateService {
  UpdateService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(minutes: 10),
              headers: const {
                'Accept': 'application/vnd.github+json',
                'User-Agent': 'MyMedia',
              },
            ),
          );

  final Dio _dio;

  Future<String> installedVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Returns the latest release when it is newer than [currentVersion],
  /// otherwise `null`. A repository without any published release also
  /// returns `null`.
  Future<UpdateInfo?> checkForUpdate({required String currentVersion}) async {
    final Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(githubLatestReleaseApiUrl);
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      throw UpdateException(_describeError(error));
    }

    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const UpdateException('GitHub 返回了无法识别的数据');
    }

    final tagName = (data['tag_name'] as String? ?? '').trim();
    final version = normalizeVersion(tagName);
    if (version.isEmpty || !isNewerVersion(version, currentVersion)) {
      return null;
    }

    final assets = <UpdateAsset>[
      for (final raw in (data['assets'] as List<dynamic>? ?? const []))
        if (raw is Map<String, dynamic>) UpdateAsset.fromJson(raw),
    ];

    return UpdateInfo(
      version: version,
      tagName: tagName.isEmpty ? 'v$version' : tagName,
      title: (data['name'] as String? ?? '').trim().isEmpty
          ? 'MyMedia $tagName'
          : (data['name'] as String).trim(),
      notes: (data['body'] as String? ?? '').trim(),
      releasePage: Uri.parse(
        data['html_url'] as String? ?? '$githubRepoUrl/releases',
      ),
      publishedAt: DateTime.tryParse(data['published_at'] as String? ?? ''),
      asset: pickAsset(
        assets,
        currentUpdatePlatform,
        androidAbi: currentAndroidAbiName,
      ),
    );
  }

  /// Downloads [update] to the app cache and returns the local file path.
  Future<String> download(
    UpdateInfo update, {
    DownloadProgressCallback? onProgress,
    CancelToken? cancelToken,
  }) async {
    final asset = update.asset;
    if (asset == null) {
      throw const UpdateException('该版本没有适用于当前系统的安装包');
    }

    final temp = await getTemporaryDirectory();
    final directory = Directory(p.join(temp.path, 'mymedia_updates'));
    await directory.create(recursive: true);
    final target = File(p.join(directory.path, p.basename(asset.name)));

    if (asset.size > 0 &&
        await target.exists() &&
        await target.length() == asset.size) {
      onProgress?.call(asset.size, asset.size);
      return target.path;
    }

    final partial = File('${target.path}.part');
    try {
      await _dio.download(
        asset.url.toString(),
        partial.path,
        cancelToken: cancelToken,
        deleteOnError: true,
        onReceiveProgress: onProgress,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UpdateException(_describeError(error));
    }
    await partial.rename(target.path);
    return target.path;
  }

  /// Opens the downloaded installer with the system's default handler.
  /// Returns `false` when the platform could not launch it.
  Future<bool> openInstaller(String path) async {
    if (Platform.isAndroid) {
      final result = await OpenFilex.open(
        path,
        type: 'application/vnd.android.package-archive',
      );
      return result.type == ResultType.done;
    }
    try {
      return await launchUrl(Uri.file(path));
    } catch (_) {
      return false;
    }
  }

  String _describeError(DioException error) {
    final status = error.response?.statusCode;
    if (status == 403 || status == 429) {
      return 'GitHub 请求过于频繁，请稍后再试';
    }
    if (status != null) {
      return 'GitHub 返回 HTTP $status';
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout => '连接 GitHub 超时，请检查网络',
      DioExceptionType.connectionError => '网络连接失败，请检查网络后重试',
      _ => '检查更新失败，请稍后再试',
    };
  }
}

/// `v0.2.0+3` / `0.2.0-beta` → `0.2.0`.
String normalizeVersion(String version) {
  var value = version.trim();
  if (value.startsWith('v') || value.startsWith('V')) {
    value = value.substring(1);
  }
  value = value.split('+').first.split('-').first;
  return value.trim();
}

/// Compares dotted numeric versions. Returns `true` when [candidate] is
/// strictly newer than [current].
bool isNewerVersion(String candidate, String current) {
  final a = _versionParts(candidate);
  final b = _versionParts(current);
  final length = math.max(a.length, b.length);
  for (var index = 0; index < length; index++) {
    final left = index < a.length ? a[index] : 0;
    final right = index < b.length ? b[index] : 0;
    if (left != right) return left > right;
  }
  return false;
}

List<int> _versionParts(String version) {
  final normalized = normalizeVersion(version);
  if (normalized.isEmpty) return const [];
  return [
    for (final part in normalized.split('.'))
      int.tryParse(RegExp(r'^\d+').stringMatch(part) ?? '') ?? 0,
  ];
}

/// Picks the installer asset for [platform]. Android releases publish one APK
/// per ABI (`...-android-arm64.apk`, `...-android-armv7.apk`, ...); the caller
/// passes the running app's ABI so the correct package is chosen.
UpdateAsset? pickAsset(
  List<UpdateAsset> assets,
  UpdatePlatform platform, {
  String? androidAbi,
}) {
  final abi = androidAbi?.toLowerCase().trim();

  bool matches(String name) {
    final lower = name.toLowerCase();
    return switch (platform) {
      UpdatePlatform.android =>
        abi != null && abi.isNotEmpty && lower.endsWith('-android-$abi.apk'),
      UpdatePlatform.macos => lower.endsWith('.dmg'),
      UpdatePlatform.windows => lower.endsWith('.exe'),
      UpdatePlatform.linux =>
        lower.endsWith('.tar.gz') ||
            lower.endsWith('.appimage') ||
            lower.endsWith('.deb'),
      UpdatePlatform.unsupported => false,
    };
  }

  for (final asset in assets) {
    if (asset.name.isNotEmpty && matches(asset.name)) return asset;
  }
  return null;
}
