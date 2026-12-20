import 'package:flutter/material.dart';

/// Design tokens ported from Moriafly/SaltUI (Apache-2.0):
/// SaltColors, SaltShapes, SaltTextStyles, SaltDimens and GlassStyles.
/// Kept in one place so CoolQuack follows Salt Player instead of inventing values.
class SaltTokens {
  const SaltTokens._();

  // SaltColors.defaultLight()/defaultDark()
  static const lightHighlight = Color(0xFF0470E6);
  static const lightText = Color(0xFF1E1715);
  static const lightSubText = Color(0xFF8C8C8C);
  static const lightBackground = Color(0xFFF3F3F3);
  static const lightSubBackground = Color(0x80FFFFFF);
  static const lightPopup = Color(0xFFFFFFFF);

  static const darkHighlight = Color(0xFF0088FF);
  static const darkText = Color(0xFFEBEEF1);
  static const darkSubText = Color(0xBFE1E6EB);
  static const darkBackground = Color(0xFF000000);
  static const darkSubBackground = Color(0x18FFFFFF);
  static const darkPopup = Color(0xFF303030);

  // GlassStyles tones.
  static const glassLightTint = Color(0x4DFFFFFF);
  static const glassDarkTint = Color(0x3D666666);
  static const glassBlur = 16.0;

  // SaltShapesDefaults (Android): 8 / 16 / 24.
  static const cornerSmall = 8.0;
  static const cornerMedium = 16.0;
  static const cornerLarge = 24.0;

  // SaltTextStyles default: main 16, sub 12, large title 24 semibold.
  static const textMain = 16.0;
  static const textSub = 12.0;
  static const textLargeTitle = 24.0;
}
