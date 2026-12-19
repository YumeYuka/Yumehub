import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

/// A single frame clock for the independent oscillators in NavigationTabMotion.
/// Position is in item units, while velocity filtering and drift use logical px.
class MoeTabMotion extends ChangeNotifier {
  MoeTabMotion(TickerProvider vsync, int initial)
    : _center = _Spring(initial.toDouble()),
      _filtered = initial.toDouble() {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  final _Spring _center;
  final _lift = _Spring(0),
      _x = _Spring(1),
      _y = _Spring(1),
      _drift = _Spring(0);
  double get position => _center.value;
  double get lift => _lift.value;
  double get scaleX => _x.value;
  double get scaleY => _y.value;
  double get drift => _drift.value;
  double step = 1;
  double _filtered, _speed = 0, _acceleration = 0, _held = 0;
  bool _tracking = false, _release = false;
  Duration _previous = Duration.zero;

  void _start() {
    if (_ticker.isActive) return;
    _previous = Duration.zero;
    _ticker.start();
  }

  void move(double target, {bool tracking = false, required bool reduced}) {
    if (reduced) {
      _ticker.stop();
      _center.snap(target);
      _filtered = target;
      _speed = _acceleration = 0;
      _release = false;
      _lift.snap(0);
      _x.snap(1);
      _y.snap(1);
      _drift.snap(0);
      notifyListeners();
      return;
    }
    if (_center.target == target && _tracking == tracking) return;
    _tracking = tracking;
    _center.to(target, tracking ? .20 : .40, .85);
    _start();
  }

  void press() {
    if (_lift.target == 0) _held = 0;
    _release = false;
    _lift.to(1, .25, 1);
    _start();
  }

  void release() {
    if (_lift.target == 0) return;
    _release = true;
    _start();
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _previous).inMicroseconds / 1e6).clamp(0.0, .1);
    _previous = elapsed;
    if (dt == 0) return;
    _center.advance(dt);
    _lift.advance(dt);
    _held += dt;
    if (_release &&
        _held >= .22 &&
        (position - _center.target).abs() * step <= 8) {
      _release = false;
      _lift.to(0, .25, 1);
    }
    // Frame-rate independent low-pass filter (0.3 per 60 Hz frame).
    final alpha = 1 - math.pow(.7, dt * 60).toDouble();
    final delta = (position - _filtered) * alpha;
    _filtered += delta;
    final speed = lerpDouble(_speed, delta * step / dt, alpha)!;
    _acceleration = lerpDouble(
      _acceleration,
      (speed.abs() - _speed.abs()) / dt,
      alpha,
    )!;
    _speed = speed;
    final moving =
        _center.active ||
        (_filtered - position).abs() * step > .01 ||
        _speed.abs() > .1 ||
        _acceleration.abs() > 2;
    if (moving || _x.target != 1 || _y.target != 1) _flex(moving);
    _x.advance(dt);
    _y.advance(dt);
    _drift.advance(dt);
    if (!moving &&
        !_release &&
        !_lift.active &&
        !_x.active &&
        !_y.active &&
        !_drift.active) {
      _ticker.stop();
    }
    notifyListeners();
  }

  void _flex(bool moving) {
    final w = step + 16 * lift, h = 50 + 16 * lift;
    final size = ((math.min(w, h) - 37) / 33).clamp(0.0, 1.0);
    final response = .444 + .056 * size;
    final ratio = lerpDouble(.56, _tracking ? .90 : 1, size)!;
    final force = moving ? _acceleration / (2000 + 500 * size) : 0.0;
    double flex(double length, bool horizontal) {
      final range = (10 + 90 * size) / length;
      final lower = -math.min(.10 + .15 * size, range);
      final upper = math.min(.10 + .05 * size, range);
      final offset = force * (horizontal ? upper : lower);
      final bound = offset.clamp(lower, upper);
      final margin = (upper - lower) / 3;
      // Soft limit outside the nominal range, without a hard edge on flicks.
      return 1 +
          bound +
          margin * (2 / (1 + math.exp(-1.1 * (offset - bound) / margin)) - 1);
    }

    final x = flex(w, true);
    _x.to(x, response, ratio);
    _y.to(flex(h, false), response, ratio);
    _drift.to((1 - x) * .5 * w * _speed.sign, response, ratio);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

class _Spring {
  _Spring(this.value) : target = value;
  double value, target;
  double _time = 0;
  SpringSimulation? _simulation;
  bool get active => _simulation != null;

  void snap(double end) {
    value = target = end;
    _simulation = null;
  }

  void to(double end, double response, double ratio) {
    if (end == value && !active) return;
    final omega = 2 * math.pi / response;
    target = end;
    _simulation = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: omega * omega,
        ratio: ratio,
      ),
      value,
      target,
      _simulation?.dx(_time) ?? 0,
      tolerance: const Tolerance(distance: .0005, velocity: .005),
    );
    _time = 0;
  }

  void advance(double dt) {
    final simulation = _simulation;
    if (simulation == null) return;
    _time += dt;
    if (simulation.isDone(_time)) {
      snap(target);
    } else {
      value = simulation.x(_time);
    }
  }
}
