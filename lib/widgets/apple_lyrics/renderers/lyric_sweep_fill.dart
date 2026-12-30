library;

import 'dart:math' as math;
import 'dart:ui';

class LyricSweepTuning {
  LyricSweepTuning._();

  static const double featherBaselineFactor = 0.72;

  static const double featherBaselineMin = 12;

  static const double featherBaselineMax = 18;

  static const double slowWidthFactor = 0.22;

  static const double slowMin = 4.0;

  static const double slowMax = 8.0;

  static const double speedLow = 12;

  static const double speedHigh = 48;

  static const double resultMinFactor = 0.12;

  static const double resultMaxFactor = 1.20;
}

class LyricInkSpan {
  const LyricInkSpan(this.start, this.end);

  final double start;

  final double end;

  @override
  String toString() => 'LyricInkSpan($start, $end)';
}

class LyricSweepPath {
  LyricSweepPath(List<LyricInkSpan> spans) {
    final List<LyricInkSpan> ordered =
        spans
            .where((s) => s.start.isFinite && s.end.isFinite && s.end > s.start)
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));

    final List<LyricInkSpan> merged = <LyricInkSpan>[];
    for (final span in ordered) {
      if (merged.isNotEmpty && span.start <= merged.last.end) {
        final LyricInkSpan previous = merged.removeLast();
        merged.add(
          LyricInkSpan(previous.start, math.max(previous.end, span.end)),
        );
      } else {
        merged.add(span);
      }
    }
    _starts = List<double>.filled(merged.length, 0);
    _ends = List<double>.filled(merged.length, 0);
    _inkEnds = List<double>.filled(merged.length, 0);
    double advance = 0;
    for (int i = 0; i < merged.length; i++) {
      advance += merged[i].end - merged[i].start;
      _starts[i] = merged[i].start;
      _ends[i] = merged[i].end;
      _inkEnds[i] = advance;
    }
    _totalInk = advance;
  }

  late final List<double> _starts;
  late final List<double> _ends;

  late final List<double> _inkEnds;
  late final double _totalInk;

  bool get isEmpty => _starts.isEmpty;

  double get totalInk => _totalInk;

  int get spanCount => _starts.length;

  double frontX(double phase, {required double feather, bool rtl = false}) {
    if (_starts.isEmpty) return 0;
    final double directionPhase = (rtl ? 1.0 - phase : phase)
        .clamp(0.0, 1.0)
        .toDouble();
    final double f = feather.isFinite ? feather : 0.0;
    final double distance = (_totalInk + f) * directionPhase - f / 2;
    if (distance <= 0) return _starts.first + distance;
    if (distance >= _totalInk) {
      return _ends.last + distance - _totalInk;
    }

    int low = 0;
    int high = _starts.length - 1;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (distance >= _inkEnds[mid]) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final double previous = low == 0 ? 0.0 : _inkEnds[low - 1];
    return _starts[low] + distance - previous;
  }
}

double sweepFeather({
  required double fontSize,
  required double rowHeightFactor,
  required double wordWidth,
  required Duration wordDuration,
}) {
  final double baseline =
      (fontSize * rowHeightFactor * LyricSweepTuning.featherBaselineFactor)
          .clamp(
            LyricSweepTuning.featherBaselineMin,
            LyricSweepTuning.featherBaselineMax,
          )
          .toDouble();
  final double durationUs = wordDuration.inMicroseconds.toDouble();
  if (!wordWidth.isFinite ||
      wordWidth <= 0 ||
      !durationUs.isFinite ||
      durationUs <= 0) {
    return baseline;
  }
  final double slow = (wordWidth * LyricSweepTuning.slowWidthFactor)
      .clamp(
        LyricSweepTuning.slowMin,
        math.min(LyricSweepTuning.slowMax, baseline),
      )
      .toDouble();
  final double speed = (wordWidth + baseline) * 1000000 / durationUs;
  final double t =
      ((speed - LyricSweepTuning.speedLow) /
              (LyricSweepTuning.speedHigh - LyricSweepTuning.speedLow))
          .clamp(0.0, 1.0)
          .toDouble();
  final double blend = t * t * (3 - 2 * t);
  final double feather = slow + (baseline - slow) * blend;
  final double lower = fontSize * LyricSweepTuning.resultMinFactor;
  final double upper = fontSize * LyricSweepTuning.resultMaxFactor;
  return feather.clamp(lower, upper).toDouble();
}

double sweepAlphaAt(
  double front,
  double feather,
  double x, {
  bool rtl = false,
}) {
  if (!front.isFinite || !x.isFinite) return 0;
  final double f = (!feather.isFinite || feather < 1.0) ? 1.0 : feather;
  final double direction = rtl ? -1.0 : 1.0;
  return ((front - x) * direction / f + 0.5).clamp(0.0, 1.0).toDouble();
}

({List<double> stops, List<Color> colors})? sweepRampFor({
  required Rect rect,
  required double front,
  required double feather,
  required Color active,
  required Color inactive,
  required bool rtl,
}) {
  if (!rect.width.isFinite || rect.width <= 0) return null;
  if (!front.isFinite || !feather.isFinite || feather <= 0) return null;
  final double half = feather / 2;
  final double t0 = ((front - half) - rect.left) / rect.width;
  final double t1 = ((front + half) - rect.left) / rect.width;
  if (!t0.isFinite || !t1.isFinite) return null;
  if (t1 <= 0 || t0 >= 1) return null;
  final List<Color> colors = rtl
      ? <Color>[inactive, inactive, active, active]
      : <Color>[active, active, inactive, inactive];
  return (
    stops: <double>[
      0.0,
      t0.clamp(0.0, 1.0).toDouble(),
      t1.clamp(0.0, 1.0).toDouble(),
      1.0,
    ],
    colors: colors,
  );
}
