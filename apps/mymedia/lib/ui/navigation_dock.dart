import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'spring_value.dart';
import 'theme.dart';

class AppNavigationDockDestination {
  const AppNavigationDockDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// A floating pill of destinations whose selection is a lens that springs
/// between them, after the tab bar FlClash builds on top of prism_ui.
///
/// Pressing swells the bar and lifts the lens; dragging slides the lens under
/// the finger, stretches the lens wider as it gains speed, squashes it as it
/// brakes, lets it overshoot either end, and selects where it is let go.
/// The mechanics are reimplemented here on our own colors and icons.
class AppNavigationDock extends StatefulWidget {
  const AppNavigationDock({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<AppNavigationDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// The dock's total height including its shadow room and bottom safe area.
  static double insetOf(BuildContext context) =>
      8 + 62 + math.max(21, MediaQuery.viewPaddingOf(context).bottom);

  @override
  State<AppNavigationDock> createState() => _AppNavigationDockState();
}

class _AppNavigationDockState extends State<AppNavigationDock>
    with TickerProviderStateMixin {
  static const double _barHeight = 62;
  static const double _barPadding = 4;
  static const double _edgeMargin = 21;
  static const double _shadowRoom = 8;
  static const double _maxItemExtent = 86;
  static const double _minLensWidth = 84;
  static const double _pressGrowth = 1 / 8;
  static const double _maxPressGrowth = 16;
  static const double _lensGrowth = 8;
  static const double _lensMagnify = 0.16;
  static const double _jellyStretch = 0.2;
  static const double _jellySquash = 0.15;
  static const double _jellySpeed = 3;
  static const double _jellyBrake = 25;
  static const double _jellyAspect = 1.4;
  static const double _jellyRest = 3e-3;
  static const double _overdrag = 0.35;
  static const double _pullLimit = 7 / 32;
  static const double _pullStretch = 0.5;
  static const double _liftSnap = 0.975;
  static const double _liftRelease = 0.04;
  static const _flingProjection = Duration(milliseconds: 100);

  late final SpringValue _lens = SpringValue(
    this,
    widget.selectedIndex.toDouble(),
  );
  late final SpringValue _lift = SpringValue(this, 0);
  late final SpringValue _swell = SpringValue(this, 0);
  late final SpringValue _stretch = SpringValue(this, 0);
  late final SpringValue _jelly = SpringValue(this, 0, rest: _jellyRest);
  late final Listenable _motion = Listenable.merge([
    _lens,
    _lift,
    _swell,
    _stretch,
    _jelly,
  ]);

  int? _pointer;
  int? _pressedIndex;
  double _pressX = 0;
  bool _dragging = false;
  bool _dropping = false;
  VelocityTracker? _tracker;
  double _innerWidth = 0;

  int get _lastIndex => math.max(0, widget.destinations.length - 1);

  int get _selectedIndex => widget.selectedIndex.clamp(0, _lastIndex);

  ({double pitch, double lens, double inset}) _layoutOf(double span) {
    final count = widget.destinations.length;
    if (count <= 1) {
      return (
        pitch: math.max(0, span - _barPadding * 2),
        lens: span,
        inset: _barPadding,
      );
    }
    final pitch = (span - _barPadding * 2) / count;
    if (pitch + _barPadding * 2 >= _minLensWidth) {
      return (pitch: pitch, lens: pitch + _barPadding * 2, inset: _barPadding);
    }
    final lens = math.min(_minLensWidth, span);
    final closed = (span - lens) / (count - 1);
    return (pitch: closed, lens: lens, inset: (lens - closed) / 2);
  }

  @override
  void initState() {
    super.initState();
    _lens
      ..addListener(_wobble)
      ..addListener(_dropLift);
    _lift.addListener(_dropLift);
  }

  @override
  void didUpdateWidget(covariant AppNavigationDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pressedIndex == null && _lens.target != _selectedIndex) {
      _lens.springTo(_selectedIndex.toDouble(), travelSpring);
    }
  }

  @override
  void dispose() {
    _lens.dispose();
    _lift.dispose();
    _swell.dispose();
    _stretch.dispose();
    _jelly.dispose();
    super.dispose();
  }

  void _wobble() {
    final velocity = _lens.velocity;
    final braking = math.max(0.0, -_lens.acceleration * velocity.sign);
    final target =
        _jellyStretch * softSaturate(velocity.abs() / _jellySpeed) -
        _jellySquash * softSaturate(braking / _jellyBrake);
    if (target != _jelly.target) {
      _jelly.springTo(target, jellySpring);
    }
  }

  void _dropLift() {
    if (!_dropping || _pointer != null || _lift.value < _liftSnap) {
      return;
    }
    if ((_lens.target - _lens.value).abs() > _liftRelease) {
      return;
    }
    _dropping = false;
    _lift.springTo(0, liftSpring);
  }

  double _positionAt(double localX) {
    final layout = _layoutOf(_innerWidth);
    if (layout.pitch <= 0) {
      return 0;
    }
    final position = (localX - layout.inset) / layout.pitch - 0.5;
    if (position < 0) {
      return rubberBand(position, _overdrag);
    }
    if (position > _lastIndex) {
      return _lastIndex + rubberBand(position - _lastIndex, _overdrag);
    }
    return position;
  }

  int _indexAt(double position) => position.round().clamp(0, _lastIndex);

  Offset _inner(Offset local) => local - const Offset(_barPadding, _barPadding);

  void _handlePointerDown(PointerDownEvent event) {
    if (_pointer != null || event.buttons & kPrimaryButton == 0) {
      return;
    }
    _pointer = event.pointer;
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.localPosition);
    _swell.springTo(1, pressSpring);
    _press(_inner(event.localPosition));
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _tracker?.addPosition(event.timeStamp, event.localPosition);
    _slide(_inner(event.localPosition));
  }

  void _handlePointerEnd(PointerEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _pointer = null;
    final tracker = _tracker;
    _tracker = null;
    if (event is PointerUpEvent && tracker != null) {
      _fling(tracker.getVelocity().pixelsPerSecond.dx);
    }
    _release(commit: event is PointerUpEvent);
    _swell.springTo(0, pressSpring);
    _stretch.springTo(0, pressSpring);
  }

  void _press(Offset local) {
    if (widget.destinations.isEmpty) {
      return;
    }
    final index = _indexAt(_positionAt(local.dx));
    _pressedIndex = index;
    _pressX = local.dx;
    _dragging = false;
    _dropping = false;
    _lift.springTo(1, liftSpring);
    _lens.springTo(index.toDouble(), travelSpring);
  }

  void _slide(Offset local) {
    final pressed = _pressedIndex;
    if (pressed == null) {
      return;
    }
    if (!_dragging) {
      if ((local.dx - _pressX).abs() < kTouchSlop) {
        return;
      }
      _dragging = true;
    }
    final overshoot = local.dx - local.dx.clamp(0.0, _innerWidth);
    _stretch.springTo(
      rubberBand(overshoot, _barHeight * _pullLimit),
      trackSpring,
    );
    final position = _positionAt(local.dx);
    _lens.springTo(position, followSpring);
    final index = _indexAt(position);
    if (index != pressed) {
      HapticFeedback.selectionClick();
      _pressedIndex = index;
    }
  }

  void _fling(double velocityX) {
    final pressed = _pressedIndex;
    if (!_dragging || pressed == null) {
      return;
    }
    final extent = _layoutOf(_innerWidth).pitch;
    if (extent <= 0) {
      return;
    }
    final lead =
        velocityX /
        extent *
        _flingProjection.inMicroseconds /
        Duration.microsecondsPerSecond;
    final index = (_lens.target + lead)
        .round()
        .clamp(pressed - 1, pressed + 1)
        .clamp(0, _lastIndex);
    if (index != pressed) {
      HapticFeedback.selectionClick();
      _pressedIndex = index;
    }
  }

  void _release({required bool commit}) {
    final index = _pressedIndex;
    if (index == null) {
      return;
    }
    _pressedIndex = null;
    _dragging = false;
    _dropping = true;
    _lens.springTo((commit ? index : _selectedIndex).toDouble(), travelSpring);
    _dropLift();
    if (commit && index != widget.selectedIndex) {
      HapticFeedback.selectionClick();
      widget.onSelected(index);
    }
  }

  Rect _lensRect({
    required double position,
    required double stretch,
    required double pitch,
    required double lens,
    required double height,
    required double lift,
    required double inset,
  }) {
    final growth = _lensGrowth * 2 * lift;
    final lensWidth = (lens + growth) * (1 + stretch);
    final lensHeight = (height + growth) * (1 - stretch * _jellyAspect);
    return Rect.fromLTWH(
      inset + (position + 0.5) * pitch - lensWidth / 2,
      (height - lensHeight) / 2,
      lensWidth,
      lensHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = math.max(
      _edgeMargin,
      MediaQuery.viewPaddingOf(context).bottom,
    );
    return SizedBox(
      height: _shadowRoom + _barHeight + bottomInset,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          _edgeMargin,
          _shadowRoom,
          _edgeMargin,
          bottomInset,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final count = widget.destinations.length;
            final widest = count >= 5
                ? double.infinity
                : count * _maxItemExtent + _barPadding * 4;
            final barWidth = math.min(constraints.maxWidth, widest);
            return Center(
              child: SizedBox(
                width: barWidth,
                height: _barHeight,
                child: _buildBar(context, barWidth),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBar(BuildContext context, double barWidth) {
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final innerWidth = barWidth - _barPadding * 2;
    _innerWidth = innerWidth;
    final layout = _layoutOf(innerWidth);

    return AnimatedBuilder(
      animation: _motion,
      builder: (context, _) {
        final lift = _lift.value.clamp(0.0, 1.0);
        final swell =
            1 +
            _swell.value * math.min(_pressGrowth, _maxPressGrowth / _barHeight);
        final pull = _stretch.value;
        final scaleX =
            swell * (1 + pull.abs() / math.max(1, innerWidth) * _pullStretch);
        final scaleY = swell;
        final center = Offset(barWidth / 2, _barHeight / 2);

        final lensRect = _lensRect(
          position: _lens.value,
          stretch: _jelly.value,
          pitch: layout.pitch,
          lens: layout.lens,
          height: _barHeight - _barPadding * 2,
          lift: lift,
          inset: layout.inset,
        );
        final lensCenter = lensRect.center.dx;

        return Transform(
          transform: Matrix4.diagonal3Values(scaleX, scaleY, 1)
            ..setTranslationRaw(
              center.dx * (1 - scaleX) + pull,
              center.dy * (1 - scaleY),
              0,
            ),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _handlePointerDown,
              onPointerMove: _handlePointerMove,
              onPointerUp: _handlePointerEnd,
              onPointerCancel: _handlePointerEnd,
              child: DecoratedBox(
                key: const ValueKey('navigation-dock-surface'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_barHeight / 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.24 : 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.12 : 0.04),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: GlassBackground(
                        borderRadius: BorderRadius.circular(_barHeight / 2),
                      ),
                    ),
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.all(_barPadding),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: lensRect.left,
                              top: lensRect.top,
                              width: lensRect.width,
                              height: lensRect.height,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.accent.withValues(
                                    alpha: 0.12 + 0.03 * lift,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    lensRect.height / 2,
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: layout.inset,
                              ),
                              child: Row(
                                children: [
                                  for (
                                    var index = 0;
                                    index < widget.destinations.length;
                                    index++
                                  )
                                    _buildItem(
                                      context,
                                      index,
                                      layout: layout,
                                      lensCenter: lensCenter,
                                      lensWidth: lensRect.width,
                                      lift: lift,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildItem(
    BuildContext context,
    int index, {
    required ({double pitch, double lens, double inset}) layout,
    required double lensCenter,
    required double lensWidth,
    required double lift,
  }) {
    final colors = context.appColors;
    final destination = widget.destinations[index];
    final itemCenter = layout.inset + (index + 0.5) * layout.pitch;
    final reach = (lensWidth + layout.pitch) / 2;
    var overlap = (1 - (lensCenter - itemCenter).abs() / reach).clamp(0.0, 1.0);
    overlap = overlap * overlap * (3 - 2 * overlap);
    final color = Color.lerp(colors.muted, colors.accent, overlap)!;
    final scale = 1 + _lensMagnify * lift * overlap;
    final selected = index == _selectedIndex;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: destination.label,
        excludeSemantics: true,
        onTap: () => widget.onSelected(index),
        child: Center(
          child: Transform.scale(
            scale: scale,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 26,
                  height: 26,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: 1 - overlap,
                        child: Icon(destination.icon, size: 24, color: color),
                      ),
                      Opacity(
                        opacity: overlap,
                        child: Icon(
                          destination.selectedIcon,
                          size: 24,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.lerp(
                      FontWeight.w500,
                      FontWeight.w600,
                      overlap,
                    ),
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
