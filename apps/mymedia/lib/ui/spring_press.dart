import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'spring_value.dart';

final _hoverSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 260),
  bounce: 0.18,
);

/// A press that swells like FlClash's ElasticPress.
///
/// The growth is not invented: FlClash uses
/// `min(1 / 8 * 2, 16 / longestSide)` of the button, pressed with a
/// stiffness-311 / ratio-0.593 spring. A quick tap is allowed to finish
/// rising before it pops back, which is what gives the button its springy
/// feel. Hover lifts it part way on desktop.
class SpringPress extends StatefulWidget {
  const SpringPress({
    super.key,
    required this.side,
    required this.child,
    this.onTap,
    this.enabled = true,
  });

  /// The longest side of the button at rest, in logical pixels.
  final double side;
  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  State<SpringPress> createState() => _SpringPressState();
}

class _SpringPressState extends State<SpringPress>
    with TickerProviderStateMixin {
  late final SpringValue _lift = SpringValue(this, 0);
  late final SpringValue _hover = SpringValue(this, 0);
  int? _pointer;
  bool _releasing = false;

  @override
  void initState() {
    super.initState();
    _lift.addListener(_settle);
  }

  @override
  void dispose() {
    _lift.dispose();
    _hover.dispose();
    super.dispose();
  }

  void _handleDown(PointerDownEvent event) {
    if (!widget.enabled ||
        widget.onTap == null ||
        _pointer != null ||
        event.buttons & kPrimaryButton == 0) {
      return;
    }
    _pointer = event.pointer;
    _releasing = false;
    _lift.springTo(1, pressSpring);
  }

  void _handleUp(PointerEvent event) {
    if (event.pointer != _pointer) {
      return;
    }
    _pointer = null;
    _releasing = true;
    _settle();
  }

  void _handleHover(bool entered) {
    _hover.springTo(entered ? 0.4 : 0, _hoverSpring);
  }

  void _settle() {
    if (!_releasing || _lift.value < 0.975) {
      return;
    }
    _releasing = false;
    _lift.springTo(0, pressSpring);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: enabled ? (_) => _handleHover(true) : null,
      onExit: enabled ? (_) => _handleHover(false) : null,
      child: Listener(
        behavior: HitTestBehavior.deferToChild,
        onPointerDown: _handleDown,
        onPointerUp: _handleUp,
        onPointerCancel: _handleUp,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? widget.onTap : null,
          child: AnimatedBuilder(
            animation: Listenable.merge([_lift, _hover]),
            builder: (context, child) {
              final lift = _lift.value + (1 - _lift.value) * _hover.value;
              final side = math.max(widget.side, 1);
              final growth = math.min(0.25, 16 / side);
              return Transform.scale(scale: 1 + lift * growth, child: child);
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
