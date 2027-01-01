import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Dual-spring "liquid thumb" physics engine ported from `IconRecolorLiquid`
/// (`rust/iconcore/src/motion.rs`).
///
/// Independent damped springs drive the left and right edges (`leadK > trailK`),
/// creating natural stretch-in-flight, landing squash, velocity glow, and
/// rubber-band resistance at bar edges.
class LiquidThumbEngine extends ChangeNotifier {
  LiquidThumbEngine({
    required int count,
    int selected = 0,
    double stiffnessScale = 1.0,
    double dampingScale = 1.0,
  }) : _count = math.max(1, count),
       _stiffnessScale = stiffnessScale.clamp(0.4, 2.5),
       _dampingScale = dampingScale.clamp(0.4, 2.5) {
    final s = selected.clamp(0, _count - 1);
    _selected = s;
    _left = s.toDouble();
    _right = (s + 1).toDouble();
    _targetLeft = _left;
    _targetRight = _right;
  }

  // Base spring constants from `IconRecolorLiquid/rust/iconcore/src/motion.rs`
  static const double _leadK = 250.0;
  static const double _leadZ = 0.80;
  static const double _trailK = 180.0;
  static const double _trailZ = 0.70;
  static const double _dragLeadK = 1400.0;
  static const double _dragLeadZ = 0.95;
  static const double _dragTrailK = 700.0;
  static const double _dragTrailZ = 0.85;
  static const double _maxSubStep = 1.0 / 240.0;

  int _count;
  int _selected = 0;
  double _stiffnessScale;
  double _dampingScale;

  double _left = 0.0;
  double _right = 1.0;
  double _vLeft = 0.0;
  double _vRight = 0.0;
  double _targetLeft = 0.0;
  double _targetRight = 1.0;

  bool _dragging = false;
  bool _pressed = false;
  double _pressEnv = 0.0;
  double _glow = 0.0;
  double _scaleY = 1.0;
  double _speed = 0.0;
  bool _settled = true;

  int get count => _count;
  int get selected => _selected;
  double get left => _left;
  double get right => _right;
  double get scaleY => _scaleY;
  double get glow => _glow;
  double get press => _pressEnv;
  double get speed => _speed;
  bool get isSettled => _settled;
  bool get isDragging => _dragging;

  /// Updates slot count and theme spring stiffness/damping multipliers.
  void configure({
    required int count,
    double? stiffnessScale,
    double? dampingScale,
  }) {
    final nextCount = math.max(1, count);
    if (stiffnessScale != null) {
      _stiffnessScale = stiffnessScale.clamp(0.4, 2.5);
    }
    if (dampingScale != null) {
      _dampingScale = dampingScale.clamp(0.4, 2.5);
    }
    if (nextCount != _count) {
      _count = nextCount;
      _selected = _selected.clamp(0, _count - 1);
      _left = _selected.toDouble();
      _right = (_selected + 1).toDouble();
      _targetLeft = _left;
      _targetRight = _right;
      _vLeft = 0;
      _vRight = 0;
      _settled = true;
      notifyListeners();
    }
  }

  /// Moves target slot to [index].
  void select(int index, {bool snap = false}) {
    final next = index.clamp(0, _count - 1);
    _selected = next;
    _dragging = false;
    _targetLeft = next.toDouble();
    _targetRight = (next + 1).toDouble();
    if (snap) {
      _left = _targetLeft;
      _right = _targetRight;
      _vLeft = 0;
      _vRight = 0;
      _scaleY = 1.0;
      _glow = 0.0;
      _speed = 0.0;
      _settled = true;
    } else {
      _settled = false;
    }
    notifyListeners();
  }

  /// Sets finger press state on the bar.
  void setPressed(bool pressed) {
    if (_pressed == pressed) return;
    _pressed = pressed;
    _settled = false;
    notifyListeners();
  }

  /// Updates dragged center position in slot units (`0..count`).
  void drag(double centerInSlots) {
    _dragging = true;
    final clamped = _rubberBand(centerInSlots, 0.5, _count - 0.5);
    _targetLeft = clamped - 0.5;
    _targetRight = clamped + 0.5;
    _settled = false;
    notifyListeners();
  }

  /// Releases drag and returns the nearest snapped slot index.
  int release() {
    _dragging = false;
    final center = 0.5 * (_left + _right) - 0.5;
    // Account for flick inertia.
    final vCenter = 0.5 * (_vLeft + _vRight);
    final projected = center + vCenter * 0.06;
    final next = projected.round().clamp(0, _count - 1);
    select(next);
    return next;
  }

  /// Advances simulation by [dtSeconds] (sub-stepped <= 1/240s for stability).
  /// Returns `true` if still active and another frame is needed.
  bool step(double dtSeconds) {
    final dt = dtSeconds.clamp(0.0, 0.05);
    if (dt <= 0) return !_settled;

    final steps = math.max(1, (dt / _maxSubStep).ceil());
    final h = dt / steps;

    for (var i = 0; i < steps; i++) {
      _subStep(h);
    }

    final width = math.max(0.35, _right - _left);
    // Area-preserving vertical squash on stretch + subtle press compression.
    final stretchRatio = (width - 1.0).clamp(-0.3, 1.4);
    final rawScaleY =
        1.0 -
        0.10 * stretchRatio.clamp(0.0, 1.0) +
        0.06 * (-stretchRatio).clamp(0.0, 0.3) +
        0.04 * _pressEnv;
    _scaleY = rawScaleY.clamp(0.84, 1.10);

    _speed = 0.5 * (_vLeft.abs() + _vRight.abs());
    final targetGlow = ((_speed / 3.2).clamp(0.0, 1.0) * 0.85 +
            (_dragging ? 0.35 : 0.0) +
            _pressEnv * 0.25)
        .clamp(0.0, 1.0);
    final glowAlpha = 1.0 - math.exp(-dt * (targetGlow > _glow ? 18.0 : 9.0));
    _glow += (targetGlow - _glow) * glowAlpha;

    final posErr = (_left - _targetLeft).abs() + (_right - _targetRight).abs();
    final velMag = _vLeft.abs() + _vRight.abs();
    final pressTarget = (_pressed || _dragging) ? 1.0 : 0.0;
    final envErr = (_pressEnv - pressTarget).abs() + _glow;

    if (!_dragging &&
        !_pressed &&
        posErr < 0.0008 &&
        velMag < 0.004 &&
        envErr < 0.005) {
      _left = _targetLeft;
      _right = _targetRight;
      _vLeft = 0.0;
      _vRight = 0.0;
      _scaleY = 1.0;
      _glow = 0.0;
      _pressEnv = 0.0;
      _speed = 0.0;
      _settled = true;
    } else {
      _settled = false;
    }

    notifyListeners();
    return !_settled;
  }

  void _subStep(double h) {
    final movingRight = (_targetLeft + _targetRight) >= (_left + _right);

    final baseLeadK = (_dragging ? _dragLeadK : _leadK) * _stiffnessScale;
    final baseTrailK = (_dragging ? _dragTrailK : _trailK) * _stiffnessScale;
    final baseLeadZ = ((_dragging ? _dragLeadZ : _leadZ) * _dampingScale).clamp(
      0.35,
      1.4,
    );
    final baseTrailZ = ((_dragging ? _dragTrailZ : _trailZ) * _dampingScale)
        .clamp(0.30, 1.4);

    final kLeft = movingRight ? baseTrailK : baseLeadK;
    final zLeft = movingRight ? baseTrailZ : baseLeadZ;
    final kRight = movingRight ? baseLeadK : baseTrailK;
    final zRight = movingRight ? baseLeadZ : baseTrailZ;

    final cLeft = 2.0 * zLeft * math.sqrt(kLeft);
    final cRight = 2.0 * zRight * math.sqrt(kRight);

    final aLeft = -kLeft * (_left - _targetLeft) - cLeft * _vLeft;
    final aRight = -kRight * (_right - _targetRight) - cRight * _vRight;

    _vLeft += aLeft * h;
    _vRight += aRight * h;
    _left += _vLeft * h;
    _right += _vRight * h;

    // Enforce minimum pill width so edges never cross.
    const minWidth = 0.65;
    if (_right - _left < minWidth) {
      final mid = 0.5 * (_left + _right);
      _left = mid - minWidth * 0.5;
      _right = mid + minWidth * 0.5;
    }

    final pressTarget = (_pressed || _dragging) ? 1.0 : 0.0;
    final envRate = pressTarget > _pressEnv ? 22.0 : 12.0;
    _pressEnv += (pressTarget - _pressEnv) * (1.0 - math.exp(-h * envRate));
  }

  /// Rubber-band clamping outside `[lo, hi]` via `0.35 * tanh(|over|/0.35)`.
  static double _rubberBand(double x, double lo, double hi) {
    if (x < lo) {
      final over = lo - x;
      return lo - 0.35 * _tanh(over / 0.35);
    }
    if (x > hi) {
      final over = x - hi;
      return hi + 0.35 * _tanh(over / 0.35);
    }
    return x;
  }

  static double _tanh(double x) {
    if (x > 10.0) return 1.0;
    if (x < -10.0) return -1.0;
    final e2x = math.exp(2.0 * x);
    return (e2x - 1.0) / (e2x + 1.0);
  }
}
