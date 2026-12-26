import 'dart:math' as math;
import 'dart:ui' show BlurStyle, ImageFilter, MaskFilter, PathOperation;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'spring_value.dart';
import 'theme.dart';

const _morphSeconds = 0.45;
const _cornersDelay = 0.07;
const _cornersReachPerWidth = 0.48;

final _openPlatter = SpringSimulation(
  SpringDescription.withDampingRatio(mass: 1, stiffness: 400, ratio: 0.754),
  0,
  1,
  0,
);
final _openPlatterEnd = _openPlatter.x(_morphSeconds);
final _corners = SpringSimulation(
  SpringDescription.withDampingRatio(mass: 1, stiffness: 324, ratio: 0.75),
  1,
  0,
  0,
);

/// The single hump FlClash uses to dip the platter and swirl its content as
/// the menu leaves the button.
double _riseAndFall(double time, double peak, double sharpness) {
  if (time <= 0) {
    return 0;
  }
  final x = time / peak;
  return (math.pow(x, sharpness) * math.exp(sharpness * (1 - x))).toDouble();
}

class SpringMenuItem {
  const SpringMenuItem({
    required this.label,
    required this.onTap,
    this.icon,
    this.dividerAfter = false,
    this.enabled = true,
    this.selected = false,
  });

  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final bool dividerAfter;

  /// A disabled row is dimmed and ignores taps; the menu stays open.
  final bool enabled;

  /// Single-choice menus (sorting) mark the active row with a leading check
  /// and accent text instead of its icon.
  final bool selected;
}

/// The overflow button and its menu, following the way FlClash's popup feels:
/// the card springs out of the button with a short content blur, the press
/// swells it, a drag pulls it past its edges through a rubber band, and a
/// press that slides across rows picks the row it is let go on.
class SpringMenuButton extends StatefulWidget {
  const SpringMenuButton({
    super.key,
    required this.items,
    this.tooltip = '更多',
    this.icon = Icons.more_horiz_rounded,
    this.iconColor,
    this.surface = true,
    this.buttonSize = 36,
  });

  final List<SpringMenuItem> items;
  final String tooltip;
  final IconData icon;
  final Color? iconColor;

  /// Whether the button has a floating surface of its own. Rows that already
  /// sit on a card turn it off and keep only the glyph and hit area.
  final bool surface;
  final double buttonSize;

  @override
  State<SpringMenuButton> createState() => _SpringMenuButtonState();
}

class _SpringMenuButtonState extends State<SpringMenuButton>
    with TickerProviderStateMixin {
  double get _buttonSize => widget.buttonSize;

  static const double _menuWidth = 228;
  static const double _cardPadding = 8;
  static const double _itemHeight = 44;
  static const double _dividerHeight = 17;
  static const double _cardRadius = 20;
  static const double _anchorGap = 8;
  static const double _itemRadius = 12;
  static const double _pullLimit = 7 / 32;
  static const double _pullStretch = 0.5;
  static const double _maxPressGrowth = 16;
  static const double _pressGrowth = 1 / 8;

  final OverlayPortalController _portalController = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  final GlobalKey _cardKey = GlobalKey();
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );
  late final SpringValue _buttonLift = SpringValue(this, 0);
  late final SpringValue _swell = SpringValue(this, 0);
  late final SpringValue _pullX = SpringValue(this, 0);
  late final SpringValue _pullY = SpringValue(this, 0);

  bool _open = false;
  bool _closing = false;
  bool _openUp = false;
  bool _hovered = false;
  int? _pointer;
  int? _pressedIndex;
  int? _hoverIndex;
  Offset _pressOrigin = Offset.zero;
  bool _pressMoved = false;

  double get _dividers {
    var count = 0;
    for (var index = 0; index < widget.items.length - 1; index++) {
      if (widget.items[index].dividerAfter) count++;
    }
    return count.toDouble();
  }

  double get _menuHeight =>
      _cardPadding * 2 +
      widget.items.length * _itemHeight +
      _dividers * _dividerHeight;

  @override
  void dispose() {
    _morph.dispose();
    _buttonLift.dispose();
    _swell.dispose();
    _pullX.dispose();
    _pullY.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return OverlayPortal(
      controller: _portalController,
      overlayChildBuilder: _buildOverlay,
      child: CompositedTransformTarget(
        link: _link,
        child: Tooltip(
          message: widget.tooltip,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _handleButtonDown,
              onPointerUp: _handleButtonUp,
              onPointerCancel: _handleButtonCancel,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _openMenu,
                child: AnimatedBuilder(
                  animation: _buttonLift,
                  builder: (context, child) => Transform.scale(
                    scale:
                        1 +
                        _buttonLift.value *
                            math.min(
                              _pressGrowth * 2,
                              _maxPressGrowth / _buttonSize,
                            ),
                    child: Opacity(
                      opacity: _open || _closing ? 0 : 1,
                      child: child,
                    ),
                  ),
                  child: Semantics(
                    button: true,
                    label: widget.tooltip,
                    onTap: _openMenu,
                    child: SizedBox(
                      key: _anchorKey,
                      width: _buttonSize,
                      height: _buttonSize,
                      child: ClipOval(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (widget.surface)
                              GlassBackground(
                                borderRadius: BorderRadius.circular(
                                  _buttonSize,
                                ),
                              ),
                            if (_hovered)
                              ColoredBox(
                                color: colors.text.withValues(
                                  alpha: widget.surface ? 0.05 : 0.06,
                                ),
                              ),
                            Center(
                              child: Icon(
                                widget.icon,
                                size: 19 * (_buttonSize / 36),
                                color: widget.iconColor ?? colors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _handleButtonDown(PointerDownEvent event) {
    if (event.buttons & kPrimaryButton == 0) {
      return;
    }
    _buttonLift.springTo(1, pressSpring);
    _openMenu();
  }

  void _handleButtonUp(PointerEvent event) {
    _buttonLift.springTo(0, pressSpring);
  }

  void _handleButtonCancel(PointerEvent event) {
    _buttonLift.springTo(0, pressSpring);
  }

  void _openMenu() {
    if (_open) {
      return;
    }
    final box = _anchorKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final media = MediaQuery.of(context);
      final topLimit = media.viewPadding.top + 8;
      final bottomLimit = media.size.height - media.viewPadding.bottom - 8;
      final roomBelow = rect.top - _anchorGap + _menuHeight <= bottomLimit;
      final roomAbove = rect.bottom + _anchorGap - _menuHeight >= topLimit;
      _openUp = !roomBelow && roomAbove;
    } else {
      _openUp = false;
    }
    _open = true;
    _closing = false;
    _pointer = null;
    _pressedIndex = null;
    _hoverIndex = null;
    _pullX.jumpTo(0);
    _pullY.jumpTo(0);
    _swell.jumpTo(0);
    _morph.value = 0;
    _portalController.show();
    _morph.forward(from: 0);
    setState(() {});
  }

  void _closeMenu({VoidCallback? after}) {
    if (!_open || _closing) {
      return;
    }
    _closing = true;
    _pointer = null;
    _pressedIndex = null;
    _swell.springTo(0, pressSpring);
    _pullX.springTo(0, pressSpring);
    _pullY.springTo(0, pressSpring);
    _morph
        .animateBack(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (!mounted || !_open) {
            return;
          }
          if (_portalController.isShowing) {
            _portalController.hide();
          }
          setState(() {
            _open = false;
            _closing = false;
            _hoverIndex = null;
          });
          after?.call();
        });
    setState(() {});
  }

  Widget _buildOverlay(BuildContext context) {
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final menuHeight = _menuHeight;

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _closeMenu(),
            child: const SizedBox.shrink(),
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: _openUp ? Alignment.bottomRight : Alignment.topRight,
          followerAnchor: _openUp ? Alignment.bottomRight : Alignment.topRight,
          offset: Offset(0, _openUp ? _anchorGap : -_anchorGap),
          child: AnimatedBuilder(
            animation: Listenable.merge([_morph, _swell, _pullX, _pullY]),
            builder: (context, _) {
              final clock = _morph.value.clamp(0.0, 1.0);
              final time = clock * _morphSeconds;
              final progress = (_openPlatter.x(time) / _openPlatterEnd).clamp(
                0.0,
                1.0,
              );
              final cornerProgress = _corners
                  .x(math.max(0.0, time - _cornersDelay))
                  .clamp(0.0, 1.0);
              final buttonRect = Rect.fromLTWH(
                _menuWidth - _buttonSize,
                _openUp ? menuHeight - _buttonSize - _anchorGap : _anchorGap,
                _buttonSize,
                _buttonSize,
              );
              final buttonCenter = buttonRect.center;
              final menuCenter = Offset(_menuWidth / 2, menuHeight / 2);
              final startScale = (_buttonSize * 0.41) / _menuWidth;
              final scale = startScale + (1 - startScale) * progress;
              final heightBase =
                  _menuWidth + (menuHeight - _menuWidth) * progress;
              final toCard = menuCenter.dy - buttonCenter.dy;
              final dip =
                  toCard.sign *
                  (math.min(1, toCard.abs() / 30) * 23 + 0.124 * toCard.abs()) *
                  _riseAndFall(time, 0.098, 3.3);
              final cardCenter =
                  Offset.lerp(buttonCenter, menuCenter, progress)! +
                  Offset(0, dip);
              final cardRect = Rect.fromCenter(
                center: cardCenter,
                width: _menuWidth * scale,
                height: heightBase * scale,
              );
              final radius = math.max(
                0.0,
                math.min(
                      heightBase / 2,
                      _cardRadius +
                          _menuWidth * _cornersReachPerWidth * cornerProgress,
                    ) *
                    scale,
              );
              final reveal = Curves.easeOutCubic.transform(
                ((progress - 0.3) / 0.55).clamp(0.0, 1.0),
              );
              final contentBlur =
                  4 * (1 - reveal) + 1.9 * _riseAndFall(time, 0.069, 2.1);

              final swell =
                  1 +
                  _swell.value *
                      math.min(_pressGrowth * 2, _maxPressGrowth / menuHeight);
              final pull = Offset(_pullX.value, _pullY.value);
              final scaleX =
                  swell * (1 + pull.dx.abs() / _menuWidth * _pullStretch);
              final scaleY =
                  swell * (1 + pull.dy.abs() / menuHeight * _pullStretch);

              final dropletSide = _buttonSize * (1 - 0.75 * progress);
              final sunk = Offset.lerp(buttonCenter, menuCenter, 0.25)!;
              final inner = cardRect.deflate(dropletSide / 2 + 8);
              final dropletTarget = inner.isEmpty
                  ? menuCenter
                  : Offset(
                      sunk.dx.clamp(inner.left, inner.right),
                      sunk.dy.clamp(inner.top, inner.bottom),
                    );
              final dropletCenter = Offset.lerp(
                buttonCenter,
                dropletTarget,
                progress,
              )!;
              final dropletRect = Rect.fromCenter(
                center: dropletCenter,
                width: dropletSide,
                height: dropletSide,
              );
              final gooPath = _gooPath(cardRect, radius, dropletRect, progress);
              final glassMode = GlassScope.of(context);
              final glass = glassMode != LiquidGlassMode.none;
              final tint = glass ? GlassScope.tintOf(context) : colors.surface;
              final glassBlur = GlassScope.blurOf(context);

              return SizedBox(
                width: _menuWidth,
                height: menuHeight,
                child: Transform(
                  transform: Matrix4.diagonal3Values(scaleX, scaleY, 1)
                    ..setTranslationRaw(
                      menuCenter.dx * (1 - scaleX) + pull.dx,
                      menuCenter.dy * (1 - scaleY) + pull.dy,
                      0,
                    ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _GooShadowPainter(
                              path: gooPath,
                              dark: dark,
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: ClipPath(
                          clipper: _PathClipper(gooPath),
                          child: glass
                              ? BackdropFilter(
                                  filter: ImageFilter.blur(
                                    sigmaX: glassBlur,
                                    sigmaY: glassBlur,
                                  ),
                                  child: ColoredBox(color: tint),
                                )
                              : ColoredBox(color: tint),
                        ),
                      ),
                      if (glass)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _GlassRimPainter(
                                path: gooPath,
                                dark: dark,
                                ultra: glassMode == LiquidGlassMode.ultra,
                              ),
                            ),
                          ),
                        ),
                      Positioned.fromRect(
                        rect: cardRect,
                        child: SizedBox(
                          key: _cardKey,
                          child: SizedBox(
                            key: const ValueKey('spring-menu-card'),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(radius),
                              child: FittedBox(
                                fit: BoxFit.contain,
                                child: SizedBox(
                                  width: _menuWidth,
                                  height: menuHeight,
                                  child: Opacity(
                                    opacity: reveal,
                                    child: ImageFiltered(
                                      enabled: contentBlur > 0.2,
                                      imageFilter: ImageFilter.blur(
                                        sigmaX: contentBlur,
                                        sigmaY: contentBlur,
                                      ),
                                      child: _buildMenuContent(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (progress < 0.6)
                        Positioned.fromRect(
                          rect: dropletRect,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: (1 - progress / 0.6).clamp(0.0, 1.0),
                              child: Center(
                                child: Icon(
                                  widget.icon,
                                  size: 19 * (dropletSide / _buttonSize),
                                  color: widget.iconColor ?? colors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Path _gooPath(
    Rect cardRect,
    double radius,
    Rect dropletRect,
    double progress,
  ) {
    final card = Path()
      ..addRRect(RRect.fromRectAndRadius(cardRect, Radius.circular(radius)));
    if (progress >= 0.9) {
      return card;
    }
    final droplet = Path()..addOval(dropletRect);
    final corner = Offset(
      cardRect.right - radius * 0.8,
      cardRect.top + radius * 0.8,
    );
    final delta = dropletRect.center - corner;
    final distance = delta.distance;
    if (distance < 0.5) {
      return Path.combine(PathOperation.union, card, droplet);
    }
    final direction = delta / distance;
    final normal = Offset(-direction.dy, direction.dx);
    final cardRadius = radius * 0.7;
    final dropRadius = dropletRect.width / 2;
    final waist = math.min(cardRadius, dropRadius) * 0.55;
    final mid = (corner + dropletRect.center) / 2;
    final neck = Path()
      ..moveTo(
        corner.dx + normal.dx * cardRadius,
        corner.dy + normal.dy * cardRadius,
      )
      ..quadraticBezierTo(
        mid.dx + normal.dx * waist,
        mid.dy + normal.dy * waist,
        dropletRect.center.dx + normal.dx * dropRadius,
        dropletRect.center.dy + normal.dy * dropRadius,
      )
      ..lineTo(
        dropletRect.center.dx - normal.dx * dropRadius,
        dropletRect.center.dy - normal.dy * dropRadius,
      )
      ..quadraticBezierTo(
        mid.dx - normal.dx * waist,
        mid.dy - normal.dy * waist,
        corner.dx - normal.dx * cardRadius,
        corner.dy - normal.dy * cardRadius,
      )
      ..close();
    final withDroplet = Path.combine(PathOperation.union, card, droplet);
    return Path.combine(PathOperation.union, withDroplet, neck);
  }

  Widget _buildMenuContent(BuildContext context) {
    final colors = context.appColors;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _handleMenuDown,
      onPointerMove: _handleMenuMove,
      onPointerUp: _handleMenuUp,
      onPointerCancel: _handleMenuCancel,
      child: Padding(
        padding: const EdgeInsets.all(_cardPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < widget.items.length; index++) ...[
              _buildRow(context, index, colors),
              if (widget.items[index].dividerAfter &&
                  index < widget.items.length - 1)
                const SizedBox(
                  height: _dividerHeight,
                  child: Center(
                    child: Divider(height: 1, indent: 12, endIndent: 12),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, int index, AppColors colors) {
    final item = widget.items[index];
    final enabled = item.enabled;
    final pressed = enabled && _pressedIndex == index;
    final hovered = enabled && _hoverIndex == index;
    final background = pressed
        ? colors.text.withValues(alpha: 0.12)
        : hovered
        ? colors.text.withValues(alpha: 0.06)
        : Colors.transparent;
    final foreground = enabled
        ? (item.selected ? colors.accent : colors.text)
        : colors.muted.withValues(alpha: 0.45);
    final iconColor = enabled
        ? colors.muted
        : colors.muted.withValues(alpha: 0.45);
    final leadingIcon = item.selected
        ? Icons.check_rounded
        : item.icon;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: item.selected,
      label: item.label,
      onTap: enabled ? () => _select(index) : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hoverIndex = index),
        onExit: (_) => setState(() {
          if (_hoverIndex == index) _hoverIndex = null;
        }),
        child: Container(
          height: _itemHeight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(_itemRadius),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 20,
                child: leadingIcon == null
                    ? null
                    : Icon(
                        leadingIcon,
                        size: 20,
                        color: item.selected ? colors.accent : iconColor,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: item.selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isInsideCard(Offset globalPosition) {
    final box = _cardKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) {
      return false;
    }
    return (Offset.zero & box.size).contains(box.globalToLocal(globalPosition));
  }

  int? _rowIndexAt(Offset position) {
    if (position.dx < _cardPadding || position.dx > _menuWidth - _cardPadding) {
      return null;
    }
    var y = position.dy - _cardPadding;
    if (y < 0) {
      return null;
    }
    for (var index = 0; index < widget.items.length; index++) {
      if (y < _itemHeight) {
        return index;
      }
      y -= _itemHeight;
      if (widget.items[index].dividerAfter && index < widget.items.length - 1) {
        if (y < _dividerHeight) {
          return null;
        }
        y -= _dividerHeight;
      }
    }
    return null;
  }

  void _handleMenuDown(PointerDownEvent event) {
    if (_pointer != null || event.buttons & kPrimaryButton == 0) {
      return;
    }
    _pointer = event.pointer;
    _pressOrigin = event.localPosition;
    _pressMoved = false;
    _pressedIndex = _rowIndexAt(event.localPosition);
    _swell.springTo(1, pressSpring);
  }

  void _handleMenuMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    if (!_pressMoved) {
      final slop = computeHitSlop(
        event.kind,
        MediaQuery.maybeGestureSettingsOf(context),
      );
      _pressMoved = (event.localPosition - _pressOrigin).distance > slop;
    }
    if (_pressMoved) {
      // FlClash's menus only move once a finger leaves the card, then resist
      // through a rubber band rather than stopping at a hard edge.
      final panel = Offset.zero & Size(_menuWidth, _menuHeight);
      final outside =
          event.localPosition -
          Offset(
            event.localPosition.dx.clamp(panel.left, panel.right),
            event.localPosition.dy.clamp(panel.top, panel.bottom),
          );
      final limit = math.min(_menuWidth, _menuHeight) * _pullLimit;
      _pullX.springTo(rubberBand(outside.dx, limit), trackSpring);
      _pullY.springTo(rubberBand(outside.dy, limit), trackSpring);
    }
    final index = _isInsideCard(event.position)
        ? _rowIndexAt(event.localPosition)
        : null;
    if (index != _pressedIndex) {
      if (index != null && widget.items[index].enabled) {
        HapticFeedback.selectionClick();
      }
      setState(() => _pressedIndex = index);
    }
  }

  void _handleMenuUp(PointerUpEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _pointer = null;
    _swell.springTo(0, pressSpring);
    _pullX.springTo(0, pressSpring);
    _pullY.springTo(0, pressSpring);
    final index = _isInsideCard(event.position)
        ? _rowIndexAt(event.localPosition)
        : null;
    if (index != null && widget.items[index].enabled) {
      _select(index);
    } else {
      setState(() => _pressedIndex = null);
    }
  }

  void _handleMenuCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _pointer = null;
    _swell.springTo(0, pressSpring);
    _pullX.springTo(0, pressSpring);
    _pullY.springTo(0, pressSpring);
    setState(() => _pressedIndex = null);
  }

  void _select(int index) {
    if (_closing || !widget.items[index].enabled) {
      return;
    }
    final action = widget.items[index].onTap;
    _pressedIndex = null;
    _closeMenu(after: action);
  }
}

class _PathClipper extends CustomClipper<Path> {
  const _PathClipper(this.path);

  final Path path;

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(_PathClipper oldClipper) => oldClipper.path != path;
}

class _GooShadowPainter extends CustomPainter {
  const _GooShadowPainter({required this.path, required this.dark});

  final Path path;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      path.shift(const Offset(0, 8)),
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.42 : 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15),
    );
  }

  @override
  bool shouldRepaint(_GooShadowPainter oldDelegate) =>
      oldDelegate.path != path || oldDelegate.dark != dark;
}

/// The rim and top wash of the frosted pane, drawn over the backdrop blur.
class _GlassRimPainter extends CustomPainter {
  const _GlassRimPainter({
    required this.path,
    required this.dark,
    required this.ultra,
  });

  final Path path;
  final bool dark;
  final bool ultra;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = path.getBounds();
    if (bounds.isEmpty) {
      return;
    }
    final base = dark ? Colors.white : Colors.black;
    final rimBoost = ultra ? 1.3 : 1.0;
    final rim = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        base.withValues(alpha: (dark ? 0.34 : 0.18) * rimBoost),
        base.withValues(alpha: 0.04 * rimBoost),
        base.withValues(alpha: (dark ? 0.12 : 0.08) * rimBoost),
      ],
      stops: const [0, 0.55, 1],
    ).createShader(bounds);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = rim,
    );
    canvas.save();
    canvas.clipPath(path);
    final wash = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.center,
      colors: [
        Colors.white.withValues(alpha: (dark ? 0.12 : 0.2) * (ultra ? 1.4 : 1)),
        Colors.transparent,
      ],
    ).createShader(bounds);
    canvas.drawRect(bounds, Paint()..shader = wash);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassRimPainter oldDelegate) =>
      oldDelegate.path != path ||
      oldDelegate.dark != dark ||
      oldDelegate.ultra != ultra;
}
