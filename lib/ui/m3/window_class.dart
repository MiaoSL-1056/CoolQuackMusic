class M3WindowClass {
  const M3WindowClass._();

  static const double compactMax = 600;
  static const double mediumMax = 840;
  static const double expandedMax = 1200;

  static bool isCompact(double width) => width < compactMax;

  static bool isMedium(double width) =>
      width >= compactMax && width < mediumMax;

  static bool isExpanded(double width) =>
      width >= mediumMax && width < expandedMax;

  static bool isLarge(double width) => width >= expandedMax;

  static bool usesRail(double width) =>
      width >= compactMax && width < expandedMax;

  static bool usesDrawer(double width) => width >= expandedMax;

  static String name(double width) {
    if (isLarge(width)) return 'large';
    if (isExpanded(width)) return 'expanded';
    if (isMedium(width)) return 'medium';
    return 'compact';
  }
}
