import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

abstract final class MonetColor {
  static const Color fallbackSeed = Color(0xFF6399FC);

  static const Map<String, int> monaiLight = <String, int>{
    'primary': 0xFF6750A4,
    'onPrimary': 0xFFFFFFFF,
    'primaryContainer': 0xFFEADDFF,
    'onPrimaryContainer': 0xFF21005D,
    'secondary': 0xFF625B71,
    'onSecondary': 0xFFFFFFFF,
    'secondaryContainer': 0xFFE8DEF8,
    'onSecondaryContainer': 0xFF1D192B,
    'tertiary': 0xFF7D5260,
    'onTertiary': 0xFFFFFFFF,
    'tertiaryContainer': 0xFFFFD8E4,
    'onTertiaryContainer': 0xFF31111D,
    'error': 0xFFB3261E,
    'onError': 0xFFFFFFFF,
    'surface': 0xFFFFFBFE,
    'onSurface': 0xFF1C1B1F,
    'surfaceVariant': 0xFFE7E0EC,
    'onSurfaceVariant': 0xFF49454F,
    'outline': 0xFF79747E,
    'outlineVariant': 0xFFCAC4D0,
  };

  static const Map<String, int> monaiDark = <String, int>{
    'primary': 0xFFD0BCFF,
    'onPrimary': 0xFF381E72,
    'primaryContainer': 0xFF4F378B,
    'onPrimaryContainer': 0xFFEADDFF,
    'secondary': 0xFFCCC2DC,
    'onSecondary': 0xFF332D41,
    'secondaryContainer': 0xFF4A4458,
    'onSecondaryContainer': 0xFFE8DEF8,
    'tertiary': 0xFFEFB8C8,
    'onTertiary': 0xFF492532,
    'tertiaryContainer': 0xFF633B48,
    'onTertiaryContainer': 0xFFFFD8E4,
    'error': 0xFFF2B8B5,
    'onError': 0xFF601410,
    'surface': 0xFF1C1B1F,
    'onSurface': 0xFFE6E1E5,
    'surfaceVariant': 0xFF49454F,
    'onSurfaceVariant': 0xFFCAC4D0,
    'outline': 0xFF938F99,
    'outlineVariant': 0xFF49454F,
  };

  static ColorScheme officialScheme(Brightness brightness) {
    final m = brightness == Brightness.dark ? monaiDark : monaiLight;
    Color c(String k) => Color(m[k]!);
    return ColorScheme(
      brightness: brightness,
      primary: c('primary'),
      onPrimary: c('onPrimary'),
      primaryContainer: c('primaryContainer'),
      onPrimaryContainer: c('onPrimaryContainer'),
      secondary: c('secondary'),
      onSecondary: c('onSecondary'),
      secondaryContainer: c('secondaryContainer'),
      onSecondaryContainer: c('onSecondaryContainer'),
      tertiary: c('tertiary'),
      onTertiary: c('onTertiary'),
      tertiaryContainer: c('tertiaryContainer'),
      onTertiaryContainer: c('onTertiaryContainer'),
      error: c('error'),
      onError: c('onError'),
      surface: c('surface'),
      onSurface: c('onSurface'),
      surfaceContainerHighest: c('surfaceVariant'),
      onSurfaceVariant: c('onSurfaceVariant'),
      outline: c('outline'),
      outlineVariant: c('outlineVariant'),
    );
  }

  static ColorScheme schemeFromSeed(
    Color seed, {
    Brightness brightness = Brightness.light,
    DynamicSchemeVariant variant = DynamicSchemeVariant.tonalSpot,
    double contrastLevel = 0.0,
  }) {
    return ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: variant,
      contrastLevel: contrastLevel,
    );
  }

  static Color? seedFromPixels(
    Uint8List rgba,
    int width,
    int height, {
    int sampleSide = 64,
  }) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return null;
    }
    final hist = <int, _Bucket>{};
    final stepX = math.max(1, width ~/ sampleSide);
    final stepY = math.max(1, height ~/ sampleSide);
    for (var y = 0; y < height; y += stepY) {
      for (var x = 0; x < width; x += stepX) {
        final i = (y * width + x) * 4;
        final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2], a = rgba[i + 3];
        if (a < 128) continue;
        final key = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);
        final bucket = hist.putIfAbsent(key, () => _Bucket());
        bucket.add(r, g, b);
      }
    }
    if (hist.isEmpty) return null;

    _Bucket? best;
    var bestScore = -1.0;
    for (final bucket in hist.values) {
      final c = bucket.average();
      final hsv = HSVColor.fromColor(c);

      if (hsv.value < 0.12 || hsv.value > 0.94) continue;
      if (hsv.saturation < 0.10) continue;
      final score = bucket.count * (0.45 + hsv.saturation);
      if (score > bestScore) {
        bestScore = score;
        best = bucket;
      }
    }
    if (best == null) return null;

    final raw = best.average();

    final hct = Hct.fromInt(raw.value);
    return Color(Hct.from(hct.hue, math.max(hct.chroma, 24), 40).toInt());
  }

  static Color? fromSystemAccent(List<int>? systemColors) {
    if (systemColors == null || systemColors.isEmpty) return null;
    return Color(systemColors.first);
  }
}

class _Bucket {
  int count = 0;
  int r = 0, g = 0, b = 0;

  void add(int rr, int gg, int bb) {
    count++;
    r += rr;
    g += gg;
    b += bb;
  }

  Color average() => Color.fromARGB(
    255,
    (r / count).round(),
    (g / count).round(),
    (b / count).round(),
  );
}
