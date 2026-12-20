import 'package:flutter/material.dart';

/// Apple 连续曲率圆角（squircle）：使用 Flutter 的 RoundedSuperellipseBorder，
/// 等价的 SwiftUI RoundedRectangle(cornerRadius:, style: .continuous)。
RoundedSuperellipseBorder squircle(
  double radius, {
  BorderSide side = BorderSide.none,
}) {
  return RoundedSuperellipseBorder(
    borderRadius: BorderRadius.circular(radius),
    side: side,
  );
}

/// ShapeDecoration 版本，供自定义 Container / 图标底板使用。
ShapeDecoration squircleDecoration({
  required double radius,
  Color? color,
  Gradient? gradient,
  BorderSide side = BorderSide.none,
  List<BoxShadow>? shadows,
}) {
  return ShapeDecoration(
    shape: squircle(radius, side: side),
    color: color,
    gradient: gradient,
    shadows: shadows,
  );
}

/// 输入框的 squircle 边框（InputBorder 只能用 InputBorder，不能直接用 ShapeBorder）。
class SquircleInputBorder extends InputBorder {
  const SquircleInputBorder({
    super.borderSide = BorderSide.none,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  final BorderRadius borderRadius;

  @override
  bool get isOutline => true;

  @override
  SquircleInputBorder copyWith({BorderSide? borderSide}) {
    return SquircleInputBorder(
      borderSide: borderSide ?? this.borderSide,
      borderRadius: borderRadius,
    );
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(borderSide.strokeInset);

  @override
  ShapeBorder scale(double t) => SquircleInputBorder(
        borderSide: borderSide.scale(t),
        borderRadius: borderRadius * t,
      );

  RoundedSuperellipseBorder _shape() =>
      RoundedSuperellipseBorder(borderRadius: borderRadius, side: borderSide);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _shape().getInnerPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _shape().getOuterPath(rect, textDirection: textDirection);

  @override
  bool get preferPaintInterior => true;

  @override
  void paintInterior(
    Canvas canvas,
    Rect rect,
    Paint paint, {
    TextDirection? textDirection,
  }) {
    _shape().paintInterior(canvas, rect, paint, textDirection: textDirection);
  }

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    _shape().paint(canvas, rect);
  }
}
