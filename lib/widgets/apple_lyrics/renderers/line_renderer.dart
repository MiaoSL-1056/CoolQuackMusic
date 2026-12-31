library;

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/widgets.dart';

import '../layout/duet_layout.dart';
import '../layout/lyric_layout.dart';
import '../layout/lyric_preferences.dart';
import 'package:coolquack_music/core/utils/lyric_wrap_plan.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/aux_text_image.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';

class LineRenderer {
  LineRenderer();

  bool _isActive = false;

  double _currentAlpha = LyricLayout.darkAlphaFor(0.0);

  double _targetAlpha = LyricLayout.darkAlphaFor(0.0);

  double _auxBaseAlpha = LyricLayout.darkAlphaFor(0.0);

  bool _isConverged = true;

  bool _isExitFading = false;

  double _exitRate = _exitFadeSpeed;

  static const double _exitFadeSpeed = 6.7;

  final TextPainter _painter = TextPainter(textDirection: TextDirection.ltr);

  final TextPainter _translationPainter = TextPainter(
    textDirection: TextDirection.ltr,
  );

  int _lastMultiLineRowCount = 0;

  LyricWrapPlan? _lastAuxPlan;

  bool _auxLayoutStale = false;

  final Paint _auxImagePaint = Paint()..filterQuality = FilterQuality.low;

  @visibleForTesting
  static int debugFlipImageDraws = 0;

  double _lastAuxTextAlpha = -1;
  double _lastAuxFontSize = -1;
  double _lastAuxMaxWidth = -1;
  double _lastAuxLineHeight = -1;
  FontWeight _lastAuxWeight = FontWeight.normal;
  String? _lastAuxFamily;
  int _lastAuxColorValue = -1;
  DuetAlignment _lastAuxAlignment = DuetAlignment.defaultAlign;
  bool _lastAuxSoftEdge = false;

  double translationExpand = 0.0;

  double translationFade = 0.0;

  bool translationExiting = false;

  double _lastSetAlpha = -1;

  double _lastSetMaxWidth = -1;

  int _lastTextColorValue = -1;

  double _lastSetLineHeight = -1;

  FontWeight _lastFontWeight = FontWeight.normal;

  bool _lastSoftEdge = false;

  int? _activeColorValue;

  LyricLine? _boundLine;

  DuetAlignment _lastAlignment = DuetAlignment.defaultAlign;

  final List<_RowSlot> _rowSlots = <_RowSlot>[];

  @visibleForTesting
  int debugRowLayoutCount = 0;

  bool _lastIsActive = false;
  double _lastScale = double.nan;
  double _lastBlurFade = double.nan;
  bool _lastBlurActive = false;
  int? _lastActiveColorValue;

  double _lastPlayedOpacity = -1;
  double _lastUnplayedOpacity = -1;

  bool _lastIsAboveCurrent = false;

  ui.Image? _staticImage;
  String? _staticSig;
  bool _staticBaking = false;
  bool _staticUnavailable = false;
  double _staticLogicalW = 0;
  double _staticLogicalH = 0;
  double _staticPadX = 0;
  double _staticPadY = 0;

  double _staticX = 0;
  final Paint _staticPaint = Paint();

  double devicePixelRatio = 1.0;

  VoidCallback? onStaticImageReady;

  void invalidateStaticImage() {
    _staticImage?.dispose();
    _staticImage = null;
    _staticSig = null;
    _staticUnavailable = false;
    _staticBaking = false;
  }

  bool tryPaintLineStatic(
    Canvas canvas,
    Offset offset,
    LyricLine line,
    double fontSize, {
    double maxWidth = double.infinity,
    DuetAlignment alignment = DuetAlignment.defaultAlign,
    double viewportWidth = 0,
    LyricWrapPlan? wrapPlan,
    int? colorValue,
  }) {
    if (line.text.isEmpty || !_isConverged) return false;
    final LyricWrapPlan plan =
        wrapPlan ??
        LyricWrapPlanner.forLine(
          line,
          LyricLayout.mainStyle(fontSize),
          maxWidth,
          balanced: LyricPreferences.instance.lineBalance,
        );
    if (plan.isMultiLine) return false;
    final int textColorValue = colorValue ?? LyricLayout.textColorValue;
    final String sig =
        '${line.text}|$fontSize|$maxWidth|$viewportWidth|${alignment.index}'
        '|${LyricLayout.fontWeight.value}|${LyricLayout.lineHeight}'
        '|${LyricLayout.fontFamily}|${LyricLayout.softEdgeAntiAlias}'
        '|${plan.rowCount}';
    final ui.Image? image = _staticImage;
    if (image == null || sig != _staticSig) {
      _maybeBakeStaticImage(
        line,
        fontSize,
        maxWidth: maxWidth,
        alignment: alignment,
        viewportWidth: viewportWidth,
        plan: plan,
        sig: sig,
        leftPadding: offset.dx,
      );
      return false;
    }
    _staticPaint.colorFilter = ColorFilter.mode(
      Color.fromRGBO(
        (textColorValue >> 16) & 0xFF,
        (textColorValue >> 8) & 0xFF,
        textColorValue & 0xFF,
        _currentAlpha.clamp(0.0, 1.0),
      ),
      BlendMode.srcIn,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(
        _staticX - _staticPadX,
        offset.dy - _staticPadY,
        _staticLogicalW,
        _staticLogicalH,
      ),
      _staticPaint,
    );
    return true;
  }

  void _maybeBakeStaticImage(
    LyricLine line,
    double fontSize, {
    required double maxWidth,
    required DuetAlignment alignment,
    required double viewportWidth,
    required LyricWrapPlan plan,
    required String sig,
    required double leftPadding,
  }) {
    if (_staticBaking || _staticUnavailable) return;
    if (devicePixelRatio <= 0 || viewportWidth <= 0) return;
    if (_staticImage != null) {
      _staticImage!.dispose();
      _staticImage = null;
    }
    _staticSig = sig;
    _staticBaking = true;
    unawaited(
      _bakeStaticImage(
        line,
        fontSize,
        maxWidth: maxWidth,
        alignment: alignment,
        viewportWidth: viewportWidth,
        plan: plan,
        sig: sig,
        leftPadding: leftPadding,
      ),
    );
  }

  Future<void> _bakeStaticImage(
    LyricLine line,
    double fontSize, {
    required double maxWidth,
    required DuetAlignment alignment,
    required double viewportWidth,
    required LyricWrapPlan plan,
    required String sig,
    required double leftPadding,
  }) async {
    try {
      final double rowH = LyricLayout.lineHeightForRows(
        fontSize * LyricLayout.lineHeight,
        plan.rowCount,
      );

      final double pad = fontSize * 0.25;
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: line.text,
          style: LyricLayout.paintStyle(
            color: const Color(0xFFFFFFFF),
            fontSize: fontSize,
            height: LyricLayout.lineHeight,
          ),
        ),
        textDirection: TextDirection.ltr,
      );

      painter.layout(maxWidth: double.infinity);
      final double textW = painter.width;
      final double logicalW = textW + pad * 2;
      final double logicalH = rowH + pad * 2;
      final double dpr = _staticBakeRatio(logicalW, logicalH);
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas bakeCanvas = Canvas(recorder);
      bakeCanvas.scale(dpr);

      _staticX = _alignX(alignment, leftPadding, textW, viewportWidth);
      painter.paint(bakeCanvas, Offset(pad, pad));
      painter.dispose();
      final ui.Image image = await recorder.endRecording().toImage(
        (logicalW * dpr).ceil().clamp(1, 8192),
        (logicalH * dpr).ceil().clamp(1, 8192),
      );
      if (!_staticBaking || _staticSig != sig) {
        image.dispose();
        return;
      }
      _staticImage?.dispose();
      _staticImage = image;
      _staticLogicalW = logicalW;
      _staticLogicalH = logicalH;
      _staticPadX = pad;
      _staticPadY = pad;
      onStaticImageReady?.call();
    } catch (_) {
      _staticUnavailable = true;
    } finally {
      _staticBaking = false;
    }
  }

  double _staticBakeRatio(double logicalW, double logicalH) {
    final double dpr = devicePixelRatio.clamp(1.0, 3.0);
    final double longest = max(logicalW, logicalH);
    if (longest <= 0) return dpr;
    return min(dpr, 8192.0 / longest);
  }

  double get currentAlpha => _currentAlpha;

  bool get isActive => _isActive;

  bool get isConverged => _isConverged;

  bool get isExitFading => _isExitFading;

  @visibleForTesting
  double get targetAlpha => _targetAlpha;

  double get auxBaseAlpha => _auxBaseAlpha;

  @visibleForTesting
  int get lastPaintedTextColorValue => _lastTextColorValue;

  void setLineState({
    required bool isActive,
    required double scale,
    double blurFade = 1.0,
    bool blurActive = true,
    int? activeColorValue,
    bool isAboveCurrent = false,
  }) {
    final double playedOpacity = LyricPreferences.instance.playedOpacity;
    final double unplayedOpacity = LyricPreferences.instance.unplayedOpacity;
    if (isActive == _lastIsActive &&
        scale == _lastScale &&
        blurFade == _lastBlurFade &&
        blurActive == _lastBlurActive &&
        activeColorValue == _lastActiveColorValue &&
        playedOpacity == _lastPlayedOpacity &&
        unplayedOpacity == _lastUnplayedOpacity &&
        isAboveCurrent == _lastIsAboveCurrent) {
      return;
    }
    _lastIsActive = isActive;
    _lastScale = scale;
    _lastBlurFade = blurFade;
    _lastBlurActive = blurActive;
    _lastActiveColorValue = activeColorValue;
    _lastPlayedOpacity = playedOpacity;
    _lastUnplayedOpacity = unplayedOpacity;
    _lastIsAboveCurrent = isAboveCurrent;

    _isActive = isActive;
    _activeColorValue = activeColorValue;
    final double factor = LyricLayout.factorFor(scale);

    final double dynamicDark = isAboveCurrent
        ? LyricLayout.aboveLineAlpha
        : LyricLayout.darkAlphaFor(factor);
    final double dynamicBright = LyricLayout.brightAlphaFor(factor);

    _auxBaseAlpha = isActive ? dynamicBright : dynamicDark;

    final double effectiveFade = blurActive ? blurFade : 0.0;
    final double newTargetAlpha = isActive
        ? dynamicBright
        : dynamicDark * (1.0 - effectiveFade);

    if ((newTargetAlpha - _targetAlpha).abs() > 1e-6) {
      _isConverged = false;
    }
    _targetAlpha = newTargetAlpha;
  }

  void beginExitFadeFrom(double value, {double? rate}) {
    _exitRate = rate ?? _exitFadeSpeed;
    _currentAlpha = value;
    _isConverged = false;
    _isExitFading = true;
    _lastScale = double.nan;
  }

  void tick(double dt) {
    if (dt <= 0) return;
    if (_isConverged) return;

    final double speed = _isExitFading
        ? _exitRate
        : (_targetAlpha >= _currentAlpha
              ? LyricLayout.attackSpeed
              : (_lastBlurActive ? 24.0 : LyricLayout.releaseSpeed));
    final double decay = 1.0 - exp(-speed * dt);
    double next = _currentAlpha + (_targetAlpha - _currentAlpha) * decay;

    if ((next - _targetAlpha).abs() < LyricLayout.alphaEpsilon) {
      next = _targetAlpha;
      _isExitFading = false;
    }

    _isConverged = (next - _currentAlpha).abs() < 1e-6;
    _currentAlpha = next;
  }

  void paintLine(
    Canvas canvas,
    Offset offset,
    LyricLine line,
    double fontSize, {
    double maxWidth = double.infinity,
    DuetAlignment alignment = DuetAlignment.defaultAlign,
    double viewportWidth = 0,
    LyricWrapPlan? wrapPlan,
    LyricWrapPlan? auxPlan,
    AuxTextImage? auxImage,
  }) {
    if (line.text.isEmpty) return;

    final bool balanced = LyricPreferences.instance.lineBalance;
    final LyricWrapPlan plan =
        wrapPlan ??
        LyricWrapPlanner.forLine(
          line,
          LyricLayout.mainStyle(fontSize),
          maxWidth,
          balanced: balanced,
        );

    final int textColorValue = _activeColorValue ?? LyricLayout.textColorValue;
    final int textRed = (textColorValue >> 16) & 0xFF;
    final int textGreen = (textColorValue >> 8) & 0xFF;
    final int textBlue = textColorValue & 0xFF;

    final bool colorChanged = textColorValue != _lastTextColorValue;
    final bool lineChanged = !identical(_boundLine, line);

    if (lineChanged) {
      _debugLogWrap(line, fontSize, maxWidth, plan);
    }

    final bool alignChanged = _lastAlignment != alignment;

    final bool fontWeightChanged = LyricLayout.fontWeight != _lastFontWeight;

    final bool lineHeightChanged = LyricLayout.lineHeight != _lastSetLineHeight;

    final bool softEdgeChanged = LyricLayout.softEdgeAntiAlias != _lastSoftEdge;
    if (lineChanged ||
        (_currentAlpha - _lastSetAlpha).abs() > 0.001 ||
        maxWidth != _lastSetMaxWidth ||
        colorChanged ||
        alignChanged ||
        fontWeightChanged ||
        lineHeightChanged ||
        softEdgeChanged) {
      _painter.text = TextSpan(
        text: line.text,
        style: LyricLayout.paintStyle(
          color: Color.fromRGBO(textRed, textGreen, textBlue, _currentAlpha),
          fontSize: fontSize,
          height: LyricLayout.lineHeight,
        ),
      );

      _painter.layout(
        maxWidth: plan.isMultiLine
            ? (maxWidth == double.infinity ? double.infinity : maxWidth)
            : double.infinity,
      );
      _lastSetAlpha = _currentAlpha;
      _lastSetMaxWidth = maxWidth;
      _lastTextColorValue = textColorValue;
      _boundLine = line;
      _lastAlignment = alignment;
      _lastFontWeight = LyricLayout.fontWeight;
      _lastSetLineHeight = LyricLayout.lineHeight;
      _lastSoftEdge = LyricLayout.softEdgeAntiAlias;
    }

    final bool isMultiLine = plan.isMultiLine;
    if (!isMultiLine) {
      final double x = _alignX(
        alignment,
        offset.dx,
        _painter.width,
        viewportWidth,
      );
      _painter.paint(canvas, Offset(x, offset.dy));

      _lastMultiLineRowCount = 0;
    } else {
      _paintMultiLineAligned(
        canvas,
        offset,
        plan,
        fontSize,
        alignment,
        viewportWidth,
        textColorValue,
      );
    }

    final auxText =
        LyricPreferences.instance.displayMode == LyricDisplayMode.roma
        ? line.roma
        : line.translation;
    final double transAlpha =
        _auxBaseAlpha * LyricLayout.translationOpacity * translationFade;
    if (transAlpha > 0.001 && auxText != null && auxText.isNotEmpty) {
      final transFontSize = LyricLayout.translationFontSize(fontSize);

      final double flipAngle = LyricLayout.sublineFlipAngle(
        translationExpand,
        exiting: translationExiting,
      );
      final AuxTextImage? flipImage =
          (auxImage != null && (flipAngle != 0 || translationExpand < 0.999))
          ? auxImage
          : null;

      final double mainHeight = LyricLayout.lineHeightForRows(
        fontSize * LyricLayout.lineHeight,
        _lastMultiLineRowCount > 0 ? _lastMultiLineRowCount : plan.rowCount,
      );

      final LyricWrapPlan resolvedAuxPlan =
          auxPlan ??
          LyricWrapPlanner.forText(
            auxText,
            LyricLayout.auxStyle(fontSize),
            maxWidth,
            balanced: balanced,
          );
      final bool auxRelayout =
          _auxLayoutStale ||
          !identical(resolvedAuxPlan, _lastAuxPlan) ||
          (transAlpha - _lastAuxTextAlpha).abs() > 0.001 ||
          transFontSize != _lastAuxFontSize ||
          maxWidth != _lastAuxMaxWidth ||
          LyricLayout.translationLineHeight != _lastAuxLineHeight ||
          LyricLayout.fontWeight != _lastAuxWeight ||
          LyricLayout.fontFamily != _lastAuxFamily ||
          textColorValue != _lastAuxColorValue ||
          alignment != _lastAuxAlignment ||
          LyricLayout.softEdgeAntiAlias != _lastAuxSoftEdge;

      if (flipImage == null && auxRelayout) {
        _translationPainter.text = TextSpan(
          text: resolvedAuxPlan.rowTexts.join('\n'),
          style: LyricLayout.paintStyle(
            color: Color.fromRGBO(textRed, textGreen, textBlue, transAlpha),
            fontSize: transFontSize,
            height: LyricLayout.translationLineHeight,
          ),
        );
        _translationPainter.layout(
          maxWidth: maxWidth == double.infinity ? double.infinity : maxWidth,
        );
        _auxLayoutStale = false;
        _lastAuxPlan = resolvedAuxPlan;
        _lastAuxTextAlpha = transAlpha;
        _lastAuxFontSize = transFontSize;
        _lastAuxMaxWidth = maxWidth;
        _lastAuxLineHeight = LyricLayout.translationLineHeight;
        _lastAuxWeight = LyricLayout.fontWeight;
        _lastAuxFamily = LyricLayout.fontFamily;
        _lastAuxColorValue = textColorValue;
        _lastAuxAlignment = alignment;
        _lastAuxSoftEdge = LyricLayout.softEdgeAntiAlias;
      } else if (flipImage != null) {
        _auxLayoutStale = true;
      }
      final double subH = LyricLayout.auxSubHeight(
        fontSize,
        resolvedAuxPlan.rowCount,
      );
      final double transY =
          offset.dy +
          mainHeight +
          transFontSize * 0.3 +
          subH * (translationExpand - 1.0);

      final double sublineWidth = flipImage?.width ?? _translationPainter.width;
      final double sublineHeight =
          flipImage?.height ?? _translationPainter.height;
      final double transX = _alignX(
        alignment,
        offset.dx,
        sublineWidth,
        viewportWidth,
      );

      if (flipImage == null) {
        _translationPainter.textAlign = _duetToTextAlign(alignment);
      }
      _paintTranslation(
        canvas,
        Offset(transX, transY),
        angle: flipAngle,
        sublineWidth: sublineWidth,
        sublineHeight: sublineHeight,
        colorValue: textColorValue,
        alpha: transAlpha,
        image: flipImage,
      );
    }
  }

  void _paintTranslation(
    Canvas canvas,
    Offset at, {
    required double angle,
    required double sublineWidth,
    required double sublineHeight,
    required int colorValue,
    required double alpha,
    AuxTextImage? image,
  }) {
    if (image == null && angle == 0) {
      _translationPainter.paint(canvas, at);
      return;
    }
    final bool transformed = angle != 0;
    if (transformed) {
      final Offset anchor = LyricLayout.sublineFlipAnchor(
        transX: at.dx,
        sublineWidth: sublineWidth,
        transY: at.dy,
        sublineHeight: sublineHeight,
        exiting: translationExiting,
      );
      canvas.save();
      canvas.transform(
        LyricLayout.sublineFlipMatrix(angle: angle, anchor: anchor).storage,
      );
    }
    if (image != null) {
      debugFlipImageDraws++;

      _auxImagePaint.colorFilter = ColorFilter.mode(
        Color.fromRGBO(
          (colorValue >> 16) & 0xFF,
          (colorValue >> 8) & 0xFF,
          colorValue & 0xFF,
          alpha.clamp(0.0, 1.0),
        ),
        BlendMode.srcIn,
      );
      canvas.drawImageRect(
        image.image,
        Rect.fromLTWH(
          0,
          0,
          image.image.width.toDouble(),
          image.image.height.toDouble(),
        ),

        Rect.fromLTWH(
          at.dx - image.pad,
          at.dy - image.pad,
          image.width + image.pad * 2,
          image.height + image.pad * 2,
        ),
        _auxImagePaint,
      );
    } else {
      _translationPainter.paint(canvas, at);
    }
    if (transformed) canvas.restore();
  }

  void _debugLogWrap(
    LyricLine line,
    double fontSize,
    double maxWidth,
    LyricWrapPlan plan,
  ) {
    if (!kDebugMode) return;
    final StringBuffer sb = StringBuffer();
    sb.write(
      '[LyricWrap] LR hasWord=${line.hasWordTiming} '
      'text="${line.text}" maxW=${maxWidth.toStringAsFixed(1)} fs=$fontSize',
    );
    if (line.hasWordTiming) {
      sb.write(' planRows=${plan.rowCount} starts=${plan.rowStarts}');
      sb.write(' rows=${plan.rowTexts.map((t) => '"$t"').join(' ')}');
    } else {
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: line.text,
          style: TextStyle(
            fontSize: fontSize,
            height: LyricLayout.lineHeight,
            fontFamily: LyricLayout.fontFamily,
            fontWeight: LyricLayout.fontWeight,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);
      sb.write(' tpRows=${tp.computeLineMetrics().length}');
      tp.dispose();
    }
    // ignore: avoid_print
    if (kDebugMode) print(sb.toString());
  }

  void _paintMultiLineAligned(
    Canvas canvas,
    Offset offset,
    LyricWrapPlan plan,
    double fontSize,
    DuetAlignment alignment,
    double viewportWidth,
    int textColorValue,
  ) {
    final int textRed = (textColorValue >> 16) & 0xFF;
    final int textGreen = (textColorValue >> 8) & 0xFF;
    final int textBlue = textColorValue & 0xFF;

    final List<String> rowTexts = plan.rowTexts;

    final double mainLineHeight = fontSize * LyricLayout.lineHeight;
    final double wrapLineHeight =
        mainLineHeight * LyricLayout.wrapLineHeightFactor;
    _lastMultiLineRowCount = rowTexts.length;
    final int rgb = (textRed << 16) | (textGreen << 8) | textBlue;
    final FontWeight weight = LyricLayout.fontWeight;
    final String? family = LyricLayout.fontFamily;
    final bool softEdge = LyricLayout.softEdgeAntiAlias;

    while (_rowSlots.length < rowTexts.length) {
      _rowSlots.add(_RowSlot());
    }
    for (int i = 0; i < rowTexts.length; i++) {
      final bool isFirstRow = i == 0;

      final double rowHeight = isFirstRow
          ? LyricLayout.lineHeight
          : LyricLayout.lineHeight * LyricLayout.wrapLineHeightFactor;
      final _RowSlot slot = _rowSlots[i];

      final bool needLayout =
          slot.text != rowTexts[i] ||
          slot.fontSize != fontSize ||
          slot.rowHeight != rowHeight ||
          slot.weight != weight ||
          slot.family != family ||
          slot.rgb != rgb ||
          slot.softEdge != softEdge ||
          (slot.alpha - _currentAlpha).abs() > 0.001;
      if (needLayout) {
        slot.painter.text = TextSpan(
          text: rowTexts[i],
          style: LyricLayout.paintStyle(
            color: Color.fromRGBO(textRed, textGreen, textBlue, _currentAlpha),
            fontSize: fontSize,
            height: rowHeight,
          ),
        );
        slot.painter.layout(maxWidth: double.infinity);
        debugRowLayoutCount++;
        slot
          ..text = rowTexts[i]
          ..fontSize = fontSize
          ..rowHeight = rowHeight
          ..weight = weight
          ..family = family
          ..rgb = rgb
          ..softEdge = softEdge
          ..alpha = _currentAlpha;
      }

      final double x = _alignX(
        alignment,
        offset.dx,
        slot.painter.width,
        viewportWidth,
      );
      final double y = isFirstRow
          ? offset.dy
          : offset.dy + mainLineHeight + (i - 1) * wrapLineHeight;
      slot.painter.paint(canvas, Offset(x, y));
    }
  }

  double _alignX(
    DuetAlignment alignment,
    double leftPadding,
    double textWidth,
    double viewportWidth,
  ) {
    if (viewportWidth <= 0 ||
        alignment == DuetAlignment.defaultAlign ||
        alignment == DuetAlignment.left) {
      return leftPadding;
    }
    if (alignment == DuetAlignment.right) {
      return viewportWidth - leftPadding - textWidth;
    }

    return (viewportWidth - textWidth) / 2;
  }

  static TextAlign _duetToTextAlign(DuetAlignment alignment) {
    switch (alignment) {
      case DuetAlignment.center:
        return TextAlign.center;
      case DuetAlignment.right:
        return TextAlign.end;
      default:
        return TextAlign.start;
    }
  }

  void reset() {
    _isActive = false;
    _currentAlpha = LyricLayout.darkAlphaFor(0.0);
    _targetAlpha = LyricLayout.darkAlphaFor(0.0);
    _isConverged = true;
    _isExitFading = false;
    _exitRate = _exitFadeSpeed;
    _lastSetAlpha = -1;
    _lastSetMaxWidth = -1;
    _lastTextColorValue = -1;
    _lastFontWeight = FontWeight.normal;
    _lastSoftEdge = false;
    _lastSetLineHeight = -1;
    _boundLine = null;
    _activeColorValue = null;
    _lastAlignment = DuetAlignment.defaultAlign;

    _lastIsActive = false;
    _lastScale = double.nan;
    _lastBlurFade = double.nan;
    _lastBlurActive = false;
    _lastActiveColorValue = null;
    _lastPlayedOpacity = -1;
    _lastUnplayedOpacity = -1;
    _lastIsAboveCurrent = false;

    for (final slot in _rowSlots) {
      slot.text = null;
    }

    _lastAuxPlan = null;
    _lastAuxSoftEdge = false;
  }

  void dispose() {
    reset();
    _staticImage?.dispose();
    _staticImage = null;
    _painter.dispose();
    _translationPainter.dispose();
    for (final slot in _rowSlots) {
      slot.painter.dispose();
    }
    _rowSlots.clear();
  }
}

class _RowSlot {
  final TextPainter painter = TextPainter(textDirection: TextDirection.ltr);
  String? text;
  double fontSize = -1;
  double rowHeight = -1;

  double alpha = -1;
  FontWeight weight = FontWeight.normal;
  String? family;
  int rgb = -1;
  bool softEdge = false;
}
