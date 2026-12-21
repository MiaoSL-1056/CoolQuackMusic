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

/// 用连续曲率 squircle 替换普通圆角 BoxDecoration 的兼容包：
/// 字段与原 BoxDecoration 一致；当 borderRadius 存在、形状为矩形且边框
/// 为均匀边框时改用 RoundedSuperellipseBorder 绘制；其它情况退回原实现。
class CqSquircleDecoration extends BoxDecoration {
  const CqSquircleDecoration({
    super.color,
    super.image,
    super.border,
    super.borderRadius,
    super.boxShadow,
    super.gradient,
    super.backgroundBlendMode,
    super.shape,
  });

  bool get _usable =>
      borderRadius != null &&
      shape == BoxShape.rectangle &&
      (border == null || border!.isUniform);

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) {
    if (!_usable) return super.createBoxPainter(onChanged);
    final b = border;
    final deco = ShapeDecoration(
      color: color,
      image: image,
      gradient: gradient,
      shadows: boxShadow,
      shape: RoundedSuperellipseBorder(
        borderRadius: borderRadius!,
        side: b == null ? BorderSide.none : b.top,
      ),
    );
    return deco.createBoxPainter(onChanged);
  }

  @override
  Path getClipPath(Rect rect, TextDirection textDirection) {
    if (!_usable) return super.getClipPath(rect, textDirection);
    return RoundedSuperellipseBorder(
      borderRadius: borderRadius!,
    ).getOuterPath(rect, textDirection: textDirection);
  }
}

/// 连续曲率裁剪替代 ClipRRect：用 squircle 的圆角裁剪子组件。
class CqClipRRect extends StatelessWidget {
  const CqClipRRect({super.key, required this.borderRadius, required this.child});

  final BorderRadiusGeometry borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: ShapeBorderClipper(
        shape: RoundedSuperellipseBorder(borderRadius: borderRadius),
      ),
      child: child,
    );
  }
}
