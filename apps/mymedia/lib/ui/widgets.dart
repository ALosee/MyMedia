import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../domain/track.dart';
import 'spring_menu.dart';
import 'theme.dart';

List<Color> coverGradientFor(Track track, AppColors colors) {
  final key = track.album ?? track.title;
  final hash = key.codeUnits.fold<int>(0, (value, unit) => value + unit);
  return colors.fallbackGradients[hash % colors.fallbackGradients.length];
}

class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.track,
    this.size,
    this.radius = 12,
    this.showShadow = false,
  });

  final Track track;
  final double? size;
  final double radius;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final gradient = coverGradientFor(track, colors);

    Widget content;
    final coverPath = track.coverPath;
    if (coverPath != null && File(coverPath).existsSync()) {
      content = Image.file(
        File(coverPath),
        fit: BoxFit.cover,
        width: size,
        height: size,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(gradient),
      );
    } else {
      content = _fallback(gradient);
    }

    final clipped = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: size == null
          ? content
          : SizedBox(width: size, height: size, child: content),
    );

    if (!showShadow) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: clipped,
    );
  }

  Widget _fallback(List<Color> gradient) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradient,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -16,
            bottom: -20,
            child: Icon(
              Icons.graphic_eq_rounded,
              size: 78,
              color: Colors.white.withValues(alpha: 0.08),
            ),
          ),
          Center(
            child: Icon(
              Icons.music_note_rounded,
              size: 28,
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
    this.color,
    this.onTap,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final resolvedColor = color ?? colors.surface;

    if (onTap == null) {
      return Container(
        padding: padding,
        clipBehavior: clipBehavior,
        decoration: BoxDecoration(
          color: resolvedColor,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      );
    }

    return Material(
      color: resolvedColor,
      clipBehavior: clipBehavior,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.surfaceAlt.withValues(alpha: 0.65),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontSize: 16),
                ),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(actionLabel!),
                      const SizedBox(width: 1),
                      const Icon(Icons.chevron_right_rounded, size: 15),
                    ],
                  ),
                ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: colors.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class MetricChip extends StatelessWidget {
  const MetricChip({super.key, required this.label, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: colors.muted),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    this.isCurrent = false,
    this.isPlaying = false,
    this.isFavorite = false,
    this.onTap,
    this.onFavorite,
    this.onPlayNext,
    this.onAddToQueue,
  });

  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFavorite;
  final VoidCallback? onTap;
  final VoidCallback? onFavorite;
  final VoidCallback? onPlayNext;
  final VoidCallback? onAddToQueue;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final menuItems = <SpringMenuItem>[
      if (onTap case final play?)
        SpringMenuItem(
          icon: Icons.play_arrow_rounded,
          label: '立即播放',
          onTap: play,
          dividerAfter: true,
        ),
      if (onPlayNext case final next?)
        SpringMenuItem(
          icon: Icons.queue_play_next_rounded,
          label: '下一首播放',
          onTap: next,
        ),
      if (onAddToQueue case final queue?)
        SpringMenuItem(
          icon: Icons.queue_music_rounded,
          label: '加入队列',
          onTap: queue,
        ),
    ];

    return Material(
      color: isCurrent
          ? colors.accent.withValues(alpha: 0.08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.surfaceAlt.withValues(alpha: 0.7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              CoverArt(track: track, size: 44, radius: 8),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.displayTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: isCurrent ? colors.accent : colors.text,
                        fontWeight: isCurrent
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.displayArtist} · ${track.displayAlbum}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: colors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isCurrent)
                Icon(
                  isPlaying ? Icons.graphic_eq_rounded : Icons.pause_rounded,
                  color: colors.accent,
                  size: 19,
                )
              else
                Text(
                  formatDuration(track.duration),
                  style: TextStyle(fontSize: 11.5, color: colors.muted),
                ),
              if (onFavorite != null)
                IconButton(
                  tooltip: isFavorite ? '取消收藏' : '收藏',
                  onPressed: onFavorite,
                  iconSize: 17,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  icon: Icon(
                    isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFavorite ? colors.accent : colors.muted,
                  ),
                ),
              if (menuItems.isNotEmpty)
                SpringMenuButton(
                  tooltip: '歌曲操作',
                  icon: Icons.more_horiz_rounded,
                  surface: false,
                  buttonSize: 32,
                  items: menuItems,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, required this.onTap});

  final Album album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: CoverArt(track: album.first, radius: 14),
            ),
            const SizedBox(height: 9),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(
              album.artist ?? '未知艺术家',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Compact variant for empty sections embedded in a page (no card, smaller
  /// icon and tighter spacing).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 12 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                color: compact ? colors.muted : colors.accent,
                size: compact ? 24 : 34,
              ),
              SizedBox(height: compact ? 8 : 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: compact ? 13 : 15,
                  fontWeight: compact ? FontWeight.w500 : FontWeight.w600,
                  color: compact ? colors.muted : colors.text,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: colors.muted,
                  ),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                SizedBox(height: compact ? 12 : 16),
                FilledButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class PageTopBar extends StatelessWidget {
  const PageTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.actions = const [],
  });

  final String title;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final isMacOS = Theme.of(context).platform == TargetPlatform.macOS;
    return Padding(
      // Keep the leading action clear of the macOS traffic lights.
      padding: EdgeInsets.fromLTRB(isMacOS ? 84 : 10, 6, 10, 4),
      child: Row(
        children: [
          if (onBack != null) ...[
            IconButton(
              onPressed: onBack,
              tooltip: '返回',
              icon: const Icon(Icons.arrow_back_rounded, size: 22),
            ),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class PageContainer extends StatelessWidget {
  const PageContainer({
    super.key,
    required this.child,
    this.maxWidth = 1200,
    this.padding,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final resolvedPadding =
        padding ?? EdgeInsets.symmetric(horizontal: width >= 900 ? 24 : 16);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: resolvedPadding, child: child),
      ),
    );
  }
}

class PillTab<T> {
  const PillTab({required this.value, required this.label});

  final T value;
  final String label;
}

class PillTabs<T> extends StatelessWidget {
  const PillTabs({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
    this.tabWidth = 78,
  });

  final List<PillTab<T>> tabs;
  final T value;
  final ValueChanged<T> onChanged;
  final double tabWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final selectedIndex = tabs.indexWhere((tab) => tab.value == value);
    final safeIndex = selectedIndex < 0 ? 0 : selectedIndex;

    return Container(
      width: tabs.length * tabWidth + 6,
      height: 38,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            left: safeIndex * tabWidth,
            top: 0,
            width: tabWidth,
            height: 32,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Row(
            children: [
              for (var index = 0; index < tabs.length; index++)
                SizedBox(
                  width: tabWidth,
                  height: 32,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChanged(tabs[index].value),
                      child: Center(
                        child: Text(
                          tabs[index].label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: index == safeIndex
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: index == safeIndex
                                ? colors.onAccent
                                : colors.muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class EdgeScrollbar extends StatefulWidget {
  const EdgeScrollbar({super.key, required this.controller, this.width = 4});

  final ScrollController controller;
  final double width;

  @override
  State<EdgeScrollbar> createState() => _EdgeScrollbarState();
}

class _EdgeScrollbarState extends State<EdgeScrollbar> {
  bool _hovering = false;
  bool _dragging = false;
  double? _dragStartY;
  double? _dragStartPixels;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant EdgeScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleScroll);
      widget.controller.addListener(_handleScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleScroll);
    super.dispose();
  }

  void _handleScroll() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final controller = widget.controller;
    if (!controller.hasClients) return const SizedBox.shrink();

    final position = controller.position;
    if (!position.hasContentDimensions) return const SizedBox.shrink();
    final maxExtent = position.maxScrollExtent;
    if (maxExtent <= 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackHeight = constraints.maxHeight;
        final viewport = position.viewportDimension;
        final fraction = (viewport / (maxExtent + viewport)).clamp(0.0, 1.0);
        final thumbHeight = (trackHeight * fraction).clamp(28.0, trackHeight);
        final travel = math.max(1.0, trackHeight - thumbHeight);
        final top = (position.pixels / maxExtent).clamp(0.0, 1.0) * travel;
        final active = _hovering || _dragging;

        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(top: top),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hovering = true),
              onExit: (_) => setState(() => _hovering = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (details) {
                  setState(() => _dragging = true);
                  _dragStartY = details.globalPosition.dy;
                  _dragStartPixels = position.pixels;
                },
                onVerticalDragUpdate: (details) {
                  final startY = _dragStartY;
                  final startPixels = _dragStartPixels;
                  if (startY == null || startPixels == null) return;
                  final delta = details.globalPosition.dy - startY;
                  final next = startPixels + delta / travel * maxExtent;
                  controller.jumpTo(next.clamp(0.0, maxExtent));
                },
                onVerticalDragEnd: (_) {
                  setState(() => _dragging = false);
                },
                child: SizedBox(
                  width: 12,
                  height: thumbHeight,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      key: const ValueKey('edge-scrollbar-thumb'),
                      width: widget.width,
                      height: thumbHeight,
                      decoration: BoxDecoration(
                        color: colors.muted.withValues(
                          alpha: active ? 0.7 : 0.3,
                        ),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
