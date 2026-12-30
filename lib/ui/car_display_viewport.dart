import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class CarDisplayViewport extends StatelessWidget {
  const CarDisplayViewport({
    super.key,
    required this.scale,
    required this.marginTop,
    required this.marginBottom,
    required this.child,
  }) : assert(scale > 0, 'scale 必须为正数');

  final double scale;

  final double marginTop;

  final double marginBottom;

  final Widget child;

  static Widget maybe({
    required bool enabled,
    required double scale,
    required double marginTop,
    required double marginBottom,
    required Widget child,
  }) {
    final active =
        enabled && (scale != 1.0 || marginTop > 0 || marginBottom > 0);
    if (!active) return child;
    return CarDisplayViewport(
      scale: scale,
      marginTop: marginTop,
      marginBottom: marginBottom,
      child: child,
    );
  }

  @visibleForTesting
  static MediaQueryData virtualMediaQuery(
    MediaQueryData real, {
    required double scale,
    required double marginTop,
    required double marginBottom,
  }) {
    assert(scale > 0, 'scale 必须为正数');
    final double s = scale;
    final double innerHeight = math.max(
      0.0,
      real.size.height - marginTop - marginBottom,
    );
    final Size size = Size(real.size.width / s, innerHeight / s);

    double consume(double inset, double margin) =>
        math.max(0.0, inset - margin) / s;

    final EdgeInsets viewPadding = EdgeInsets.fromLTRB(
      real.viewPadding.left / s,
      consume(real.viewPadding.top, marginTop),
      real.viewPadding.right / s,
      consume(real.viewPadding.bottom, marginBottom),
    );
    final EdgeInsets viewInsets = EdgeInsets.fromLTRB(
      real.viewInsets.left / s,
      math.max(0.0, real.viewInsets.top - marginTop) / s,
      real.viewInsets.right / s,
      consume(real.viewInsets.bottom, marginBottom),
    );
    final EdgeInsets padding = EdgeInsets.fromLTRB(
      math.max(0.0, viewPadding.left - viewInsets.left),
      math.max(0.0, viewPadding.top - viewInsets.top),
      math.max(0.0, viewPadding.right - viewInsets.right),
      math.max(0.0, viewPadding.bottom - viewInsets.bottom),
    );

    return real.copyWith(
      size: size,
      devicePixelRatio: real.devicePixelRatio * s,
      padding: padding,
      viewPadding: viewPadding,
      viewInsets: viewInsets,
      systemGestureInsets: EdgeInsets.fromLTRB(
        real.systemGestureInsets.left / s,
        real.systemGestureInsets.top / s,
        real.systemGestureInsets.right / s,
        real.systemGestureInsets.bottom / s,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData real = MediaQuery.of(context);
    return _CarDisplayViewport(
      scale: scale,
      marginTop: marginTop,
      marginBottom: marginBottom,
      child: MediaQuery(
        data: virtualMediaQuery(
          real,
          scale: scale,
          marginTop: marginTop,
          marginBottom: marginBottom,
        ),
        child: child,
      ),
    );
  }
}

class _CarDisplayViewport extends SingleChildRenderObjectWidget {
  const _CarDisplayViewport({
    required this.scale,
    required this.marginTop,
    required this.marginBottom,
    required super.child,
  });

  final double scale;
  final double marginTop;
  final double marginBottom;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderCarDisplayViewport(
      scale: scale,
      marginTop: marginTop,
      marginBottom: marginBottom,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderCarDisplayViewport renderObject,
  ) {
    renderObject
      ..scale = scale
      ..marginTop = marginTop
      ..marginBottom = marginBottom;
  }
}

class _RenderCarDisplayViewport extends RenderProxyBox {
  _RenderCarDisplayViewport({
    required double scale,
    required double marginTop,
    required double marginBottom,
  }) : _scale = scale,
       _marginTop = marginTop,
       _marginBottom = marginBottom;

  double _scale;
  double _marginTop;
  double _marginBottom;
  final Matrix4 _transform = Matrix4.identity();

  double get scale => _scale;
  set scale(double value) {
    assert(value > 0, 'scale 必须为正数');
    if (_scale == value) return;
    _scale = value;
    markNeedsLayout();
  }

  double get marginTop => _marginTop;
  set marginTop(double value) {
    if (_marginTop == value) return;
    _marginTop = value;
    markNeedsLayout();
  }

  double get marginBottom => _marginBottom;
  set marginBottom(double value) {
    if (_marginBottom == value) return;
    _marginBottom = value;
    markNeedsLayout();
  }

  void _updateTransform() {
    _transform.setIdentity();
    _transform.setEntry(0, 0, _scale);
    _transform.setEntry(1, 1, _scale);
    _transform.setEntry(1, 3, _marginTop);
  }

  @override
  void performLayout() {
    final BoxConstraints constraints = this.constraints;
    assert(
      constraints.hasBoundedWidth && constraints.hasBoundedHeight,
      'CarDisplayViewport 需要有限约束（应挂在 MaterialApp.builder 或整屏容器下）',
    );
    final Size available =
        constraints.hasBoundedWidth && constraints.hasBoundedHeight
        ? constraints.biggest
        : size;
    final double innerWidth = math.max(0.0, available.width / _scale);
    final double innerHeight = math.max(
      0.0,
      (available.height - _marginTop - _marginBottom) / _scale,
    );
    size = available;
    _updateTransform();
    child?.layout(
      BoxConstraints.tight(Size(innerWidth, innerHeight)),
      parentUsesSize: true,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    if (!_scale.isFinite || _scale <= 0) return;
    final Matrix4 transform = Matrix4.copy(_transform);
    context.pushTransform(needsCompositing, offset, transform, super.paint);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (!_scale.isFinite || _scale <= 0) return false;
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (BoxHitTestResult result, Offset position) {
        return super.hitTestChildren(result, position: position);
      },
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_transform);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('scale', _scale));
    properties.add(DoubleProperty('marginTop', _marginTop));
    properties.add(DoubleProperty('marginBottom', _marginBottom));
  }
}
