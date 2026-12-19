import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../playback/video_engine.dart';
import '../../ui/spring_press.dart';

/// Chrome colours of the video player. The player is always dark, regardless
/// of the app theme, like every full-screen video player.
const Color kPlayerAccent = Color(0xFFFF8A3C);
const Color _text = Color(0xFFF3F4F6);
const Color _muted = Color(0xFF9AA0A8);
const Color _panelSurface = Color(0xFF17181B);

String formatSpeed(double speed) {
  final rounded = (speed * 100).round() / 100;
  final text = rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded
            .toStringAsFixed(2)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r'\.$'), '');
  return '${text}x';
}

SliderThemeData playerSliderTheme(BuildContext context, {double thumb = 6}) {
  return SliderTheme.of(context).copyWith(
    activeTrackColor: kPlayerAccent,
    inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
    secondaryActiveTrackColor: Colors.white.withValues(alpha: 0.12),
    disabledActiveTrackColor: Colors.white24,
    disabledInactiveTrackColor: Colors.white12,
    thumbColor: Colors.white,
    overlayColor: kPlayerAccent.withValues(alpha: 0.14),
    trackHeight: 3,
    thumbShape: RoundSliderThumbShape(enabledThumbRadius: thumb),
    overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
    showValueIndicator: ShowValueIndicator.never,
    // Let the track span the full width of its slot so it lines up with the
    // time label and the right-side controls instead of being inset by the
    // thumb overlay radius.
    padding: EdgeInsets.zero,
  );
}

class PlayerIconButton extends StatefulWidget {
  const PlayerIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 40,
    this.iconSize = 21,
    this.active = false,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final bool active;
  final Color? color;

  @override
  State<PlayerIconButton> createState() => _PlayerIconButtonState();
}

class _PlayerIconButtonState extends State<PlayerIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final foreground = enabled
        ? (widget.active ? kPlayerAccent : (widget.color ?? Colors.white))
        : Colors.white24;
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.tooltip,
        onTap: enabled ? widget.onPressed : null,
        child: ExcludeSemantics(
          child: MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: SpringPress(
              side: widget.size,
              enabled: enabled,
              onTap: enabled ? widget.onPressed : null,
              child: Container(
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: enabled && _hovered
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.transparent,
                ),
                child: Icon(
                  widget.icon,
                  size: widget.iconSize,
                  color: foreground,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Borderless flat icon button used by the video overlay chrome.
class PlayerFlatIconButton extends StatefulWidget {
  const PlayerFlatIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 36,
    this.iconSize = 19,
    this.color,
    this.active = false,
    this.showTooltip = true,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color? color;
  final bool active;

  /// Disable inside an overlay anchored with a [CompositedTransformFollower]:
  /// Flutter's Tooltip uses OverlayPortal.overlayChildLayoutBuilder, which
  /// cannot compute its anchor transform through a RenderFollowerLayer.
  final bool showTooltip;

  @override
  State<PlayerFlatIconButton> createState() => _PlayerFlatIconButtonState();
}

class _PlayerFlatIconButtonState extends State<PlayerFlatIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final color = !enabled
        ? Colors.white24
        : widget.active
        ? kPlayerAccent
        : (widget.color ?? Colors.white);
    final button = Semantics(
      button: true,
      enabled: enabled,
      label: widget.tooltip,
      onTap: widget.onPressed,
      child: ExcludeSemantics(
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: widget.active
                    ? kPlayerAccent.withValues(alpha: 0.12)
                    : enabled && _hovered
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(widget.icon, size: widget.iconSize, color: color),
            ),
          ),
        ),
      ),
    );
    return widget.showTooltip
        ? Tooltip(message: widget.tooltip, child: button)
        : button;
  }
}

class PlayerPillButton extends StatefulWidget {
  const PlayerPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tooltip,
    this.active = false,
    this.expanded = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;
  final bool expanded;

  @override
  State<PlayerPillButton> createState() => _PlayerPillButtonState();
}

class _PlayerPillButtonState extends State<PlayerPillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final pill = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.active
                ? kPlayerAccent.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: _hovered ? 0.12 : 0.06),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: widget.expanded ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                size: 14,
                color: widget.active
                    ? kPlayerAccent
                    : Colors.white.withValues(alpha: 0.72),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: widget.active
                        ? _text
                        : _text.withValues(alpha: 0.88),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 13,
                color: Colors.white.withValues(alpha: 0.38),
              ),
            ],
          ),
        ),
      ),
    );
    final tooltip = widget.tooltip;
    final labelled = Semantics(
      button: true,
      label: tooltip ?? widget.label,
      onTap: widget.onTap,
      child: ExcludeSemantics(child: pill),
    );
    return tooltip == null
        ? labelled
        : Tooltip(message: tooltip, child: labelled);
  }
}

/// A plain floating icon for the mobile player's side rails. No surface,
/// border or highlight: only the glyph with a soft shadow so it stays legible
/// over the video, like the side controls of a native mobile player.
class PlayerSideButton extends StatelessWidget {
  const PlayerSideButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 48,
    this.iconSize = 24,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        onTap: onTap,
        child: ExcludeSemantics(
          child: SpringPress(
            side: size,
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(
                child: Icon(
                  icon,
                  size: iconSize,
                  color: Colors.white,
                  shadows: [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.75),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The portrait speed control: just the current rate as a number. Tapping it
/// cycles the common rates and the number updates in place.
class PlayerSpeedCycleButton extends StatelessWidget {
  const PlayerSpeedCycleButton({
    super.key,
    required this.speed,
    required this.onTap,
  });

  final double speed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '切换倍速',
      child: Semantics(
        button: true,
        label: '切换倍速',
        onTap: onTap,
        child: ExcludeSemantics(
          child: SpringPress(
            side: 56,
            onTap: onTap,
            child: SizedBox(
              width: 56,
              height: 44,
              child: Center(
                child: Text(
                  formatSpeed(speed),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    shadows: [
                      Shadow(
                        color: Colors.black.withValues(alpha: 0.75),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum PlayerMenuPlacement { above, below }

typedef PlayerMenuPanelBuilder = Widget Function(
  BuildContext context,
  VoidCallback close,
);

/// A pill or icon button that springs a dark settings panel out of itself.
/// The panel is anchored with a [LayerLink] so it always grows out of the
/// button, and it is clamped inside the screen.
class PlayerMenuButton extends StatefulWidget {
  const PlayerMenuButton({
    super.key,
    required this.panelBuilder,
    this.icon,
    this.label,
    this.tooltip,
    this.expanded = false,
    this.active = false,
    this.iconOnly = false,
    this.placement = PlayerMenuPlacement.above,
    this.panelWidth = 280,
  }) : assert(iconOnly ? icon != null : (icon != null && label != null));

  final PlayerMenuPanelBuilder panelBuilder;
  final IconData? icon;
  final String? label;
  final String? tooltip;
  final bool expanded;
  final bool active;
  final bool iconOnly;
  final PlayerMenuPlacement placement;
  final double panelWidth;

  @override
  State<PlayerMenuButton> createState() => _PlayerMenuButtonState();
}

class _PlayerMenuButtonState extends State<PlayerMenuButton>
    with SingleTickerProviderStateMixin {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 170),
  );

  bool _open = false;
  bool _closing = false;
  double _shiftX = 0;
  double _maxHeight = 320;

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trigger = widget.iconOnly
        ? PlayerIconButton(
            icon: widget.icon!,
            tooltip: widget.tooltip ?? widget.label ?? '',
            size: 38,
            iconSize: 20,
            active: widget.active || _open,
            onPressed: _toggleMenu,
          )
        : PlayerPillButton(
            icon: widget.icon!,
            label: widget.label!,
            tooltip: widget.tooltip,
            active: widget.active || _open,
            expanded: widget.expanded,
            onTap: _toggleMenu,
          );
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: CompositedTransformTarget(
        link: _link,
        child: Container(key: _anchorKey, child: trigger),
      ),
    );
  }

  void _toggleMenu() {
    if (_open) {
      _closeMenu();
    } else {
      _openMenu();
    }
  }

  void _openMenu() {
    if (_open) return;
    final box = _anchorKey.currentContext?.findRenderObject();
    final media = MediaQuery.of(context);
    if (box is RenderBox && box.hasSize) {
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final half = widget.panelWidth / 2;
      final minCenter = media.padding.left + 10 + half;
      final maxCenter = media.size.width - media.padding.right - 10 - half;
      var center = rect.center.dx;
      if (maxCenter >= minCenter) {
        center = center.clamp(minCenter, maxCenter);
      }
      _shiftX = center - rect.center.dx;

      final gap = 10.0;
      final available = widget.placement == PlayerMenuPlacement.above
          ? rect.top - media.padding.top - gap - 6
          : media.size.height - media.padding.bottom - rect.bottom - gap - 6;
      _maxHeight = math.max(180, math.min(available, media.size.height * 0.62));
    }
    _open = true;
    _closing = false;
    _portal.show();
    _morph.forward(from: 0);
    setState(() {});
  }

  void _closeMenu() {
    if (!_open || _closing) return;
    _closing = true;
    _morph.reverse().whenComplete(() {
      if (!mounted) return;
      if (_portal.isShowing) _portal.hide();
      setState(() {
        _open = false;
        _closing = false;
      });
    });
    setState(() {});
  }

  Widget _buildOverlay(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _morph,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final above = widget.placement == PlayerMenuPlacement.above;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeMenu,
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: above ? Alignment.topCenter : Alignment.bottomCenter,
          followerAnchor: above ? Alignment.bottomCenter : Alignment.topCenter,
          offset: Offset(_shiftX, above ? -8 : 8),
          child: FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
              alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: _maxHeight),
                child: widget.panelBuilder(context, _closeMenu),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Volume icon that reveals a vertical slider popover when clicked.
class PlayerVolumeButton extends StatefulWidget {
  const PlayerVolumeButton({
    super.key,
    required this.volume,
    required this.onChanged,
    required this.onToggleMute,
  });

  final double volume;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;

  @override
  State<PlayerVolumeButton> createState() => _PlayerVolumeButtonState();
}

class _PlayerVolumeButtonState extends State<PlayerVolumeButton>
    with SingleTickerProviderStateMixin {
  static const double _panelWidth = 68;

  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );

  bool _open = false;
  bool _closing = false;
  double _shiftX = 0;
  double? _dragVolume;

  double get _volume => (_dragVolume ?? widget.volume).clamp(0.0, 1.0);

  @override
  void didUpdateWidget(covariant PlayerVolumeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.volume != widget.volume) {
      _dragVolume = null;
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  IconData get _icon {
    if (_volume <= 0.001) return Icons.volume_off_rounded;
    if (_volume < 0.5) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _buildOverlay,
      child: CompositedTransformTarget(
        link: _link,
        child: Container(
          key: _anchorKey,
          child: PlayerFlatIconButton(
            icon: _icon,
            tooltip: '音量',
            size: 34,
            iconSize: 18,
            active: _open && !_closing,
            onPressed: _toggle,
          ),
        ),
      ),
    );
  }

  void _toggle() {
    if (_open) {
      _close();
    } else {
      _openPanel();
    }
  }

  void _openPanel() {
    if (_open) return;
    final box = _anchorKey.currentContext?.findRenderObject();
    final media = MediaQuery.of(context);
    if (box is RenderBox && box.hasSize) {
      final rect = box.localToGlobal(Offset.zero) & box.size;
      const half = _panelWidth / 2;
      final minCenter = media.padding.left + 10 + half;
      final maxCenter = media.size.width - media.padding.right - 10 - half;
      var center = rect.center.dx;
      if (maxCenter >= minCenter) {
        center = center.clamp(minCenter, maxCenter);
      }
      _shiftX = center - rect.center.dx;
    } else {
      _shiftX = 0;
    }
    _dragVolume = null;
    _closing = false;
    _open = true;
    _portal.show();
    _animation.forward(from: 0);
    setState(() {});
  }

  void _close() {
    if (!_open || _closing) return;
    _closing = true;
    setState(() {});
    _animation.reverse().whenComplete(() {
      if (!mounted) return;
      if (_portal.isShowing) _portal.hide();
      setState(() {
        _open = false;
        _closing = false;
        _dragVolume = null;
      });
    });
  }

  Widget _buildOverlay(BuildContext context) {
    final curved = CurvedAnimation(
      parent: _animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final volume = _volume;
    final muted = volume <= 0.001;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: Alignment.topCenter,
          followerAnchor: Alignment.bottomCenter,
          offset: Offset(_shiftX, -10),
          child: FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
              alignment: Alignment.bottomCenter,
              child: PlayerPanel(
                key: const ValueKey('player-volume-panel'),
                width: _panelWidth,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${(volume * 100).round()}%',
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      SizedBox(
                        width: 44,
                        height: 132,
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: SliderTheme(
                            data: playerSliderTheme(context, thumb: 5),
                            child: Slider(
                              key: const ValueKey('player-volume-slider'),
                              value: volume,
                              onChanged: (value) {
                                setState(() => _dragVolume = value);
                                widget.onChanged(value);
                              },
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      PlayerFlatIconButton(
                        icon: muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        tooltip: muted ? '取消静音' : '静音',
                        size: 30,
                        iconSize: 17,
                        showTooltip: false,
                        onPressed: widget.onToggleMute,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The dark floating surface every player menu uses.
class PlayerPanel extends StatelessWidget {
  const PlayerPanel({super.key, required this.child, this.width = 280});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _panelSurface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class PlayerPanelHeader extends StatelessWidget {
  const PlayerPanelHeader({super.key, required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: _text,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: const TextStyle(
                color: _muted,
                fontSize: 10.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

class PlayerMenuRow extends StatelessWidget {
  const PlayerMenuRow({
    super.key,
    required this.title,
    this.icon,
    this.subtitle,
    this.selected = false,
    this.onTap,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: Material(
        color: selected
            ? kPlayerAccent.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.white.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? kPlayerAccent : _muted,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? _text
                              : _text.withValues(alpha: 0.9),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1.5),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            color: _muted,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_rounded,
                    size: 17,
                    color: kPlayerAccent,
                  )
                else
                  ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrackEmpty extends StatelessWidget {
  const _TrackEmpty();
  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(14, 6, 14, 14),
      child: Text(
        '当前文件没有可切换的轨道。',
        style: TextStyle(color: _muted, fontSize: 11, height: 1.4),
      ),
    );
  }
}

String _trackDetail(VideoTrackInfo track) {
  final parts = <String>[
    if (track.language != null && track.language!.trim().isNotEmpty)
      track.language!.trim(),
    if (track.codec != null && track.codec!.trim().isNotEmpty) track.codec!,
    if (track.channels != null) '${track.channels}ch',
    if (track.isExternal) '外挂',
  ];
  return parts.join(' · ');
}

class PlayerSpeedMenu extends StatelessWidget {
  const PlayerSpeedMenu({
    super.key,
    required this.state,
    required this.onSelected,
    this.expanded = false,
  });

  final VideoEngineState state;
  final ValueChanged<double> onSelected;
  final bool expanded;

  static const _presets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context) {
    final speed = state.speed.clamp(0.25, 3.0);
    return PlayerMenuButton(
      icon: Icons.speed_rounded,
      label: formatSpeed(speed),
      tooltip: '播放速度',
      expanded: expanded,
      active: (speed - 1).abs() > 0.001,
      panelWidth: 268,
      panelBuilder: (context, close) => PlayerPanel(
        width: 268,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '播放速度',
                      style: TextStyle(
                        color: _text,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    formatSpeed(speed),
                    style: const TextStyle(
                      color: kPlayerAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              SliderTheme(
                data: playerSliderTheme(context),
                child: Slider(
                  value: speed,
                  min: 0.25,
                  max: 3,
                  divisions: 11,
                  onChanged: onSelected,
                ),
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in _presets)
                    _SpeedChip(
                      label: formatSpeed(preset),
                      selected: (speed - preset).abs() < 0.001,
                      onTap: () => onSelected(preset),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? kPlayerAccent.withValues(alpha: 0.16)
          : Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        hoverColor: Colors.white.withValues(alpha: 0.08),
        child: Container(
          width: 74,
          height: 30,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: selected ? kPlayerAccent : _text.withValues(alpha: 0.85),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class PlayerAudioMenu extends StatelessWidget {
  const PlayerAudioMenu({
    super.key,
    required this.state,
    required this.onSelected,
    this.expanded = false,
  });

  final VideoEngineState state;
  final ValueChanged<String> onSelected;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final current = state.audioTrack;
    final label = current?.label ?? '音轨';
    return PlayerMenuButton(
      icon: Icons.graphic_eq_rounded,
      label: label,
      tooltip: '音轨',
      expanded: expanded,
      active: current != null && current.id != 'auto' && current.id != 'no',
      panelWidth: 292,
      panelBuilder: (context, close) => PlayerPanel(
        width: 292,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlayerPanelHeader(
              title: '音轨',
              trailing: '${state.audioTracks.length} 条',
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 2, 0, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state.audioTracks.isEmpty)
                      const _TrackEmpty()
                    else
                      for (final track in state.audioTracks)
                        PlayerMenuRow(
                          icon: Icons.volume_up_rounded,
                          title: track.label,
                          subtitle: _trackDetail(track).isEmpty
                              ? null
                              : _trackDetail(track),
                          selected: track.id == current?.id,
                          onTap: () {
                            onSelected(track.id);
                            close();
                          },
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

class PlayerSubtitleMenu extends StatelessWidget {
  const PlayerSubtitleMenu({
    super.key,
    required this.state,
    required this.onSelected,
    this.expanded = false,
  });

  final VideoEngineState state;
  final ValueChanged<String?> onSelected;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final current = state.subtitleTrack;
    final off = current == null || current.id == 'no';
    return PlayerMenuButton(
      icon: Icons.subtitles_rounded,
      label: off ? '字幕关' : current.label,
      tooltip: '字幕',
      expanded: expanded,
      active: !off && current.id != 'auto',
      panelWidth: 292,
      panelBuilder: (context, close) => PlayerPanel(
        width: 292,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlayerPanelHeader(
              title: '字幕',
              trailing: '${state.subtitleTracks.length} 条',
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(0, 2, 0, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PlayerMenuRow(
                      icon: Icons.subtitles_off_rounded,
                      title: '关闭字幕',
                      selected: off,
                      onTap: () {
                        onSelected(null);
                        close();
                      },
                    ),
                    for (final track in state.subtitleTracks)
                      PlayerMenuRow(
                        icon: Icons.subtitles_rounded,
                        title: track.label,
                        subtitle: _trackDetail(track).isEmpty
                            ? null
                            : _trackDetail(track),
                        selected: !off && track.id == current.id,
                        onTap: () {
                          onSelected(track.id);
                          close();
                        },
                      ),
                    if (state.subtitleTracks.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(14, 6, 14, 10),
                        child: Text(
                          '该视频没有内嵌或外挂字幕。',
                          style: TextStyle(
                            color: _muted,
                            fontSize: 11,
                            height: 1.4,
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

class PlayerSeekRow extends StatelessWidget {
  const PlayerSeekRow({
    super.key,
    required this.state,
    required this.dragging,
    required this.dragPosition,
    required this.onChanged,
    required this.onSeek,
    this.compact = false,
  });

  final VideoEngineState state;
  final bool dragging;
  final Duration dragPosition;
  final ValueChanged<Duration> onChanged;
  final ValueChanged<Duration> onSeek;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final duration = state.duration;
    final max = duration?.inMilliseconds.toDouble() ?? 0;
    final current = dragging ? dragPosition : state.position;
    final value = max <= 0
        ? 0.0
        : current.inMilliseconds.clamp(0, max.toInt()).toDouble();
    final buffered = state.buffered.inMilliseconds.toDouble().clamp(0.0, max);
    final secondary = max <= 0 ? null : math.max(value, buffered);

    return SizedBox(
      height: compact ? 24 : 26,
      child: SliderTheme(
        data: playerSliderTheme(context, thumb: compact ? 5 : 5.5),
        child: Slider(
          value: value,
          max: max <= 0 ? 1 : max,
          secondaryTrackValue: secondary,
          onChanged: max <= 0
              ? null
              : (next) => onChanged(Duration(milliseconds: next.round())),
          onChangeEnd: max <= 0
              ? null
              : (next) => onSeek(Duration(milliseconds: next.round())),
        ),
      ),
    );
  }
}
