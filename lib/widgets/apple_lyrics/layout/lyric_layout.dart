import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';
import 'lyric_preferences.dart';
import 'package:coolquack_music/core/utils/lyric_wrap_plan.dart';

class LyricLayout {
  LyricLayout._();

  static const double minReadableFontSize = 12;

  static const double minThinWeightReadableFontSize = 13;

  static const int thinWeightBoundary = 400;

  static double clampReadableFontSize(double size, {int? fontWeightValue}) {
    final weight = fontWeightValue ?? LyricPreferences.instance.fontWeightValue;
    final floor = weight < thinWeightBoundary
        ? minThinWeightReadableFontSize
        : minReadableFontSize;
    return size < floor ? floor : size;
  }

  static double fontSize(BuildContext context) {
    return clampReadableFontSize(LyricPreferences.instance.fontSize);
  }

  static double get lineHeight =>
      LyricPreferences.instance.lineHeightMultiplier;

  static String? get fontFamily =>
      LyricPreferences.instance.effectiveFontFamily;

  static FontWeight get fontWeight => LyricPreferences.instance.fontWeight;

  static EdgeInsets linePadding(double fontSize) {
    return EdgeInsets.symmetric(
      vertical: fontSize * 0.4,
      horizontal: fontSize * 1.0,
    );
  }

  static double lineGap(double fontSize) => fontSize * 0.3;

  static const double wrapLineHeightFactor = 0.8;

  static double maxLineWidth(double viewportWidth, double fontSize) {
    final sidePadding = fontSize * 1.0;
    final w = viewportWidth - sidePadding * 2;
    return w > 0 ? w : 0;
  }

  static double lineHeightForRows(double mainLineHeight, int rowCount) =>
      rowCount <= 1
      ? mainLineHeight
      : mainLineHeight + (rowCount - 1) * mainLineHeight * wrapLineHeightFactor;

  static TextStyle mainStyle(double fontSize) => TextStyle(
    fontSize: fontSize,
    height: lineHeight,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
  );

  static TextStyle auxStyle(double fontSize) => TextStyle(
    fontSize: translationFontSize(fontSize),
    height: translationLineHeight,
    fontFamily: fontFamily,
    fontWeight: fontWeight,
  );

  static bool get softEdgeAntiAlias =>
      LyricPreferences.instance.softEdgeAntiAlias;

  static double softEdgeSigma(double fontSize) =>
      (fontSize * 0.02).clamp(0.35, 1.0);

  static double softEdgePad(double fontSize) => softEdgeSigma(fontSize) * 3;

  static TextStyle paintStyle({
    required double fontSize,
    required double height,
    required Color color,
    double? softSigma,
  }) {
    final TextStyle base = TextStyle(
      fontSize: fontSize,
      height: height,
      fontFamily: fontFamily,
      fontWeight: fontWeight,
    );
    if (!softEdgeAntiAlias) return base.copyWith(color: color);
    return base.copyWith(
      foreground: Paint()
        ..color = color
        ..isAntiAlias = true
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          softSigma ?? softEdgeSigma(fontSize),
        ),
    );
  }

  static double measureLineHeight(
    LyricLine line,
    double fontSize,
    double mainLineHeight,
    double maxWidth, {
    bool showTranslation = false,
  }) {
    if (maxWidth <= 0 || line.text.isEmpty) return mainLineHeight;

    final LyricWrapPlan plan = LyricWrapPlanner.forLine(
      line,
      mainStyle(fontSize),
      maxWidth,
      balanced: LyricPreferences.instance.lineBalance,
    );
    double mainHeight = lineHeightForRows(mainLineHeight, plan.rowCount);

    if (showTranslation) {
      final auxText =
          LyricPreferences.instance.displayMode == LyricDisplayMode.roma
          ? line.roma
          : line.translation;
      mainHeight += auxSubHeight(
        fontSize,
        measureAuxRows(auxText, fontSize, maxWidth),
      );
    }
    return mainHeight;
  }

  static double translationFontSize(double fontSize) {
    return clampReadableFontSize(fontSize * 0.7);
  }

  static const double translationLineHeight = 1.5;

  static double auxSubHeight(double fontSize, int rows) {
    if (rows <= 0) return 0;
    final trans = translationFontSize(fontSize);
    return rows * trans * translationLineHeight + trans * 0.3;
  }

  static double auxGap(double fontSize) => translationFontSize(fontSize) * 0.3;

  static double blurPivotShiftMain({
    required double auxSubHeight,
    required double auxProgress,
  }) => auxSubHeight * auxProgress / 2;

  static double blurPivotShiftAux({
    required double mainHeight,
    required double auxSubHeight,
    required double auxProgress,
    required double auxGap,
  }) => -(mainHeight / 2 + auxGap) + auxSubHeight * (1 - auxProgress) / 2;

  static int measureAuxRows(String? auxText, double fontSize, double maxWidth) {
    if (auxText == null || auxText.isEmpty) return 0;
    final LyricWrapPlan plan = LyricWrapPlanner.forText(
      auxText,
      auxStyle(fontSize),
      maxWidth,
      balanced: LyricPreferences.instance.lineBalance,
    );
    return plan.rowCount < 1 ? 1 : plan.rowCount;
  }

  static const double translationOpacity = 0.5;

  static const double blurBakedAlpha = 0.5;

  static const double blurAuxBakedAlpha = blurBakedAlpha * translationOpacity;

  static const double _sublineFlipHalfTurn = math.pi / 2;

  static const double sublineFlipRemainPower = 0.5;

  static const double sublineFlipSettleCut = 0.15;

  static const double sublineFlipPerspective = 0.006;

  static double sublineFlipAngle(double expand, {required bool exiting}) {
    final double p = expand.clamp(0.0, 1.0);

    final double q = 1.0 - p;

    final double t = ((q - sublineFlipSettleCut) / (1.0 - sublineFlipSettleCut))
        .clamp(0.0, 1.0);
    final double remaining = math.pow(t, sublineFlipRemainPower).toDouble();
    return exiting
        ? _sublineFlipHalfTurn * remaining
        : -_sublineFlipHalfTurn * remaining;
  }

  static Offset sublineFlipAnchor({
    required double transX,
    required double sublineWidth,
    required double transY,
    required double sublineHeight,
    required bool exiting,
  }) {
    return Offset(
      transX + sublineWidth / 2,
      exiting ? transY : transY + sublineHeight,
    );
  }

  static Matrix4 sublineFlipMatrix({
    required double angle,
    required Offset anchor,
    double perspective = sublineFlipPerspective,
  }) {
    final Matrix4 rot = Matrix4.identity()
      ..setEntry(3, 2, perspective)
      ..rotateX(angle);
    return Matrix4.translationValues(anchor.dx, anchor.dy, 0)
      ..multiply(rot)
      ..multiply(Matrix4.translationValues(-anchor.dx, -anchor.dy, 0));
  }

  static const double backgroundLineOpacity = 0.4;

  static const double backgroundLineFontScale = 0.7;

  static const double activeScale = 1.0;

  static const double _minEffectiveInactiveScale = 0.01;

  static double get inactiveScale {
    final raw = LyricPreferences.instance.inactiveScale;
    return raw < _minEffectiveInactiveScale ? _minEffectiveInactiveScale : raw;
  }

  static double blurRenderScale({required bool enableScale}) =>
      enableScale ? inactiveScale : activeScale;

  static const double backgroundActiveScale = 1.0;

  static const double backgroundInactiveScale = 0.75;

  static const Alignment scaleOrigin = Alignment.centerLeft;

  static const Alignment scaleOriginDuet = Alignment.centerRight;

  static int textColorValue = 0xFFFFFFFF;

  static int get textRed => (textColorValue >> 16) & 0xFF;
  static int get textGreen => (textColorValue >> 8) & 0xFF;
  static int get textBlue => textColorValue & 0xFF;

  static const int backgroundColorValue = 0x59000000;

  static const double currentBrightAlpha = 1.0;

  static const double currentDarkAlpha = 0.2;

  static double get playedOpacity => LyricPreferences.instance.playedOpacity;

  static double get unplayedOpacity =>
      LyricPreferences.instance.unplayedOpacity;

  static double get alphaBase => unplayedOpacity * 0.5;

  static double brightAlphaFor(double factor) {
    final double f = factor.clamp(0.0, 1.0).toDouble();
    return alphaBase + f * (playedOpacity - alphaBase);
  }

  static double darkAlphaFor(double factor) {
    final double f = factor.clamp(0.0, 1.0).toDouble();
    return alphaBase + f * (unplayedOpacity - alphaBase);
  }

  static double get aboveLineAlpha => playedOpacity * 0.5;

  static double factorFor(double scale) {
    final double denom = activeScale - inactiveScale;
    if (denom.abs() < 1e-9) return 1.0;
    return ((scale - inactiveScale) / denom).clamp(0.0, 1.0).toDouble();
  }

  static double blurOpacityScaleFor({required bool isAbove}) {
    final prefs = LyricPreferences.instance;
    final double targetAlpha = isAbove
        ? prefs.playedOpacity * 0.5
        : prefs.unplayedOpacity * 0.5;
    return (targetAlpha / blurBakedAlpha).clamp(0.0, 1.0).toDouble();
  }

  static const double attackSpeed = 50.0;

  static const double releaseSpeed = 7.0;

  static const double alphaEpsilon = 0.001;

  static double get alignPosition => LyricPreferences.instance.alignPosition;

  static const double overscanPx = 300;

  static const int interludeThresholdMs = 4000;

  static const int interludeEarlyEndMs = 250;

  static const double clickThresholdPx = 10;

  static const int autoReturnMs = 3500;

  static const double scaleSpringMass = 2;

  static const double scaleSpringDamping = 25;

  static const double scaleSpringStiffness = 100;

  static const double bgScaleSpringMass = 1;

  static const double bgScaleSpringDamping = 20;

  static const double bgScaleSpringStiffness = 50;

  static const double posYSeekingStiffness = 90;

  static const double posYSeekingDamping = 15;

  static const double posYNormalStiffnessMin = 110;

  static const double posYNormalStiffnessMax = 140;

  static const int posYNormalIntervalMinMs = 100;

  static const int posYNormalIntervalMaxMs = 800;

  static double posYNormalStiffness(int intervalMs) {
    final clamped = intervalMs
        .clamp(posYNormalIntervalMinMs, posYNormalIntervalMaxMs)
        .toDouble();
    final ratio = math.pow(1 - (clamped - 100) / 700, 0.2).toDouble();
    return posYNormalStiffnessMin +
        ratio * (posYNormalStiffnessMax - posYNormalStiffnessMin);
  }

  static double posYNormalDamping(double stiffness) {
    return math.sqrt(stiffness) * 2.2;
  }
}
