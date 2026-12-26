import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../features/player/mini_player.dart';
import '../features/player/player_controller.dart';
import '../ui/navigation_dock.dart';
import '../ui/overlay_inset.dart';
import '../ui/theme.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  static const _destinations = [
    _NavItem(
      path: '/home',
      label: '首页',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    _NavItem(
      path: '/library',
      label: '曲库',
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music_rounded,
    ),
    _NavItem(
      path: '/videos',
      label: '视频',
      icon: Icons.movie_outlined,
      selectedIcon: Icons.movie_rounded,
    ),
    _NavItem(
      path: '/sources',
      label: '媒体源',
      icon: Icons.cloud_queue_outlined,
      selectedIcon: Icons.cloud_queue_rounded,
    ),
    _NavItem(
      path: '/settings',
      label: '设置',
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
    ),
  ];

  int get _selectedIndex {
    final index = _destinations.indexWhere(
      (item) => location == item.path || location.startsWith('${item.path}/'),
    );
    return index < 0 ? 0 : index;
  }

  void _select(BuildContext context, int index) {
    context.go(_destinations[index].path);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final selectedIndex = _selectedIndex;
    final hasMiniPlayer = ref.watch(
      playerControllerProvider.select((state) => state.currentTrack != null),
    );

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            _Sidebar(
              selectedIndex: selectedIndex,
              onSelected: (index) => _select(context, index),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AppOverlayInset(
                      height: hasMiniPlayer ? 78 : 0,
                      child: child,
                    ),
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: MiniPlayer(),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final overlayInset =
        AppNavigationDock.insetOf(context) + (hasMiniPlayer ? 76 : 0);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: SafeArea(
              top: true,
              bottom: false,
              child: AppOverlayInset(height: overlayInset, child: child),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MiniPlayer(),
                AppNavigationDock(
                  key: const ValueKey('bottom-nav'),
                  destinations: [
                    for (final item in _destinations)
                      AppNavigationDockDestination(
                        label: item.label,
                        icon: item.icon,
                        selectedIcon: item.selectedIcon,
                      ),
                  ],
                  selectedIndex: selectedIndex,
                  onSelected: (index) => _select(context, index),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.selectedIndex, required this.onSelected});

  static const double _width = 220;
  static const double _itemSize = 40;
  static const double _itemGap = 4;
  static const double _itemExtent = _itemSize + _itemGap;
  static const double _sideInset = 12;
  static const double _indicatorWidth = 3;
  static const double _indicatorHeight = 16;
  static const int _indicatorDurationMs = 320;

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final isMacOS = Theme.of(context).platform == TargetPlatform.macOS;
    final topInset = isMacOS ? 38.0 : 18.0;

    return Container(
      width: _width,
      color: colors.surface,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, topInset, 16, 22),
              child: const _Brand(),
            ),
            SizedBox(
              height: _itemExtent * AppShell._destinations.length,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    children: [
                      for (
                        var index = 0;
                        index < AppShell._destinations.length;
                        index++
                      )
                        Padding(
                          padding: const EdgeInsets.only(
                            left: _sideInset,
                            right: _sideInset,
                            bottom: _itemGap,
                          ),
                          child: SizedBox(
                            height: _itemSize,
                            child: _SidebarItem(
                              item: AppShell._destinations[index],
                              selected: index == selectedIndex,
                              onTap: () => onSelected(index),
                            ),
                          ),
                        ),
                    ],
                  ),
                  _SidebarSelectionIndicator(
                    color: colors.accent,
                    index: selectedIndex,
                    start: _sideInset,
                    stride: _itemExtent,
                    width: _indicatorWidth,
                    height: _indicatorHeight,
                    duration: const Duration(
                      milliseconds: _indicatorDurationMs,
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: colors.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        '本地 · WebDAV · SMB',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarSelectionIndicator extends StatefulWidget {
  const _SidebarSelectionIndicator({
    required this.color,
    required this.index,
    required this.start,
    required this.stride,
    required this.width,
    required this.height,
    required this.duration,
  });

  final Color color;
  final int index;
  final double start;
  final double stride;
  final double width;
  final double height;
  final Duration duration;

  @override
  State<_SidebarSelectionIndicator> createState() =>
      _SidebarSelectionIndicatorState();
}

class _SidebarSelectionIndicatorState extends State<_SidebarSelectionIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late int _from = widget.index;

  @override
  void didUpdateWidget(covariant _SidebarSelectionIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _from = oldWidget.index;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _topOf(int index) =>
      index * widget.stride + (widget.stride - widget.height) / 2;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        final from = _topOf(_from);
        final to = _topOf(widget.index);
        final lead = Curves.easeOutCubic.transform(math.min(1, t / 0.6));
        final trail = Curves.easeInOutCubic.transform(
          math.max(0, (t - 0.35) / 0.65),
        );
        final (top, bottom) = to >= from
            ? (_lerp(from, to, trail), _lerp(from, to, lead))
            : (_lerp(from, to, lead), _lerp(from, to, trail));
        return Positioned(
          left: widget.start,
          top: top,
          width: widget.width,
          height: bottom - top + widget.height,
          child: child!,
        );
      },
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: widget.color,
            borderRadius: BorderRadius.circular(99),
          ),
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: colors.accent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            Icons.graphic_eq_rounded,
            color: colors.onAccent,
            size: 19,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'MyMedia',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: colors.text,
              ),
            ),
            Text('个人媒体库', style: TextStyle(fontSize: 10, color: colors.muted)),
          ],
        ),
      ],
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Material(
      color: selected
          ? colors.text.withValues(alpha: 0.08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: colors.text.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                selected ? item.selectedIcon : item.icon,
                size: 19,
                color: selected ? colors.text : colors.muted,
              ),
              const SizedBox(width: 10),
              Text(
                item.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? colors.text : colors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

class _NavItem {
  const _NavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
