import 'package:flutter/material.dart';

abstract final class AppRadius {
  static const double xs = 8;
  static const double sm = 12;

  static const double sheet = 28;
  static const double md = 18;
  static const double lg = 24;
  static const double xl = 28;
  static const double xxl = 32;

  static const double pill = 32;
}

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

abstract final class AppShadow {
  static const List<BoxShadow> card = [
    BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 2)),
  ];
}

abstract final class AppDesktopTheme {
  static const double scrollbarThickness = 6;

  static const double scrollbarHoverThickness = 9;

  static const Radius scrollbarRadius = Radius.circular(3);

  static const double scrollbarCrossAxisMargin = 2;

  static const double scrollbarMainAxisMargin = 4;

  static const double scrollbarMinThumbLength = 48;

  static const Duration tooltipWaitDuration = Duration(milliseconds: 500);

  static const Duration pageTransitionDuration = Duration(milliseconds: 180);
}
