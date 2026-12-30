library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/lyric_layout.dart';

class InterludeDots {
  InterludeDots();

  static const int _targetBreatheDuration = 1500;

  static const int _enterScaleMs = 400;

  static const int _opacityHideMs = 0;

  static const int _opacityFadeMs = 200;

  static const int _exitScaleMs = 750;

  static const int _opacityFadeOutMs = 400;

  static final List<double> dotPhases = [0.0, 2 * math.pi / 3, 4 * math.pi / 3];

  static const int thresholdMs = LyricLayout.interludeThresholdMs;

  int? _startTime;
  int? _endTime;

  double _animationTimeMs = 0;

  bool _isActive = false;

  int? get startTime => _startTime;
  int? get endTime => _endTime;

  double get animationTimeMs => _animationTimeMs;

  bool get shouldRender => _isActive;

  bool get isInExitPhase {
    final start = _startTime;
    final end = _endTime;
    if (!_isActive || start == null || end == null) return false;
    return _animationTimeMs >= (end - start) - _exitScaleMs;
  }

  void setInterlude(int? startTime, int? endTime, {bool forceReset = false}) {
    if (startTime == null || endTime == null) {
      _isActive = false;
      _startTime = null;
      _endTime = null;
      _animationTimeMs = 0;
      return;
    }

    if (!forceReset &&
        _startTime == startTime &&
        _endTime == endTime &&
        _isActive) {
      return;
    }
    _startTime = startTime;
    _endTime = endTime;
    _isActive = true;

    _animationTimeMs = 0;
  }

  void clear() {
    _startTime = null;
    _endTime = null;
    _animationTimeMs = 0;
    _isActive = false;
  }

  void snapToExitPhase() {
    final start = _startTime;
    final end = _endTime;
    if (!_isActive || start == null || end == null) return;
    final double exitStartMs = ((end - start) - _exitScaleMs).toDouble();
    if (_animationTimeMs < exitStartMs) {
      _animationTimeMs = exitStartMs;
    }
  }

  bool correctDriftGently(
    int currentTimeMs, {
    double maxStepMs = 100,
    double ratio = 0.5,
  }) {
    if (isInExitPhase) return false;
    final start = _startTime;
    final end = _endTime;
    if (!_isActive || start == null || end == null) return false;
    final double realOffset = ((currentTimeMs - start).clamp(
      0,
      end - start,
    )).toDouble();
    final double delta = realOffset - _animationTimeMs;

    if (delta <= 0) return false;

    final double step = math.min(delta * ratio, maxStepMs);
    _animationTimeMs += step;
    return true;
  }

  void tick(double dt) {
    if (!_isActive) return;
    _animationTimeMs += dt * 1000;
  }

  void alignToRealTime(int currentTimeMs) {
    final start = _startTime;
    final end = _endTime;
    if (!_isActive || start == null || end == null) return;
    final int offset = (currentTimeMs - start).clamp(0, end - start);
    _animationTimeMs = offset.toDouble();
  }

  bool shouldRealignTo(int currentTimeMs, {int driftMs = 1000}) {
    final start = _startTime;
    final end = _endTime;
    if (!_isActive || start == null || end == null) return false;
    final int realOffset = (currentTimeMs - start).clamp(0, end - start);
    return (_animationTimeMs - realOffset).abs() > driftMs;
  }

  bool isInterlude(int currentTimeMs) {
    final start = _startTime;
    final end = _endTime;
    if (start == null || end == null) return false;
    return currentTimeMs >= start && currentTimeMs < end;
  }

  static double _easeOutBack(double x) {
    if (x <= 0.0) return 0.0;
    if (x >= 1.0) return 1.0;
    const double c1 = 1.70158;
    const double c3 = c1 + 1.0;
    final double t = x - 1.0;
    return 1.0 + c3 * t * t * t + c1 * t * t;
  }

  static double _easeInBack(double x) {
    if (x <= 0.0) return 0.0;
    if (x >= 1.0) return 1.0;
    const double c1 = 1.70158;
    const double c3 = c1 + 1.0;
    return c3 * x * x * x - c1 * x * x;
  }

  static double _clamp01(double x) => x.clamp(0.0, 1.0).toDouble();

  static double _clamp(double min, double value, double max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  static double _clampPositive(double x) => x < 0 ? 0 : x;

  void paintAtLineY(
    Canvas canvas,
    double startX,
    double centerY, {
    double dotRadius = 4,
    double spacing = 16,
    int colorValue = 0xFFFFFFFF,
  }) {
    if (!_isActive) return;
    final start = _startTime;
    final end = _endTime;
    if (start == null || end == null) return;

    final int interludeDuration = end - start;
    final double currentDuration = _animationTimeMs;

    if (currentDuration > interludeDuration) return;

    final int breatheDuration =
        (interludeDuration ~/
                math.max(
                  1,
                  (interludeDuration / _targetBreatheDuration).ceil(),
                ))
            .clamp(1, interludeDuration);
    double scale =
        1.0 +
        math.sin(1.5 * math.pi - (currentDuration / breatheDuration) * 2) / 20;

    if (currentDuration < _enterScaleMs) {
      scale *= _easeOutBack(currentDuration / _enterScaleMs);
    }

    double globalOpacity = 1.0;
    if (currentDuration < _opacityHideMs) {
      globalOpacity = 0;
    } else if (currentDuration < _opacityFadeMs) {
      globalOpacity *=
          (currentDuration - _opacityHideMs) /
          (_opacityFadeMs - _opacityHideMs);
    }

    final double remaining = interludeDuration - currentDuration;
    if (remaining < _exitScaleMs) {
      final double t = (_exitScaleMs - remaining) / _exitScaleMs;
      scale *= 1.0 - _easeInBack(t);
    }

    if (remaining < _opacityFadeOutMs) {
      globalOpacity *= _clamp01(remaining / _opacityFadeOutMs);
    }

    final double dotsDuration = _clampPositive(
      (interludeDuration - _exitScaleMs).toDouble(),
    );

    scale = _clampPositive(scale);
    if (scale <= 0 || globalOpacity <= 0) return;

    final double centerX = startX + spacing + dotRadius;
    final double centerY2 = centerY;

    canvas.save();
    canvas.translate(centerX, centerY2);
    canvas.scale(scale);

    for (int i = 0; i < 3; i++) {
      final double offset = i * dotsDuration / 3;
      final double t = (currentDuration - offset) * 3 / dotsDuration;
      final double dotAlpha = _clamp(0.25, t * 0.75 + 0.25, 1.0);
      final double alpha = _clamp01(globalOpacity * dotAlpha);

      if (alpha <= 0) continue;

      final double dx = (i - 1) * spacing;
      final double dy = 0.0;

      final paint = Paint()
        ..style = PaintingStyle.fill
        ..color = Color.fromRGBO(
          (colorValue >> 16) & 0xFF,
          (colorValue >> 8) & 0xFF,
          colorValue & 0xFF,
          alpha,
        );
      canvas.drawCircle(Offset(dx, dy), dotRadius, paint);
    }

    canvas.restore();
  }

  void paint(Canvas canvas, Offset center, double radius, double dotRadius) {
    paintAtLineY(
      canvas,
      center.dx,
      center.dy,
      dotRadius: dotRadius,
      spacing: radius,
    );
  }
}
