import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

/// A single scalar driven by [SpringSimulation] and retargetable every frame.
///
/// [AnimationController.animateWith] restarts its ticker on each retarget, and
/// the first frame of a restarted ticker reads no elapsed time. A finger moving
/// continuously would then hold the value still, so this keeps one ticker and
/// measures each new simulation from its own start time instead.
class SpringValue extends ChangeNotifier implements ValueListenable<double> {
  SpringValue(TickerProvider vsync, double value, {this.rest = 1e-3}) {
    _ticker = vsync.createTicker(_tick);
    _value = value;
  }

  /// How close to the target counts as settled.
  final double rest;

  late final Ticker _ticker;
  double _value = 0;
  double _target = 0;
  double _now = 0;
  double _start = 0;
  SpringSimulation? _simulation;
  SpringDescription? _spring;

  @override
  double get value => _value;

  /// The value the spring is heading for, or the current value at rest.
  double get target => _simulation == null ? _value : _target;

  double get velocity => _simulation?.dx(_now - _start) ?? 0;

  double get acceleration {
    final spring = _spring;
    if (_simulation == null || spring == null) {
      return 0;
    }
    return (spring.stiffness * (_target - _value) - spring.damping * velocity) /
        spring.mass;
  }

  void springTo(double target, SpringDescription spring) {
    _simulation = SpringSimulation(
      spring,
      _value,
      target,
      velocity,
      tolerance: Tolerance(
        distance: rest,
        velocity: rest * math.sqrt(spring.stiffness / spring.mass),
      ),
    );
    _spring = spring;
    _target = target;
    if (_ticker.isActive) {
      _start = _now;
      return;
    }
    _now = _start = 0;
    _ticker.start();
  }

  void jumpTo(double value) {
    _simulation = null;
    _ticker.stop();
    _value = value;
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    _now = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    final simulation = _simulation!;
    final time = _now - _start;
    if (simulation.isDone(time)) {
      _value = _target;
      _simulation = null;
      _ticker.stop();
    } else {
      _value = simulation.x(time);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Resists an overshoot more and more, approaching [limit] without reaching it.
double rubberBand(double overshoot, double limit) {
  if (limit <= 0) {
    return 0;
  }
  final pull = 1 - 1 / (overshoot.abs() * 0.55 / limit + 1);
  return limit * pull * overshoot.sign;
}

/// tanh, used to keep a speed or a braking force inside -1..1 softly.
double softSaturate(double value) {
  final x = value.clamp(-20.0, 20.0);
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

final pressSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 311,
  ratio: 0.593,
);

final followSpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 1024,
  ratio: 0.9,
);

final trackSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 120),
);

final travelSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 400),
  bounce: 0.15,
);

final liftSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 250),
);

final settleSpring = SpringDescription.withDurationAndBounce(
  duration: const Duration(milliseconds: 500),
  bounce: 0.32,
);

final jellySpring = SpringDescription.withDampingRatio(
  mass: 1,
  stiffness: 100,
  ratio: 0.4,
);
