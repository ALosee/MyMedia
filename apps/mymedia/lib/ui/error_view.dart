import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_error.dart';
import 'theme.dart';
import 'toast.dart';

/// Icon for each error category. Empty-state style: muted, never accent.
IconData appErrorIcon(AppErrorKind kind) {
  return switch (kind) {
    AppErrorKind.timeout => Icons.wifi_off_rounded,
    AppErrorKind.auth => Icons.lock_outline_rounded,
    AppErrorKind.notFound => Icons.link_off_rounded,
    AppErrorKind.localMissing => Icons.folder_off_outlined,
    AppErrorKind.emptySource => Icons.folder_open_outlined,
    AppErrorKind.interrupted => Icons.sync_problem_rounded,
    AppErrorKind.badFile => Icons.insert_drive_file_outlined,
    AppErrorKind.tmdbNoResult => Icons.movie_filter_outlined,
    AppErrorKind.tmdbNoKey => Icons.key_off_rounded,
    AppErrorKind.playbackAudio => Icons.music_off_rounded,
    AppErrorKind.playbackVideo => Icons.videocam_off_rounded,
    AppErrorKind.playbackOffline => Icons.wifi_off_rounded,
    AppErrorKind.unknown => Icons.error_outline_rounded,
  };
}

/// Page-level error state (whole page failed to load / a scan failed):
/// icon + title + one-line explanation + primary action button.
///
/// The sentences come from the fixed copy in [appErrorCopies]; the raw
/// technical detail is only revealed behind the collapsed 「详情」 toggle.
/// Besides the primary action the view can offer one secondary text button
/// (for example 「返回目录」 in the video player).
class AppErrorView extends StatefulWidget {
  const AppErrorView({
    super.key,
    required this.error,
    this.fallback,
    this.sourceId,
    this.rawDetail,
    this.onAction,
    this.onRetry,
    this.onSkip,
    this.onSecondaryAction,
    this.secondaryLabel,
    this.compact = false,
  });

  /// Anything that was thrown; classified by [describeAppError].
  final Object? error;

  /// Replaces the catch-all [AppErrorKind.unknown] when the caller knows
  /// more about the context (e.g. a broken scan is [AppErrorKind.interrupted]).
  final AppErrorKind? fallback;

  /// Lets the edit/reselect actions open this source directly.
  final String? sourceId;

  /// Overrides the technical text shown behind 「详情」.
  final String? rawDetail;

  /// Overrides what the primary button does. Without it, retry-like actions
  /// call [onRetry], edit/reselect actions open the sources page (with the
  /// source editor open when [sourceId] is set), and "去设置" opens settings.
  final VoidCallback? onAction;

  final VoidCallback? onRetry;
  final VoidCallback? onSkip;

  final VoidCallback? onSecondaryAction;
  final String? secondaryLabel;

  /// Compact variant for error blocks embedded in a page section.
  final bool compact;

  @override
  State<AppErrorView> createState() => _AppErrorViewState();
}

class _AppErrorViewState extends State<AppErrorView> {
  bool _showDetail = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final info = describeAppError(
      widget.error,
      fallback: widget.fallback,
      detail: widget.rawDetail,
      sourceId: widget.sourceId,
    );
    final copy = info.copy;
    final action = _resolveAction(context, copy);
    final detail = info.detail;

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: widget.compact ? 12 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                appErrorIcon(copy.kind),
                color: colors.muted,
                size: widget.compact ? 24 : 34,
              ),
              SizedBox(height: widget.compact ? 8 : 12),
              Text(
                copy.title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: widget.compact ? 14 : 15.5,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                copy.message,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: colors.muted,
                ),
              ),
              if (action != null) ...[
                SizedBox(height: widget.compact ? 12 : 16),
                FilledButton(onPressed: action, child: Text(copy.actionLabel)),
              ],
              if (widget.secondaryLabel != null &&
                  widget.onSecondaryAction != null) ...[
                const SizedBox(height: 4),
                TextButton(
                  onPressed: widget.onSecondaryAction,
                  child: Text(widget.secondaryLabel!),
                ),
              ],
              if (detail != null) ...[
                const SizedBox(height: 2),
                TextButton(
                  onPressed: () => setState(() => _showDetail = !_showDetail),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.muted,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  child: Text(_showDetail ? '收起详情' : '详情'),
                ),
                if (_showDetail)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceAlt,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      detail,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: colors.muted,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  VoidCallback? _resolveAction(BuildContext context, AppErrorCopy copy) {
    if (widget.onAction != null) return widget.onAction;
    return switch (copy.action) {
      AppErrorAction.retry ||
      AppErrorAction.continueScan ||
      AppErrorAction.rescrape => widget.onRetry,
      AppErrorAction.skip => widget.onSkip ?? widget.onRetry,
      AppErrorAction.editSource || AppErrorAction.reselectSource =>
        () => openSourceEditor(context, widget.sourceId),
      AppErrorAction.openSettings => () => context.go('/settings'),
    };
  }
}

/// Opens the sources page, with the editor for [sourceId] already open when
/// an id is known ("去修改" / "编辑媒体源" / "重新选择").
void openSourceEditor(BuildContext context, String? sourceId) {
  if (sourceId == null || sourceId.isEmpty) {
    context.go('/sources');
    return;
  }
  context.go('/sources?edit=${Uri.encodeQueryComponent(sourceId)}');
}

/// Operation-level error feedback: a bottom toast with the fixed title,
/// its one-line explanation and a verb-first action button.
extension AppErrorToast on BuildContext {
  AppErrorInfo showErrorToast(
    Object? error, {
    AppErrorKind? fallback,
    String? sourceId,
    String? rawDetail,
    VoidCallback? onAction,
    VoidCallback? onRetry,
    VoidCallback? onSkip,
    Duration? duration,
  }) {
    final info = describeAppError(
      error,
      fallback: fallback,
      detail: rawDetail,
      sourceId: sourceId,
    );
    if (info.detail != null) {
      debugPrint('[MyMedia][error:${info.kind.name}] ${info.detail}');
    }
    return _presentAppErrorToast(
      this,
      info,
      onAction: onAction,
      onRetry: onRetry,
      onSkip: onSkip,
      duration: duration,
    );
  }

  /// Shows the fixed copy for [kind] without an originating exception — for
  /// outcomes that are not errors, like "TMDB had no match".
  AppErrorInfo showAppErrorToast(
    AppErrorKind kind, {
    String? sourceId,
    VoidCallback? onAction,
    VoidCallback? onRetry,
    VoidCallback? onSkip,
    Duration? duration,
  }) {
    return _presentAppErrorToast(
      this,
      AppErrorInfo(copy: appErrorCopy(kind), sourceId: sourceId),
      onAction: onAction,
      onRetry: onRetry,
      onSkip: onSkip,
      duration: duration,
    );
  }
}

AppErrorInfo _presentAppErrorToast(
  BuildContext context,
  AppErrorInfo info, {
  VoidCallback? onAction,
  VoidCallback? onRetry,
  VoidCallback? onSkip,
  Duration? duration,
}) {
  final copy = info.copy;

  VoidCallback? action;
  if (onAction != null) {
    action = onAction;
  } else {
    switch (copy.action) {
      case AppErrorAction.retry:
      case AppErrorAction.continueScan:
      case AppErrorAction.rescrape:
        action = onRetry;
      case AppErrorAction.skip:
        action = onSkip ?? onRetry;
      case AppErrorAction.editSource:
      case AppErrorAction.reselectSource:
        action = () => openSourceEditor(context, info.sourceId);
      case AppErrorAction.openSettings:
        action = () => context.go('/settings');
    }
  }

  context.showToast(
    copy.title,
    detail: copy.message,
    actionLabel: action == null ? null : copy.actionLabel,
    onAction: action,
    duration: duration,
  );
  return info;
}
