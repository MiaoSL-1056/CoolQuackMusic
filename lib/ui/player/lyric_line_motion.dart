import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/lyric_motion_style.dart';

class LyricLineMotion extends StatelessWidget {
  const LyricLineMotion({
    super.key,
    required this.style,
    required this.distance,
    required this.child,
  });

  final LyricMotionStyle style;

  final int distance;
  final Widget child;

  static const double depthMaxBlurSigma = 3.0;
  static const double depthBlurStep = 0.7;

  static double blurSigmaFor(int distance) {
    if (distance <= 0) return 0;
    return math.min(depthMaxBlurSigma, depthBlurStep * distance).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    if (style != LyricMotionStyle.depth) return child;

    final sigma = blurSigmaFor(distance);
    if (sigma <= 0.01) return child;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    );
  }
}
