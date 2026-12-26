import 'dart:async';
import 'dart:io';

import '../data/source_exception.dart';
import '../data/tmdb_api.dart';

/// The error categories the UI knows how to talk about.
///
/// Every category maps to one fixed sentence triple from the v0.3.0 UI spec
/// (docs/design/v0.3.0-ui-spec.md, section 2.2): a plain-language title, a
/// one-line explanation of what to do next, and a verb-first primary action.
/// Technical text never leaks into these strings; it lives in
/// [AppErrorInfo.detail] and is only shown behind a collapsed 「详情」 area.
enum AppErrorKind {
  timeout,
  auth,
  notFound,
  localMissing,
  emptySource,
  interrupted,
  badFile,
  tmdbNoResult,
  tmdbNoKey,
  playbackAudio,
  playbackVideo,
  playbackOffline,
  unknown,
}

/// What the primary button of an error state does. Callers wire the concrete
/// navigation / retry, the copy only names the intent.
enum AppErrorAction {
  retry,
  editSource,
  reselectSource,
  continueScan,
  skip,
  rescrape,
  openSettings,
}

class AppErrorCopy {
  const AppErrorCopy({
    required this.kind,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.action,
  });

  final AppErrorKind kind;

  /// What happened, at most 12 characters of plain language.
  final String title;

  /// One sentence: why, or what to do next, at most 30 characters.
  final String message;

  /// Verb-first primary action label.
  final String actionLabel;

  final AppErrorAction action;
}

const Map<AppErrorKind, AppErrorCopy> appErrorCopies = {
  AppErrorKind.timeout: AppErrorCopy(
    kind: AppErrorKind.timeout,
    title: '连接超时',
    message: '检查网络，确认设备在当前网络里，再试一次',
    actionLabel: '重试',
    action: AppErrorAction.retry,
  ),
  AppErrorKind.auth: AppErrorCopy(
    kind: AppErrorKind.auth,
    title: '账号或密码不对',
    message: '去媒体源里更新这个源的登录信息',
    actionLabel: '去修改',
    action: AppErrorAction.editSource,
  ),
  AppErrorKind.notFound: AppErrorCopy(
    kind: AppErrorKind.notFound,
    title: '找不到这个地址',
    message: '确认 WebDAV 地址或共享名是否变了',
    actionLabel: '编辑媒体源',
    action: AppErrorAction.editSource,
  ),
  AppErrorKind.localMissing: AppErrorCopy(
    kind: AppErrorKind.localMissing,
    title: '目录不见了',
    message: '可能是外接盘被拔掉，或文件夹被移动了',
    actionLabel: '重新选择',
    action: AppErrorAction.reselectSource,
  ),
  AppErrorKind.emptySource: AppErrorCopy(
    kind: AppErrorKind.emptySource,
    title: '这个源里没有找到内容',
    message: '确认目录路径指向的是要扫描的文件夹',
    actionLabel: '编辑媒体源',
    action: AppErrorAction.editSource,
  ),
  AppErrorKind.interrupted: AppErrorCopy(
    kind: AppErrorKind.interrupted,
    title: '扫描中断了',
    message: '已经扫到的内容都保留着，重新扫描不会丢',
    actionLabel: '继续扫描',
    action: AppErrorAction.continueScan,
  ),
  AppErrorKind.badFile: AppErrorCopy(
    kind: AppErrorKind.badFile,
    title: '无法读取这个文件',
    message: '文件可能损坏或格式不支持',
    actionLabel: '跳过',
    action: AppErrorAction.skip,
  ),
  AppErrorKind.tmdbNoResult: AppErrorCopy(
    kind: AppErrorKind.tmdbNoResult,
    title: '没找到这部片的信息',
    message: '可以换一个关键词手动搜索',
    actionLabel: '重新刮削',
    action: AppErrorAction.rescrape,
  ),
  AppErrorKind.tmdbNoKey: AppErrorCopy(
    kind: AppErrorKind.tmdbNoKey,
    title: '还没设置 TMDB Key',
    message: '在 设置 → 视频 里填一个 Key 才能刮削',
    actionLabel: '去设置',
    action: AppErrorAction.openSettings,
  ),
  AppErrorKind.playbackAudio: AppErrorCopy(
    kind: AppErrorKind.playbackAudio,
    title: '这首歌播不了',
    message: '文件可能已不在源里，或者格式不支持',
    actionLabel: '重试',
    action: AppErrorAction.retry,
  ),
  AppErrorKind.playbackVideo: AppErrorCopy(
    kind: AppErrorKind.playbackVideo,
    title: '这部片播不了',
    message: '文件可能已不在源里，或者格式不支持',
    actionLabel: '重试',
    action: AppErrorAction.retry,
  ),
  AppErrorKind.playbackOffline: AppErrorCopy(
    kind: AppErrorKind.playbackOffline,
    title: '网络断了',
    message: '检查网络后继续播放',
    actionLabel: '重试',
    action: AppErrorAction.retry,
  ),
  AppErrorKind.unknown: AppErrorCopy(
    kind: AppErrorKind.unknown,
    title: '出了点问题',
    message: '先重试一次；还不行就把日志发给开发者',
    actionLabel: '重试',
    action: AppErrorAction.retry,
  ),
};

AppErrorCopy appErrorCopy(AppErrorKind kind) => appErrorCopies[kind]!;

/// A resolved, UI-ready error: the fixed copy plus the raw technical text
/// that must stay out of the primary message.
class AppErrorInfo {
  const AppErrorInfo({required this.copy, this.detail, this.sourceId});

  final AppErrorCopy copy;
  final String? detail;
  final String? sourceId;

  AppErrorKind get kind => copy.kind;
  String get title => copy.title;
  String get message => copy.message;
  String get actionLabel => copy.actionLabel;
  AppErrorAction get action => copy.action;
}

/// Maps any thrown object to the designer's fixed copy.
///
/// [fallback] replaces the catch-all [AppErrorKind.unknown] when the caller
/// has more context (a failed scan that did not fail in a recognisable way is
/// an interrupted scan, not a mystery).
AppErrorInfo describeAppError(
  Object? error, {
  AppErrorKind? fallback,
  String? detail,
  String? sourceId,
}) {
  var kind = classifyAppError(error);
  if (kind == AppErrorKind.unknown && fallback != null) {
    kind = fallback;
  }
  final raw = detail ?? _rawDetail(error);
  return AppErrorInfo(
    copy: appErrorCopy(kind),
    detail: raw == null || raw.trim().isEmpty ? null : raw.trim(),
    sourceId: sourceId,
  );
}

/// The explanation under the「播不了」titles when the failure is a network one
/// (UI spec §2.2): the title names what failed, this line says why.
const playbackNetworkMessage = '检查网络，确认设备在当前网络里，再试一次';

/// Maps a playback failure to its own fixed sentence triple (UI spec §2.2).
///
/// - Playback that already got going and is then cut by the network becomes
///   「网络断了」([midPlayback]).
/// - Otherwise the title names what failed —「这首歌播不了」, or「这部片播不了」
///   when [video] — and the explanation says why: the network sentence for
///   network-class failures, the file sentence for everything else.
AppErrorInfo describePlaybackError(
  Object? error, {
  required bool video,
  bool midPlayback = false,
  String? detail,
  String? sourceId,
}) {
  final network = classifyAppError(error) == AppErrorKind.timeout;
  final base = appErrorCopy(
    network && midPlayback
        ? AppErrorKind.playbackOffline
        : (video ? AppErrorKind.playbackVideo : AppErrorKind.playbackAudio),
  );
  final copy = network && !midPlayback
      ? AppErrorCopy(
          kind: base.kind,
          title: base.title,
          message: playbackNetworkMessage,
          actionLabel: base.actionLabel,
          action: base.action,
        )
      : base;
  final raw = detail ?? _rawDetail(error);
  return AppErrorInfo(
    copy: copy,
    detail: raw == null || raw.trim().isEmpty ? null : raw.trim(),
    sourceId: sourceId,
  );
}

/// Classifies [error] into one of [AppErrorKind]. Never throws.
AppErrorKind classifyAppError(Object? error) {
  if (error is SourceAuthException) return AppErrorKind.auth;
  if (error is SourceException) {
    final status = error.statusCode;
    if (status == 401 || status == 403) return AppErrorKind.auth;
    if (status == 404 || status == 410) return AppErrorKind.notFound;
    return _classifyMessage(error.message);
  }
  if (error is TmdbException) {
    return switch (error.kind) {
      TmdbErrorKind.noKey ||
      TmdbErrorKind.unauthorized => AppErrorKind.tmdbNoKey,
      TmdbErrorKind.network => AppErrorKind.timeout,
      TmdbErrorKind.rateLimited || TmdbErrorKind.server => AppErrorKind.unknown,
    };
  }
  if (error is TimeoutException) return AppErrorKind.timeout;
  if (error is SocketException) return AppErrorKind.timeout;
  if (error is HttpException) return _classifyMessage(error.message);
  if (error is HandshakeException || error is TlsException) {
    return AppErrorKind.unknown;
  }
  if (error is FileSystemException) return AppErrorKind.badFile;
  if (error is FormatException) return AppErrorKind.badFile;
  if (error == null) return AppErrorKind.unknown;
  return _classifyMessage(_rawDetail(error) ?? '');
}

AppErrorKind _classifyMessage(String message) {
  final text = message.trim();
  if (text.isEmpty) return AppErrorKind.unknown;
  final lower = text.toLowerCase();

  bool has(List<String> needles) => needles.any(lower.contains);

  // Local directory problems are checked first: their messages often contain
  // 「不存在」, which would otherwise read as a remote 404.
  if (has(const ['本地目录', '外接盘', '外接硬盤', '外部存储', 'external storage'])) {
    return AppErrorKind.localMissing;
  }
  if (has(const [
    '超时',
    'timeout',
    'timed out',
    '网络',
    '无法连接',
    '无法连接到',
    '连接失败',
    'connection',
    'socket',
    'unreachable',
    'host lookup',
    'failed host',
  ])) {
    return AppErrorKind.timeout;
  }
  if (has(const [
    '登录被拒绝',
    '密码',
    '鉴权',
    '认证',
    'unauthorized',
    'forbidden',
    '401',
    '403',
  ])) {
    return AppErrorKind.auth;
  }
  if (has(const ['找不到', '不存在', 'not found', '404', '共享名', '地址格式不正确', '地址为空'])) {
    return AppErrorKind.notFound;
  }
  if (has(const ['损坏', '无法读取', '格式不支持', 'corrupt', 'unsupported'])) {
    return AppErrorKind.badFile;
  }
  return AppErrorKind.unknown;
}

String? _rawDetail(Object? error) {
  if (error == null) return null;
  if (error is SourceException) return error.message;
  if (error is TmdbException) return error.message;
  return error.toString();
}
