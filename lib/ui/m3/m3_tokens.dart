import 'package:flutter/material.dart';

abstract final class M3Shape {
  static const double none = 0;
  static const double extraSmall = 4;
  static const double small = 8;
  static const double medium = 12;
  static const double large = 16;
  static const double extraLarge = 24;

  static const double full = 999;

  static const Radius rExtraSmall = Radius.circular(extraSmall);
  static const Radius rSmall = Radius.circular(small);
  static const Radius rMedium = Radius.circular(medium);
  static const Radius rLarge = Radius.circular(large);
  static const Radius rExtraLarge = Radius.circular(extraLarge);

  static const BorderRadius cardSmall = BorderRadius.all(rMedium);

  static const BorderRadius card = BorderRadius.all(rLarge);

  static const BorderRadius sheet = BorderRadius.vertical(top: rExtraLarge);

  static const BorderRadius dialog = BorderRadius.all(rExtraLarge);

  static const StadiumBorder stadium = StadiumBorder();
}

abstract final class M3Surface {
  static Color page(ColorScheme s) => s.surface;

  static Color container(ColorScheme s) => s.surfaceContainerLow;

  static Color raised(ColorScheme s) => s.surfaceContainer;

  static Color elevated(ColorScheme s) => s.surfaceContainerHigh;

  static Color inverse(ColorScheme s) => s.inverseSurface;

  static const double elevationNone = 0;
  static const double elevationRaised = 1;
  static const double elevationFloating = 3;
  static const double elevationOverlay = 6;
}

abstract final class M3State {
  static const double hover = .08;
  static const double focus = .10;
  static const double pressed = .10;
  static const double dragged = .16;
  static const double disabledContent = .38;
  static const double disabledContainer = .12;
}

abstract final class M3Motion {
  static const Duration short1 = Duration(milliseconds: 50);
  static const Duration short2 = Duration(milliseconds: 100);
  static const Duration short4 = Duration(milliseconds: 200);
  static const Duration medium1 = Duration(milliseconds: 250);
  static const Duration medium2 = Duration(milliseconds: 300);
  static const Duration medium4 = Duration(milliseconds: 400);
  static const Duration long1 = Duration(milliseconds: 450);
  static const Duration long2 = Duration(milliseconds: 500);

  static const Curve standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve standardDecelerate = Cubic(0.0, 0.0, 0.0, 1.0);
  static const Curve standardAccelerate = Cubic(0.3, 0.0, 1.0, 1.0);
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  static const Curve spring = Curves.easeOutBack;
}
