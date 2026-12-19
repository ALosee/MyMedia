import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../domain/media.dart';
import '../../domain/video.dart';
import '../../ui/glass.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Video playlist in the same liquid-glass drawer as the music queue: a
/// bottom drawer on phones and a right-side drawer on desktop.
Future<int?> showVideoPlaylist({
  required BuildContext context,
  required List<MediaItem> items,
  required int currentIndex,
  required Map<String, VideoProgressEntry> progressById,
}) {
  final desktop = MediaQuery.sizeOf(context).width >= 1000;
  if (desktop) {
    final width = math.min(400.0, MediaQuery.sizeOf(context).width * 0.42);
    final radius = BorderRadius.circular(24);
    return showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭播放列表',
      barrierColor: Colors.black.withValues(alpha: 0.28),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) => SafeArea(
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
            child: SizedBox(
              width: width,
              height: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 28,
                      offset: const Offset(-8, 0),
                    ),
                  ],
                ),
                child: GlassBackground(
                  borderRadius: radius,
                  child: PlaylistPanel(
                    items: items,
                    currentIndex: currentIndex,
                    progressById: progressById,
                    onClose: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
  }

  final height = MediaQuery.sizeOf(context).height * 0.68;
  return showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (_) => SizedBox(
      height: height,
      child: GlassBackground(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: context.appColors.divider,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Expanded(
              child: PlaylistPanel(
                items: items,
                currentIndex: currentIndex,
                progressById: progressById,
                onClose: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class PlaylistPanel extends StatelessWidget {
  const PlaylistPanel({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.progressById,
    this.onClose,
  });

  final List<MediaItem> items;
  final int currentIndex;
  final Map<String, VideoProgressEntry> progressById;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '播放列表 · ${items.length} 个',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (onClose != null)
                IconButton(
                  tooltip: '关闭',
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const EmptyState(
                  icon: Icons.playlist_play_rounded,
                  title: '播放列表是空的',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 2),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final isCurrent = index == currentIndex;
                    final entry = progressById[item.id];
                    return Material(
                      color: isCurrent
                          ? colors.accent.withValues(alpha: 0.08)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        mouseCursor: SystemMouseCursors.click,
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => Navigator.of(context).pop(index),
                        splashFactory: NoSplash.splashFactory,
                        highlightColor: Colors.transparent,
                        hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 7,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 30,
                                child: isCurrent
                                    ? Icon(
                                        Icons.graphic_eq_rounded,
                                        size: 18,
                                        color: colors.accent,
                                      )
                                    : Text(
                                        '${index + 1}',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.muted,
                                        ),
                                      ),
                              ),
                              Container(
                                width: 46,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: isCurrent
                                      ? colors.accent.withValues(alpha: 0.12)
                                      : colors.surfaceAlt,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.movie_outlined,
                                  size: 16,
                                  color: isCurrent
                                      ? colors.accent
                                      : colors.muted,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: isCurrent
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isCurrent
                                            ? colors.accent
                                            : colors.text,
                                      ),
                                    ),
                                    Text(
                                      _subtitle(entry, isCurrent),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: colors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  String _subtitle(VideoProgressEntry? entry, bool isCurrent) {
    if (isCurrent) {
      if (entry == null) return '正在播放';
      return '正在播放 · ${formatDuration(entry.position)}';
    }
    if (entry == null) return '未观看';
    if (entry.completed) return '已看完';
    if (entry.duration == null) return '看到 ${formatDuration(entry.position)}';
    return '${formatDuration(entry.position)} / ${formatDuration(entry.duration)}';
  }
}
