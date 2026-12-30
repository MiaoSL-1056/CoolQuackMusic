library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

const double kActiveLyricMinLightness = 0.78;

int? resolveActiveLineColorValue({
  required bool useDynamicColor,
  required Color? accentColor,
  required Color? customTextColor,
  required double mixRatio,
}) {
  if (customTextColor != null) return customTextColor.toARGB32();
  if (!useDynamicColor || accentColor == null) return null;
  final double ratio = mixRatio.isFinite ? mixRatio.clamp(0.0, 1.0) : 0.0;
  final Color mixed = Color.lerp(const Color(0xFFFFFFFF), accentColor, ratio)!;
  final HSLColor hsl = HSLColor.fromColor(mixed);
  return hsl
      .withLightness(math.max(hsl.lightness, kActiveLyricMinLightness))
      .toColor()
      .toARGB32();
}

int? lineColorOverrideValue({
  required int? activeLineColorValue,
  required int? aboveLineColorValue,
  required bool isActive,
  required bool isAboveCurrent,
}) {
  if (isActive) return activeLineColorValue;
  if (isAboveCurrent) return aboveLineColorValue;
  return null;
}
