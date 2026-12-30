import 'package:flutter/material.dart';

import 'form_factor.dart';

enum WindowWidthClass { compact, medium, expanded, large, expandedDesktop }

class AdaptiveLayout {
  const AdaptiveLayout._();

  static const double tabletMaxWidth = 800;

  static const double wideMaxWidth = 1200;

  static const double kGridStartWidth = 840;

  static bool isDesktopGridWidth(double width) =>
      isDesktopFormFactor && width >= kGridStartWidth;

  static bool isGridWidth(double width) => width >= kGridStartWidth;

  static const double kTouchSidebarStartWidth = 720;

  static bool isTouchSidebarWidth(double width) =>
      width >= kTouchSidebarStartWidth;

  static const double kGridHorizontalPadding = 32;

  static bool isTablet(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.shortestSide >= 600;
  }

  static bool isTabletByPlatform() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return false;
    final view = views.first;
    final physical = view.physicalSize;
    if (physical.isEmpty) return false;
    final size = physical / view.devicePixelRatio;
    return size.shortestSide >= 600;
  }

  static bool isUltraWide(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 1600 ||
        (size.height > 0 && size.width / size.height >= 2.5);
  }

  static double contentMaxWidthFor(BuildContext context) {
    return double.infinity;
  }

  static int gridColumnsFor(BuildContext context, {double minItemWidth = 160}) {
    final maxWidth = contentMaxWidthFor(context);
    final effectiveWidth = maxWidth == double.infinity
        ? MediaQuery.sizeOf(context).width
        : maxWidth;
    return (effectiveWidth / minItemWidth).floor().clamp(2, 8);
  }

  static WindowWidthClass widthClassFor(double width) {
    if (width >= 1600) return WindowWidthClass.expandedDesktop;
    if (width >= 1200) return WindowWidthClass.large;
    if (width >= 840) return WindowWidthClass.expanded;
    if (width >= 600) return WindowWidthClass.medium;
    return WindowWidthClass.compact;
  }

  static int gridColumnsForWidth(
    double width, {
    double minItemWidth = 200,
    int min = 2,
    int max = 6,
  }) {
    assert(minItemWidth > 0, 'minItemWidth 必须为正数');
    assert(min <= max, 'min 不能大于 max');
    if (width < kGridStartWidth) return min;
    return ((width - kGridHorizontalPadding) ~/ minItemWidth).clamp(min, max);
  }
}

class AdaptiveContentPadding extends StatelessWidget {
  const AdaptiveContentPadding({super.key, required this.child, this.maxWidth});

  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    return child;
  }
}
