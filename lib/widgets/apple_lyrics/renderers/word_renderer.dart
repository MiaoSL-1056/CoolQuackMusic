library;

import 'dart:math';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show kDebugMode, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart';

import '../../../core/build_flags.dart';
import '../layout/duet_layout.dart';
import '../layout/lyric_layout.dart';
import '../layout/lyric_preferences.dart';
import 'package:coolquack_music/core/utils/lyric_wrap_plan.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/aux_text_image.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';
import 'emphasize_effect.dart';
import 'lyric_sweep_fill.dart';

class WordRenderer {
  WordRenderer();

  bool _isActive = false;

  double _scale = LyricLayout.inactiveScale;

  LyricLine? _boundLine;

  double _boundFontSize = -1;

  int _boundFontWeight = -1;

  double _boundLineHeight = -1;

  bool _boundSoftEdge = false;

  List<double> _wordWidths = const <double>[];

  List<TextPainter?> _wordPainters = const <TextPainter?>[];

  List<int> _lastSetAlphas = const <int>[];

  List<double> _wordAlphas = const <double>[];

  bool _isConverged = true;

  List<double> _wordYOffsets = const <double>[];

  static double get _maxLiftPx => -LyricPreferences.instance.liftHeightPx;

  static const double _liftAttackSpeed = 30.0;

  static const double _liftReleaseSpeed = 10.0;

  EmphasizeEffect? _emphasizeEffect;

  List<List<EmphasizeState>> _emphasizeCharStates =
      const <List<EmphasizeState>>[];

  List<List<TextPainter>> _charPainters = const <List<TextPainter>>[];

  List<List<double>> _charWidths = const <List<double>>[];

  List<List<double>> _charStartXs = const <List<double>>[];

  List<List<int>> _lastSetCharAlphas = const <List<int>>[];

  List<double> _waveAnchorPosMs = const <double>[];

  List<double> _waveAdvanceMs = const <double>[];

  List<List<double>> _waveBumpPhases = const <List<double>>[];

  List<List<double>> _waveFloatPhases = const <List<double>>[];

  static const double _waveReanchorToleranceMs = 150;

  static const double _imagePrewarmLeadMs = 250;

  bool _isMetadataLine = false;

  int _lastTextColorValue = -1;

  int? _activeColorValue;

  List<bool> _wordEmphasisFlags = const <bool>[];

  final TextPainter _translationPainter = TextPainter(
    textDirection: TextDirection.ltr,
  );

  LyricWrapPlan? _lastAuxPaintPlan;
  double _lastAuxPaintAlpha = -1;
  double _lastAuxPaintFontSize = -1;
  double _lastAuxPaintMaxWidth = -1;
  double _lastAuxPaintLineHeight = -1;
  int _lastAuxPaintWeight = -1;
  String? _lastAuxPaintFamily;
  int _lastAuxPaintColor = -1;
  DuetAlignment? _lastAuxPaintAlignment;
  bool _lastAuxPaintSoftEdge = false;

  final Paint _auxImagePaint = Paint()..filterQuality = FilterQuality.low;

  @visibleForTesting
  static int debugFlipImageDraws = 0;

  final Paint _gradientPaint = Paint();

  final Paint _glowRampPaint = Paint()..blendMode = BlendMode.modulate;

  final Paint _glowBlurPaint = Paint();

  List<List<ui.Image?>> _charGlowSprites = const <List<ui.Image?>>[];

  final Map<String, double> _glowSpritePendingRow = <String, double>{};

  final Map<String, double> _glowSpriteRowHeight = <String, double>{};

  String _lastGlowDebug = '';

  int _spriteEpoch = 0;

  final Paint _glowImagePaint = Paint()..filterQuality = FilterQuality.low;

  final Paint _glowPlusPaint = Paint()
    ..filterQuality = FilterQuality.low
    ..blendMode = BlendMode.plus;

  List<List<ui.Image?>> _charImages = const <List<ui.Image?>>[];

  final Set<String> _charImagePending = <String>{};

  List<List<double>> _charImageRowHeights = const <List<double>>[];

  final Paint _charImagePaint = Paint()..filterQuality = FilterQuality.low;

  List<ui.Image?> _wordGlyphImages = const <ui.Image?>[];

  List<double> _wordGlyphRowHeights = const <double>[];

  final Set<int> _wordGlyphPending = <int>{};

  int _wordGlyphEpoch = 0;

  bool _glyphBlitActive = false;

  @visibleForTesting
  static bool debugDisableGlyphBlit = false;

  @visibleForTesting
  double debugCharImageRowHeightForTest(int wordIndex, int charIndex) {
    if (wordIndex < 0 || wordIndex >= _charImageRowHeights.length) return -1;
    final List<double> rows = _charImageRowHeights[wordIndex];
    if (charIndex < 0 || charIndex >= rows.length) return -1;
    return rows[charIndex];
  }

  static const int _wordGlyphSupersample = 3;

  @visibleForTesting
  static int get wordGlyphSupersampleForTest => _wordGlyphSupersample;

  final Paint _wordGlyphPaint = Paint()..filterQuality = FilterQuality.low;

  static const double _glowRimSigmaEm = 0.07;
  static const double _glowBloomSigmaEm = 0.14;
  static const double _glowHazeSigmaEm = 0.28;

  static const double _glowRimWeight = 1.00;
  static const double _glowBloomWeight = 0.45;
  static const double _glowHazeWeight = 0.20;

  static double _glowSpritePad(double fontSize) =>
      _glowHazeSigmaEm * fontSize * 3;

  int _currentWordIdx = -1;

  double _intraWordProgress = 0.0;

  double _maskX = -1.0;

  double _transitionHalfWidth = 0;

  List<double> _wordStartXs = const <double>[];

  List<LyricInkSpan> _wordInkSpans = const <LyricInkSpan>[];

  LyricSweepPath? _sweepPath;

  double _sweepFront = 0;

  @visibleForTesting
  Map<int, double> get wordAlphas => _wordAlphas.asMap();

  double get averageWordAlpha {
    if (_wordAlphas.isEmpty) return dynamicDarkAlpha;
    double sum = 0;
    for (final a in _wordAlphas) {
      sum += a;
    }
    return sum / _wordAlphas.length;
  }

  @visibleForTesting
  double get maskX => _maskX;

  @visibleForTesting
  int get currentWordIdx => _currentWordIdx;

  @visibleForTesting
  List<EmphasizeState> debugCharStatesRef(int wordIndex) =>
      _emphasizeCharStates[wordIndex];

  @visibleForTesting
  double get transitionHalfWidth => _transitionHalfWidth;

  @visibleForTesting
  LyricSweepPath? get sweepPathDebug => _sweepPath;

  @visibleForTesting
  double get sweepFrontDebug => _sweepFront;

  @visibleForTesting
  List<double> get wordStartXsRef => _wordStartXs;

  @visibleForTesting
  List<double> get wordWidthsRef => _wordWidths;

  @visibleForTesting
  List<double> get wordYOffsetsRef => _wordYOffsets;

  @visibleForTesting
  bool get glyphBlitActiveForTest => _glyphBlitActive;

  @visibleForTesting
  int get glyphImageCountForTest =>
      _wordGlyphImages.where((ui.Image? img) => img != null).length;

  @visibleForTesting
  FilterQuality get glyphFilterQualityForTest => _wordGlyphPaint.filterQuality;

  @visibleForTesting
  FilterQuality get charImageFilterQualityForTest =>
      _charImagePaint.filterQuality;

  static const int _glowSpriteSupersample = 2;

  @visibleForTesting
  static int get glowSupersampleForTest => _glowSpriteSupersample;

  @visibleForTesting
  FilterQuality get glowImageFilterQualityForTest =>
      _glowImagePaint.filterQuality;

  @visibleForTesting
  ColorFilter debugGlowTintForTest(int r, int g, int b, double alpha) =>
      _glowTint(r, g, b, alpha);

  @visibleForTesting
  ({double base, double extra}) debugGlowDrawAlphaForTest(double glowLevel) =>
      _glowDrawAlpha(glowLevel);

  @visibleForTesting
  double debugGlowSpritePadForTest(double fontSize) => _glowSpritePad(fontSize);

  @visibleForTesting
  static List<double> get glowSigmaProfileEmForTest => const <double>[
    _glowRimSigmaEm,
    _glowBloomSigmaEm,
    _glowHazeSigmaEm,
  ];

  @visibleForTesting
  static List<double> get glowWeightProfileForTest => const <double>[
    _glowRimWeight,
    _glowBloomWeight,
    _glowHazeWeight,
  ];

  @visibleForTesting
  ui.Image? debugGlowSpriteForTest(int wordIndex, int charIndex) {
    if (wordIndex < 0 || wordIndex >= _charGlowSprites.length) return null;
    final List<ui.Image?> chars = _charGlowSprites[wordIndex];
    if (charIndex < 0 || charIndex >= chars.length) return null;
    return chars[charIndex];
  }

  @visibleForTesting
  Future<ui.Image?> debugRenderGlowSpriteForTest({
    required String text,
    required double fontSize,
    required double rowHeight,
  }) => _renderGlowSpriteImage(
    text,
    fontSize,
    _glowSpritePad(fontSize),
    rowHeight,
  );

  @visibleForTesting
  Future<ui.Image?> debugRenderWordGlyphForTest({
    required String text,
    required double fontSize,
    required double rowHeight,
    required double wordWidth,
  }) => _renderWordGlyph(text, fontSize, rowHeight, wordWidth);

  @visibleForTesting
  double debugAlphaAtX(
    double x,
    double start,
    double span,
    double bright,
    double dark,
  ) => _alphaAtX(x, start, span, bright, dark);

  double get factor => LyricLayout.factorFor(_scale);

  double get dynamicDarkAlpha => LyricLayout.darkAlphaFor(factor);

  double get sweepDarkAlpha => LyricLayout.darkAlphaFor(0.0);

  double get _unplayedTextAlpha =>
      _isActive ? sweepDarkAlpha : dynamicDarkAlpha;

  double get dynamicBrightAlpha => LyricLayout.brightAlphaFor(factor);

  bool get isActive => _isActive;

  bool get isConverged => _isConverged;

  void setLineState({
    required bool isActive,
    required double scale,
    double blurFade = 1.0,
    bool blurActive = true,
    int? activeColorValue,
  }) {
    _isActive = isActive;
    _scale = scale;
    _activeColorValue = activeColorValue;
  }

  set emphasizeEffect(EmphasizeEffect? effect) => _emphasizeEffect = effect;

  int thresholdMs = 500;

  double translationExpand = 0.0;

  double translationFade = 0.0;

  bool translationExiting = false;

  void tick(double dt, int currentTimeMs, {bool isPlaying = true}) {
    if (dt <= 0) return;
    if (_boundLine == null || _boundLine!.words.isEmpty) return;

    final double dark = _unplayedTextAlpha;
    final double bright = dynamicBrightAlpha;
    final words = _boundLine!.words;
    final int wordCount = words.length;

    final double alphaAttackDecay = 1.0 - exp(-LyricLayout.attackSpeed * dt);
    final double alphaReleaseDecay = 1.0 - exp(-LyricLayout.releaseSpeed * dt);
    final double liftAttackDecay = 1.0 - exp(-_liftAttackSpeed * dt);
    final double liftReleaseDecay = 1.0 - exp(-_liftReleaseSpeed * dt);

    final double maxLiftPx = _maxLiftPx;

    if (!_isActive) {
      bool anyChanged = false;
      for (int i = 0; i < wordCount; i++) {
        final double current = _wordAlphas[i];
        if ((current - dark).abs() >= LyricLayout.alphaEpsilon) {
          final double decay = dark >= current
              ? alphaAttackDecay
              : alphaReleaseDecay;
          double next = current + (dark - current) * decay;
          if ((next - dark).abs() < LyricLayout.alphaEpsilon) next = dark;
          _wordAlphas[i] = next;
          anyChanged = true;
        }

        final double currentY = _wordYOffsets[i];
        if (currentY.abs() >= 0.01) {
          final double yDecay = 0 >= currentY
              ? liftAttackDecay
              : liftReleaseDecay;
          double nextY = currentY + (0 - currentY) * yDecay;
          if (nextY.abs() < 0.01) nextY = 0;
          _wordYOffsets[i] = nextY;
          anyChanged = true;
        }

        if (_waveAnchorPosMs.isNotEmpty) _waveAnchorPosMs[i] = -1;
        final List<EmphasizeState> charStates = _emphasizeCharStates[i];
        for (int k = 0; k < charStates.length; k++) {
          charStates[k] = EmphasizeState.idle;
        }
      }
      _isConverged = !anyChanged;
      _currentWordIdx = -1;
      _intraWordProgress = 0.0;
      _maskX = -1.0;
      return;
    }

    int currentWordIdx = -1;
    double intraWordProgress = 0.0;

    for (int i = 0; i < wordCount; i++) {
      final w = words[i];
      if (currentTimeMs >= w.startTime &&
          currentTimeMs < w.startTime + w.duration) {
        currentWordIdx = i;
        intraWordProgress = w.duration > 0
            ? ((currentTimeMs - w.startTime) / w.duration).clamp(0.0, 1.0)
            : 0.0;
        break;
      } else if (currentTimeMs >= w.startTime + w.duration &&
          (i == wordCount - 1 || currentTimeMs < words[i + 1].startTime)) {
        currentWordIdx = i;
        intraWordProgress = 1.0;
      }
    }

    if (currentWordIdx == -1 &&
        wordCount > 0 &&
        currentTimeMs < words[0].startTime) {
      currentWordIdx = 0;
      intraWordProgress = 0.0;
    }

    _currentWordIdx = currentWordIdx;
    _intraWordProgress = intraWordProgress;

    if (currentWordIdx < 0) {
      _maskX = -1.0;
    } else if (currentWordIdx >= wordCount) {
      _maskX = double.infinity;
    } else {
      _maskX =
          _wordStartXs[currentWordIdx] +
          _wordWidths[currentWordIdx] * _intraWordProgress;
    }

    final bool skipLineEmphasis =
        _emphasizeEffect == null ||
        !LyricPreferences.instance.useGlowEffect ||
        _isMetadataLine;

    bool anyChanged = false;

    for (int i = 0; i < wordCount; i++) {
      if (_wordEmphasisFlags[i]) {
        final LyricWord w = words[i];
        if (currentTimeMs >= w.startTime - _imagePrewarmLeadMs &&
            currentTimeMs < w.startTime + w.duration) {
          final List<int> runes = w.text.runes.toList();
          for (int k = 0; k < runes.length; k++) {
            final String charText = String.fromCharCode(runes[k]);

            _requestCharImage(
              i,
              k,
              charText,
              _boundFontSize,
              LyricLayout.lineHeight,
              rebuildOnMismatch: false,
            );

            _requestCharGlowSprite(
              i,
              k,
              charText,
              _boundFontSize,
              LyricLayout.lineHeight,
              rebuildOnMismatch: false,
            );
          }
        }
      }

      final double target;
      if (i < currentWordIdx) {
        target = bright;
      } else if (i > currentWordIdx) {
        target = dark;
      } else {
        target = dark + (bright - dark) * intraWordProgress;
      }

      final double current = _wordAlphas[i];
      if ((current - target).abs() < LyricLayout.alphaEpsilon) {
        if (current != target) _wordAlphas[i] = target;
      } else {
        final double decay = target >= current
            ? alphaAttackDecay
            : alphaReleaseDecay;
        double next = current + (target - current) * decay;
        if ((next - target).abs() < LyricLayout.alphaEpsilon) {
          next = target;
        }
        _wordAlphas[i] = next;
        anyChanged = true;
      }

      final double targetY;
      if (i < currentWordIdx) {
        targetY = maxLiftPx;
      } else if (i == currentWordIdx) {
        final double eased =
            intraWordProgress * intraWordProgress * (3 - 2 * intraWordProgress);
        targetY = maxLiftPx * eased;
      } else {
        targetY = 0;
      }

      final double currentY = _wordYOffsets[i];

      if ((currentY - targetY).abs() < 0.01) {
        if (currentY != targetY) _wordYOffsets[i] = targetY;
      } else {
        final double yDecay = targetY >= currentY
            ? liftAttackDecay
            : liftReleaseDecay;
        double nextY = currentY + (targetY - currentY) * yDecay;
        if ((nextY - targetY).abs() < 0.01) {
          nextY = targetY;
        }
        _wordYOffsets[i] = nextY;
        anyChanged = true;
      }

      final bool isCurrentWord = i == currentWordIdx;
      final List<EmphasizeState> charStates = _emphasizeCharStates[i];
      if (charStates.isNotEmpty) {
        final LyricWord w = words[i];
        final int anchorCharCount = w.text.runes.length;
        final double du = EmphasizeEffect.duMs(w);

        if (!skipLineEmphasis && isCurrentWord) {
          final bool wasAnchored = _waveAnchorPosMs[i] >= 0;
          final bool needReanchor =
              !wasAnchored ||
              (currentTimeMs - (_waveAnchorPosMs[i] + _waveAdvanceMs[i]))
                      .abs() >
                  _waveReanchorToleranceMs;
          if (needReanchor) {
            _waveAnchorPosMs[i] = currentTimeMs.toDouble();
            _waveAdvanceMs[i] = 0;
            for (int k = 0; k < charStates.length; k++) {
              final EmphasizePhases phases = EmphasizeEffect.phasesAt(
                word: w,
                currentTimeMs: currentTimeMs,
                wordIndex: k,
                anchorCharCount: anchorCharCount,
              );
              _waveBumpPhases[i][k] = phases.bumpPhase;
              _waveFloatPhases[i][k] = phases.floatPhase;
            }
          }
        }
        final bool anchored = _waveAnchorPosMs[i] >= 0;
        if (anchored) {
          if (isPlaying) {
            _waveAdvanceMs[i] += dt * 1000;
            final double bumpStep = dt * 1000 / du;
            final double floatStep =
                dt * 1000 / (du * EmphasizeEffect.floatDurationFactor);
            for (int k = 0; k < charStates.length; k++) {
              _waveBumpPhases[i][k] = min(
                1.0,
                _waveBumpPhases[i][k] + bumpStep,
              );
              _waveFloatPhases[i][k] = min(
                1.0,
                _waveFloatPhases[i][k] + floatStep,
              );
            }
          }

          bool waveAnimating = false;
          for (int k = 0; k < charStates.length; k++) {
            if (_waveBumpPhases[i][k] < 1.0 || _waveFloatPhases[i][k] < 1.0) {
              waveAnimating = true;
            }
            final EmphasizeState next = _emphasizeEffect!
                .computeStateFromPhases(
                  word: w,
                  bumpPhase: _waveBumpPhases[i][k],
                  floatPhase: _waveFloatPhases[i][k],
                  isLastWord: i == wordCount - 1,
                  wordIndex: k,
                  anchorCharCount: anchorCharCount,
                );
            if (next != charStates[k]) anyChanged = true;
            charStates[k] = next;
          }

          if (!waveAnimating && !isCurrentWord) {
            _waveAnchorPosMs[i] = -1;
          }

          if (isPlaying && waveAnimating) anyChanged = true;
        } else {
          for (int k = 0; k < charStates.length; k++) {
            if (charStates[k] != EmphasizeState.idle) anyChanged = true;
            charStates[k] = EmphasizeState.idle;
          }
        }
      }
    }

    _isConverged = !anyChanged;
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
    final bool balanced = LyricPreferences.instance.lineBalance;
    final LyricWrapPlan plan =
        wrapPlan ??
        LyricWrapPlanner.forLine(
          line,
          LyricLayout.mainStyle(fontSize),
          maxWidth,
          balanced: balanced,
        );

    final bool isNewLine =
        !identical(_boundLine, line) || _boundFontSize != fontSize;
    _ensureBound(line, fontSize);
    if (isNewLine) {
      _debugLogWrap(line, fontSize, maxWidth, plan);
    }

    final int textColorValue = (_isActive && _activeColorValue != null)
        ? _activeColorValue!
        : LyricLayout.textColorValue;
    if (textColorValue != _lastTextColorValue) {
      _lastSetAlphas = List<int>.filled(_lastSetAlphas.length, -2);

      for (int i = 0; i < _lastSetCharAlphas.length; i++) {
        _lastSetCharAlphas[i] = List<int>.filled(
          _lastSetCharAlphas[i].length,
          -2,
        );
      }
      _lastTextColorValue = textColorValue;
    }
    final int textRed = (textColorValue >> 16) & 0xFF;
    final int textGreen = (textColorValue >> 8) & 0xFF;
    final int textBlue = textColorValue & 0xFF;

    if (line.words.isEmpty) {
      _paintSolidFallback(
        canvas,
        offset,
        line,
        fontSize,
        maxWidth: maxWidth,
        alignment: alignment,
        viewportWidth: viewportWidth,
        plan: plan,
      );
      return;
    }

    final List<double> visualLineWidths = plan.rowWidths;
    int visualLineIndex = 0;

    final int firstNextRowStart = plan.rowCount > 1
        ? plan.rowStarts[1]
        : line.words.length;
    int nextRowStart = firstNextRowStart;
    double baseX = _alignX(
      alignment,
      offset.dx,
      visualLineWidths.isNotEmpty ? visualLineWidths[0] : 0,
      viewportWidth,
    );

    double dx = 0;
    double currentY = offset.dy;
    final double dark = _unplayedTextAlpha;
    final double bright = dynamicBrightAlpha;

    final double mainLineHeight = fontSize * LyricLayout.lineHeight;

    final double wrapLineHeight =
        mainLineHeight * LyricLayout.wrapLineHeightFactor;
    final double lineHeight = LyricLayout.lineHeight;

    final bool useGradient =
        _isActive &&
        _boundLine != null &&
        _boundLine!.words.length == line.words.length &&
        _maskX >= 0;
    final double transitionHalfWidth =
        useGradient &&
            _currentWordIdx >= 0 &&
            _currentWordIdx < _wordWidths.length
        ? _transitionHalfWidth
        : 0.0;
    final double transitionStart = _maskX - transitionHalfWidth;
    final double transitionEnd = _maskX + transitionHalfWidth;
    final double transitionSpan = transitionEnd - transitionStart;

    final bool sweepMode =
        useGradient &&
        LyricPreferences.instance.fillMode == LyricFillMode.sweep &&
        _sweepPath != null &&
        !_sweepPath!.isEmpty;
    final double sweepLineFeather = sweepMode
        ? _sweepFeatherForWord(_currentWordIdx, fontSize, lineHeight)
        : 0;
    _sweepFront = sweepMode
        ? _sweepPath!.frontX(_sweepPhase(), feather: sweepLineFeather)
        : 0;

    for (int i = 0; i < line.words.length; i++) {
      final LyricWord word = line.words[i];

      final double yOffset = i < _wordYOffsets.length ? _wordYOffsets[i] : 0;

      final double width = i < _wordWidths.length ? _wordWidths[i] : 0;

      if (i == nextRowStart) {
        dx = 0;

        currentY = visualLineIndex == 0
            ? offset.dy + mainLineHeight
            : currentY + wrapLineHeight;
        visualLineIndex++;
        if (visualLineIndex < visualLineWidths.length) {
          baseX = _alignX(
            alignment,
            offset.dx,
            visualLineWidths[visualLineIndex],
            viewportWidth,
          );
        }
        nextRowStart = visualLineIndex + 1 < plan.rowStarts.length
            ? plan.rowStarts[visualLineIndex + 1]
            : line.words.length;
      }

      final double rowHeight = visualLineIndex > 0
          ? LyricLayout.lineHeight * LyricLayout.wrapLineHeightFactor
          : LyricLayout.lineHeight;

      final double wordX = baseX + dx;
      final double wordY = currentY + yOffset;

      _requestWordGlyph(i, rowHeight);

      final List<TextPainter> charPainters = i < _charPainters.length
          ? _charPainters[i]
          : const <TextPainter>[];
      final bool charModeActive =
          charPainters.isNotEmpty && _hasActiveEmphasis(i);
      if (charModeActive) {
        _paintEmphasizedWord(
          canvas,
          wordX: wordX,
          wordY: wordY,
          fontSize: fontSize,
          lineHeight: lineHeight,
          rowHeight: rowHeight,
          wordIndex: i,
          textRed: textRed,
          textGreen: textGreen,
          textBlue: textBlue,
          bright: bright,
          dark: dark,
          transitionStart: transitionStart,
          transitionSpan: transitionSpan,
          useGradient: useGradient,
          sweepMode: sweepMode,
          sweepFront: _sweepFront,
          sweepFeather: _sweepFeatherForWord(i, fontSize, rowHeight),
        );
      } else if (sweepMode) {
        final double sweepRowOffset =
            wordX - (i < _wordStartXs.length ? _wordStartXs[i] : 0);
        _paintSweepWord(
          canvas,
          painter: _wordPainters[i]!,
          wordIndex: i,
          wordX: wordX,
          wordY: wordY,
          width: width,
          rowHeight: rowHeight,
          fontSize: fontSize,
          front: _sweepFront + sweepRowOffset,
          feather: _sweepFeatherForWord(i, fontSize, rowHeight),
          textRed: textRed,
          textGreen: textGreen,
          textBlue: textBlue,
          bright: bright,
          dark: dark,
          uniformAlpha: i < _wordAlphas.length ? _wordAlphas[i] : dark,
        );
      } else {
        final double leftAlpha;
        final double rightAlpha;
        if (!useGradient) {
          leftAlpha = rightAlpha = i < _wordAlphas.length
              ? _wordAlphas[i]
              : dark;
        } else {
          final double wordStartX = i < _wordStartXs.length
              ? _wordStartXs[i]
              : 0;
          final double wordEndX = wordStartX + width;
          leftAlpha = _alphaAtX(
            wordStartX,
            transitionStart,
            transitionSpan,
            bright,
            dark,
          );
          rightAlpha = _alphaAtX(
            wordEndX,
            transitionStart,
            transitionSpan,
            bright,
            dark,
          );
        }

        final TextPainter painter = _wordPainters[i]!;

        final bool isUniform = (leftAlpha - rightAlpha).abs() < 0.01;
        if (isUniform) {
          final double uniformAlpha = (leftAlpha + rightAlpha) * 0.5;
          final int alphaStep = (uniformAlpha * 20).round();
          if (_lastSetAlphas[i] != alphaStep) {
            painter.text = TextSpan(
              text: word.text,
              style: LyricLayout.paintStyle(
                color: Color.fromRGBO(
                  textRed,
                  textGreen,
                  textBlue,
                  uniformAlpha,
                ),
                fontSize: fontSize,
                height: rowHeight,
              ),
            );
            painter.layout();
            _lastSetAlphas[i] = alphaStep;
          }
          _wordGlyphPaint.colorFilter = _wordGlyphTint(
            textRed,
            textGreen,
            textBlue,
            uniformAlpha,
          );
          if (!_blitWordGlyph(
            canvas,
            i,
            wordX,
            wordY,
            width,
            fontSize,
            rowHeight,
          )) {
            painter.paint(canvas, Offset(wordX, wordY));
          }
        } else {
          if (_lastSetAlphas[i] != -1) {
            painter.text = TextSpan(
              text: word.text,
              style: LyricLayout.paintStyle(
                color: const Color.fromRGBO(255, 255, 255, 1.0),
                fontSize: fontSize,
                height: rowHeight,
              ),
            );
            painter.layout();
            _lastSetAlphas[i] = -1;
          }
          final Rect wordRect = Rect.fromLTWH(
            wordX,
            wordY,
            width,
            fontSize * rowHeight,
          );
          canvas.saveLayer(_softLayerRect(wordRect, fontSize), Paint());
          _wordGlyphPaint.colorFilter = null;
          if (!_blitWordGlyph(
            canvas,
            i,
            wordX,
            wordY,
            width,
            fontSize,
            rowHeight,
          )) {
            painter.paint(canvas, Offset(wordX, wordY));
          }

          _gradientPaint.shader = LinearGradient(
            colors: [
              Color.fromRGBO(textRed, textGreen, textBlue, leftAlpha),
              Color.fromRGBO(textRed, textGreen, textBlue, rightAlpha),
            ],
            stops: const <double>[0.0, 1.0],
          ).createShader(wordRect);
          _gradientPaint.blendMode = BlendMode.modulate;
          canvas.drawRect(wordRect, _gradientPaint);
          canvas.restore();
        }
      }

      dx += width;
    }

    final auxText =
        LyricPreferences.instance.displayMode == LyricDisplayMode.roma
        ? line.roma
        : line.translation;
    final double transAlpha =
        LyricLayout.playedOpacity *
        LyricLayout.translationOpacity *
        translationFade;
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

      final double lastRowHeight = visualLineIndex > 0
          ? fontSize * LyricLayout.lineHeight * LyricLayout.wrapLineHeightFactor
          : fontSize * LyricLayout.lineHeight;

      final LyricWrapPlan resolvedAuxPlan =
          auxPlan ??
          LyricWrapPlanner.forText(
            auxText,
            LyricLayout.auxStyle(fontSize),
            maxWidth,
            balanced: balanced,
          );

      if (flipImage == null) {
        final bool auxRelayout =
            !identical(resolvedAuxPlan, _lastAuxPaintPlan) ||
            (transAlpha - _lastAuxPaintAlpha).abs() > 0.001 ||
            transFontSize != _lastAuxPaintFontSize ||
            maxWidth != _lastAuxPaintMaxWidth ||
            LyricLayout.translationLineHeight != _lastAuxPaintLineHeight ||
            LyricLayout.fontWeight.value != _lastAuxPaintWeight ||
            LyricLayout.fontFamily != _lastAuxPaintFamily ||
            textColorValue != _lastAuxPaintColor ||
            alignment != _lastAuxPaintAlignment ||
            LyricLayout.softEdgeAntiAlias != _lastAuxPaintSoftEdge;
        if (auxRelayout) {
          _translationPainter.text = TextSpan(
            text: resolvedAuxPlan.rowTexts.join('\n'),
            style: LyricLayout.paintStyle(
              color: Color.fromRGBO(textRed, textGreen, textBlue, transAlpha),
              fontSize: transFontSize,
              height: LyricLayout.translationLineHeight,
            ),
          );

          _translationPainter.textAlign = _duetToTextAlign(alignment);
          _translationPainter.layout(
            maxWidth: maxWidth == double.infinity ? double.infinity : maxWidth,
          );
          _lastAuxPaintPlan = resolvedAuxPlan;
          _lastAuxPaintAlpha = transAlpha;
          _lastAuxPaintFontSize = transFontSize;
          _lastAuxPaintMaxWidth = maxWidth;
          _lastAuxPaintLineHeight = LyricLayout.translationLineHeight;
          _lastAuxPaintWeight = LyricLayout.fontWeight.value;
          _lastAuxPaintFamily = LyricLayout.fontFamily;
          _lastAuxPaintColor = textColorValue;
          _lastAuxPaintAlignment = alignment;
          _lastAuxPaintSoftEdge = LyricLayout.softEdgeAntiAlias;
        }
      }
      final int subRows = resolvedAuxPlan.rowCount;
      final double subH = LyricLayout.auxSubHeight(fontSize, subRows);
      final double transY =
          currentY +
          lastRowHeight +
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

  bool _hasActiveEmphasis(int wordIndex) {
    final List<EmphasizeState> states = _emphasizeCharStates[wordIndex];
    for (final s in states) {
      if (s != EmphasizeState.idle) return true;
    }
    return false;
  }

  double _sweepPhase() {
    final LyricSweepPath? path = _sweepPath;
    if (path == null || path.isEmpty) return 0;
    final int idx = _currentWordIdx;
    if (idx < 0) return 0;
    if (idx >= _wordInkSpans.length) return 1;
    double inkBefore = 0;
    for (int i = 0; i < idx; i++) {
      final double len = _wordInkSpans[i].end - _wordInkSpans[i].start;
      if (len > 0) inkBefore += len;
    }
    final double currentInk = _wordInkSpans[idx].end - _wordInkSpans[idx].start;
    final double total = path.totalInk;
    if (total <= 0) return idx <= 0 ? 0 : 1;
    final double ink =
        inkBefore + (currentInk > 0 ? currentInk * _intraWordProgress : 0);
    return (ink / total).clamp(0.0, 1.0).toDouble();
  }

  double _sweepFeatherForWord(int i, double fontSize, double rowHeightFactor) {
    final double inkWidth = i >= 0 && i < _wordInkSpans.length
        ? _wordInkSpans[i].end - _wordInkSpans[i].start
        : 0;
    final double advanceWidth = i >= 0 && i < _wordWidths.length
        ? _wordWidths[i]
        : 0;
    return sweepFeather(
      fontSize: fontSize,
      rowHeightFactor: rowHeightFactor,
      wordWidth: inkWidth > 0 ? inkWidth : advanceWidth,
      wordDuration: _wordDurationOf(i),
    );
  }

  Duration _wordDurationOf(int i) {
    final LyricLine? line = _boundLine;
    if (line == null || i < 0 || i >= line.words.length) return Duration.zero;
    return Duration(milliseconds: line.words[i].duration);
  }

  void _paintSweepWord(
    Canvas canvas, {
    required TextPainter painter,
    required int wordIndex,
    required double wordX,
    required double wordY,
    required double width,
    required double rowHeight,
    required double fontSize,
    required double front,
    required double feather,
    required int textRed,
    required int textGreen,
    required int textBlue,
    required double bright,
    required double dark,
    required double uniformAlpha,
  }) {
    final Rect wordRect = Rect.fromLTWH(
      wordX,
      wordY,
      width,
      fontSize * rowHeight,
    );
    final ({List<double> stops, List<Color> colors})? ramp = sweepRampFor(
      rect: wordRect,
      front: front,
      feather: feather,
      active: Color.fromRGBO(textRed, textGreen, textBlue, bright),
      inactive: Color.fromRGBO(textRed, textGreen, textBlue, dark),
      rtl: false,
    );
    if (ramp == null) {
      final int alphaStep = (uniformAlpha * 20).round();
      if (_lastSetAlphas[wordIndex] != alphaStep) {
        painter.text = TextSpan(
          text: painter.text?.toPlainText(),
          style: LyricLayout.paintStyle(
            color: Color.fromRGBO(textRed, textGreen, textBlue, uniformAlpha),
            fontSize: fontSize,
            height: rowHeight,
          ),
        );
        painter.layout();
        _lastSetAlphas[wordIndex] = alphaStep;
      }
      _wordGlyphPaint.colorFilter = _wordGlyphTint(
        textRed,
        textGreen,
        textBlue,
        uniformAlpha,
      );
      if (!_blitWordGlyph(
        canvas,
        wordIndex,
        wordX,
        wordY,
        width,
        fontSize,
        rowHeight,
      )) {
        painter.paint(canvas, Offset(wordX, wordY));
      }
      return;
    }

    if (_lastSetAlphas[wordIndex] != -1) {
      painter.text = TextSpan(
        text: painter.text?.toPlainText(),
        style: LyricLayout.paintStyle(
          color: const Color.fromRGBO(255, 255, 255, 1.0),
          fontSize: fontSize,
          height: rowHeight,
        ),
      );
      painter.layout();
      _lastSetAlphas[wordIndex] = -1;
    }
    canvas.saveLayer(_softLayerRect(wordRect, fontSize), Paint());
    _wordGlyphPaint.colorFilter = null;
    if (!_blitWordGlyph(
      canvas,
      wordIndex,
      wordX,
      wordY,
      width,
      fontSize,
      rowHeight,
    )) {
      painter.paint(canvas, Offset(wordX, wordY));
    }
    _gradientPaint.shader = LinearGradient(
      colors: ramp.colors,
      stops: ramp.stops,
    ).createShader(wordRect);
    _gradientPaint.blendMode = BlendMode.modulate;
    canvas.drawRect(wordRect, _gradientPaint);
    canvas.restore();
  }

  void _paintEmphasizedWord(
    Canvas canvas, {
    required double wordX,
    required double wordY,
    required double fontSize,
    required double lineHeight,
    required double rowHeight,
    required int wordIndex,
    required int textRed,
    required int textGreen,
    required int textBlue,
    required double bright,
    required double dark,
    required double transitionStart,
    required double transitionSpan,
    required bool useGradient,
    bool sweepMode = false,
    double sweepFront = 0,
    double sweepFeather = 0,
  }) {
    final List<TextPainter> charPainters = _charPainters[wordIndex];
    final List<double> charWidths = _charWidths[wordIndex];
    final List<double> charStartXs = _charStartXs[wordIndex];
    final List<EmphasizeState> charStates = _emphasizeCharStates[wordIndex];
    final List<int> lastSetAlphas = _lastSetCharAlphas[wordIndex];
    final List<ui.Image?> glowSprites = _charGlowSprites[wordIndex];
    final List<ui.Image?> charImages = _charImages[wordIndex];
    final double wordStartX = wordIndex < _wordStartXs.length
        ? _wordStartXs[wordIndex]
        : 0;

    final double solidAlpha = wordIndex < _wordAlphas.length
        ? _wordAlphas[wordIndex]
        : dark;

    final double sweepFrontCanvas = sweepFront + (wordX - wordStartX);

    for (int k = 0; k < charPainters.length; k++) {
      final double cw = k < charWidths.length ? charWidths[k] : 0;
      final double charStartX = k < charStartXs.length ? charStartXs[k] : 0;
      final EmphasizeState st = k < charStates.length
          ? charStates[k]
          : EmphasizeState.idle;
      final TextPainter painter = charPainters[k];

      final double charGlobalCenter = wordStartX + charStartX + cw / 2;
      final double charAlpha;
      if (!useGradient) {
        charAlpha = solidAlpha;
      } else if (sweepMode) {
        charAlpha =
            dark +
            (bright - dark) *
                sweepAlphaAt(sweepFront, sweepFeather, charGlobalCenter);
      } else {
        charAlpha = _alphaAtX(
          charGlobalCenter,
          transitionStart,
          transitionSpan,
          bright,
          dark,
        );
      }

      final double charX = wordX + charStartX;
      final double charY = wordY;
      final Offset charPos = Offset(charX, charY);

      final bool needEmphasis =
          st.scale != 1.0 ||
          st.glowLevel > 0 ||
          st.offsetXEm != 0 ||
          st.offsetYEm != 0 ||
          st.floatYEm != 0;
      if (needEmphasis) {
        canvas.save();
        final double centerX = charX + cw / 2;
        final double centerY = charY + fontSize * rowHeight / 2;
        canvas.translate(centerX, centerY);
        canvas.scale(st.scale, st.scale);
        canvas.translate(-centerX, -centerY);

        canvas.translate(
          st.offsetXEm * fontSize,
          (st.offsetYEm + st.floatYEm) * fontSize,
        );
      }

      final double charLeftX = wordStartX + charStartX;
      final double charRightX = charLeftX + cw;
      final double charRectH = fontSize * rowHeight;
      final Rect charRect = Rect.fromLTWH(charX, charY, cw, charRectH);
      double leftAlpha = charAlpha;
      double rightAlpha = charAlpha;

      ({List<double> stops, List<Color> colors})? sweepRamp;
      if (useGradient && sweepMode) {
        sweepRamp = sweepRampFor(
          rect: charRect,
          front: sweepFrontCanvas,
          feather: sweepFeather,
          active: Color.fromRGBO(textRed, textGreen, textBlue, bright),
          inactive: Color.fromRGBO(textRed, textGreen, textBlue, dark),
          rtl: false,
        );
      } else if (useGradient) {
        leftAlpha = _alphaAtX(
          charLeftX,
          transitionStart,
          transitionSpan,
          bright,
          dark,
        );
        rightAlpha = _alphaAtX(
          charRightX,
          transitionStart,
          transitionSpan,
          bright,
          dark,
        );
      }
      final bool needGradient =
          sweepRamp != null || (rightAlpha - leftAlpha).abs() >= 0.01;

      if (st.glowLevel > 0) {
        final ({double base, double extra}) glowAlpha = _glowDrawAlpha(
          st.glowLevel,
        );
        final ColorFilter glowTint = _glowTint(
          textRed,
          textGreen,
          textBlue,
          glowAlpha.base,
        );
        final double pad = _glowSpritePad(fontSize);
        final glowRect = Rect.fromLTWH(
          charX - pad,
          charY - pad,
          cw + pad * 2,
          fontSize * rowHeight + pad * 2,
        );

        final String glowKey = '$wordIndex:$k';
        final double? cachedGlowRow = _glowSpriteRowHeight[glowKey];
        if (cachedGlowRow != null && (cachedGlowRow - rowHeight).abs() > 1e-6) {
          _glowSpriteRowHeight.remove(glowKey);
          final old = k < glowSprites.length ? glowSprites[k] : null;
          old?.dispose();
          if (wordIndex < _charGlowSprites.length &&
              k < _charGlowSprites[wordIndex].length) {
            _charGlowSprites[wordIndex][k] = null;
          }
        }
        final ui.Image? sprite = k < glowSprites.length ? glowSprites[k] : null;

        if ((rowHeight - lineHeight).abs() > 1e-6) {
          final String dbg =
              'w$wordIndex:c$k row=${rowHeight.toStringAsFixed(3)} '
              'cached=${cachedGlowRow?.toStringAsFixed(3) ?? 'null'} '
              'sprite=${sprite != null} y=${charY.toStringAsFixed(1)}';
          if (dbg != _lastGlowDebug) {
            _lastGlowDebug = dbg;
            // ignore: avoid_print
            if (kDebugMode) print('[GlowDbg] $dbg');
          }
        }
        if (sprite != null) {
          final Rect srcRect = Rect.fromLTWH(
            0,
            0,
            sprite.width.toDouble(),
            sprite.height.toDouble(),
          );
          final Rect dstRect = Rect.fromLTWH(
            charX - pad,
            charY - pad,
            sprite.width / _glowSpriteSupersample.toDouble(),
            sprite.height / _glowSpriteSupersample.toDouble(),
          );
          _drawGlowSpriteWithRamp(
            canvas: canvas,
            sprite: sprite,
            srcRect: srcRect,
            dstRect: dstRect,
            rampRect: charRect,
            glowAlpha: glowAlpha,
            sweepRamp: sweepRamp,
            leftAlpha: leftAlpha,
            rightAlpha: rightAlpha,
            red: textRed,
            green: textGreen,
            blue: textBlue,
          );
        } else {
          _requestCharGlowSprite(
            wordIndex,
            k,
            painter.text?.toPlainText() ?? '',
            fontSize,
            rowHeight,
          );
          final double rimSigma = _glowRimSigmaEm * fontSize;
          _glowBlurPaint.imageFilter = ImageFilter.blur(
            sigmaX: tvBlurSigma(rimSigma),
            sigmaY: tvBlurSigma(rimSigma),
          );
          _glowBlurPaint.colorFilter = glowTint;
          canvas.saveLayer(glowRect, _glowBlurPaint);
          painter.paint(canvas, charPos);
          canvas.restore();
        }
      }

      final double? cachedCharRow =
          wordIndex < _charImageRowHeights.length &&
              k < _charImageRowHeights[wordIndex].length
          ? _charImageRowHeights[wordIndex][k]
          : null;
      final bool charImgRowMatches =
          cachedCharRow != null && (cachedCharRow - rowHeight).abs() < 1e-6;
      final ui.Image? charImg = charImgRowMatches && k < charImages.length
          ? charImages[k]
          : null;
      if (charImg == null) {
        _requestCharImage(
          wordIndex,
          k,
          painter.text?.toPlainText() ?? '',
          fontSize,
          rowHeight,
        );
      }

      final double softPad = _softPad(fontSize);
      if (needGradient) {
        final double charH = fontSize * rowHeight;
        final Rect charRect = Rect.fromLTWH(charX, charY, cw, charH);
        final Rect charDrawRect = Rect.fromLTWH(
          charX - softPad,
          charY - softPad,
          cw + softPad * 2,
          charH + softPad * 2,
        );
        canvas.saveLayer(_softLayerRect(charRect, fontSize), Paint());
        if (charImg != null) {
          _charImagePaint.colorFilter = const ColorFilter.matrix(<double>[
            1,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
          ]);
          canvas.drawImageRect(
            charImg,
            Rect.fromLTWH(
              0,
              0,
              charImg.width.toDouble(),
              charImg.height.toDouble(),
            ),
            charDrawRect,
            _charImagePaint,
          );
        } else {
          if (k >= lastSetAlphas.length || lastSetAlphas[k] != -1) {
            painter.text = TextSpan(
              text: painter.text?.toPlainText(),
              style: LyricLayout.paintStyle(
                color: const Color.fromRGBO(255, 255, 255, 1.0),
                fontSize: fontSize,
                height: rowHeight,
              ),
            );
            painter.layout();
            if (k < lastSetAlphas.length) lastSetAlphas[k] = -1;
          }
          painter.paint(canvas, charPos);
        }

        final List<Color> gradientColors =
            sweepRamp?.colors ??
            <Color>[
              Color.fromRGBO(textRed, textGreen, textBlue, leftAlpha),
              Color.fromRGBO(textRed, textGreen, textBlue, rightAlpha),
            ];
        final List<double> gradientStops =
            sweepRamp?.stops ?? const <double>[0.0, 1.0];
        _gradientPaint.shader = LinearGradient(
          colors: gradientColors,
          stops: gradientStops,
        ).createShader(charRect);
        _gradientPaint.blendMode = BlendMode.modulate;
        canvas.drawRect(charRect, _gradientPaint);
        canvas.restore();
      } else if (charImg != null) {
        _charImagePaint.colorFilter = ColorFilter.matrix(<double>[
          textRed / 255,
          0,
          0,
          0,
          0,
          0,
          textGreen / 255,
          0,
          0,
          0,
          0,
          0,
          textBlue / 255,
          0,
          0,
          0,
          0,
          0,
          charAlpha,
          0,
        ]);
        canvas.drawImageRect(
          charImg,
          Rect.fromLTWH(
            0,
            0,
            charImg.width.toDouble(),
            charImg.height.toDouble(),
          ),
          Rect.fromLTWH(
            charX - softPad,
            charY - softPad,
            cw + softPad * 2,
            fontSize * rowHeight + softPad * 2,
          ),
          _charImagePaint,
        );
      } else {
        final int alphaStep = (charAlpha * 20).round();
        if (k >= lastSetAlphas.length || lastSetAlphas[k] != alphaStep) {
          painter.text = TextSpan(
            text: painter.text?.toPlainText(),
            style: LyricLayout.paintStyle(
              color: Color.fromRGBO(textRed, textGreen, textBlue, charAlpha),
              fontSize: fontSize,
              height: rowHeight,
            ),
          );
          painter.layout();
          if (k < lastSetAlphas.length) lastSetAlphas[k] = alphaStep;
        }
        painter.paint(canvas, charPos);
      }

      if (needEmphasis) {
        canvas.restore();
      }
    }
  }

  static double _alphaAtX(
    double x,
    double transitionStart,
    double transitionSpan,
    double bright,
    double dark,
  ) {
    if (transitionSpan <= 0) return x <= transitionStart ? bright : dark;
    if (x <= transitionStart) return bright;
    final double t = (x - transitionStart) / transitionSpan;
    if (t >= 1.0) return dark;
    return bright + (dark - bright) * t;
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

  void _paintSolidFallback(
    Canvas canvas,
    Offset offset,
    LyricLine line,
    double fontSize, {
    double maxWidth = double.infinity,
    DuetAlignment alignment = DuetAlignment.defaultAlign,
    double viewportWidth = 0,
    required LyricWrapPlan plan,
  }) {
    if (line.text.isEmpty) return;
    final double alpha = dynamicDarkAlpha;

    final int colorValue = (_isActive && _activeColorValue != null)
        ? _activeColorValue!
        : LyricLayout.textColorValue;
    final int textRed = (colorValue >> 16) & 0xFF;
    final int textGreen = (colorValue >> 8) & 0xFF;
    final int textBlue = colorValue & 0xFF;

    final double mainLineHeight = fontSize * LyricLayout.lineHeight;
    final double wrapLineHeight =
        mainLineHeight * LyricLayout.wrapLineHeightFactor;
    final painter = TextPainter(textDirection: TextDirection.ltr);
    for (int i = 0; i < plan.rowTexts.length; i++) {
      final bool isFirstRow = i == 0;
      painter.text = TextSpan(
        text: plan.rowTexts[i],
        style: LyricLayout.paintStyle(
          color: Color.fromRGBO(textRed, textGreen, textBlue, alpha),
          fontSize: fontSize,
          height: isFirstRow
              ? LyricLayout.lineHeight
              : LyricLayout.lineHeight * LyricLayout.wrapLineHeightFactor,
        ),
      );
      painter.layout(maxWidth: double.infinity);
      final double x = _alignX(
        alignment,
        offset.dx,
        painter.width,
        viewportWidth,
      );
      final double y = isFirstRow
          ? offset.dy
          : offset.dy + mainLineHeight + (i - 1) * wrapLineHeight;
      painter.paint(canvas, Offset(x, y));
    }
    painter.dispose();
  }

  ({double base, double extra}) _glowDrawAlpha(double glowLevel) {
    final double lit = (glowLevel * LyricPreferences.instance.glowIntensity)
        .clamp(0.0, 2.0);
    return (base: lit.clamp(0.0, 1.0), extra: (lit - 1.0).clamp(0.0, 1.0));
  }

  ColorFilter _glowTint(int r, int g, int b, double alpha) => ColorFilter.mode(
    Color.fromRGBO(r, g, b, alpha.clamp(0.0, 1.0)),
    BlendMode.srcIn,
  );

  void _drawGlowSpriteWithRamp({
    required Canvas canvas,
    required ui.Image sprite,
    required Rect srcRect,
    required Rect dstRect,
    required Rect rampRect,
    required ({double base, double extra}) glowAlpha,
    required ({List<double> stops, List<Color> colors})? sweepRamp,
    required double leftAlpha,
    required double rightAlpha,
    required int red,
    required int green,
    required int blue,
  }) {
    final List<double> stops = sweepRamp?.stops ?? const <double>[0.0, 1.0];

    Color rampColor(double textAlpha, double glowBase) => Color.fromRGBO(
      red,
      green,
      blue,
      (textAlpha * glowBase).clamp(0.0, 1.0),
    );

    final List<Color> baseColors = sweepRamp == null
        ? <Color>[
            rampColor(leftAlpha, glowAlpha.base),
            rampColor(rightAlpha, glowAlpha.base),
          ]
        : <Color>[
            for (final Color c in sweepRamp.colors)
              rampColor(c.a, glowAlpha.base),
          ];

    canvas.saveLayer(dstRect, Paint());

    _glowImagePaint.colorFilter = null;
    canvas.drawImageRect(sprite, srcRect, dstRect, _glowImagePaint);

    _glowRampPaint.shader = LinearGradient(
      colors: baseColors,
      stops: _remapStopsToRect(stops: stops, rampRect: rampRect, dst: dstRect),
    ).createShader(dstRect);
    _glowRampPaint.blendMode = BlendMode.modulate;
    canvas.drawRect(dstRect, _glowRampPaint);
    canvas.restore();

    if (glowAlpha.extra > 0) {
      final List<Color> extraColors = sweepRamp == null
          ? <Color>[
              rampColor(leftAlpha, glowAlpha.extra),
              rampColor(rightAlpha, glowAlpha.extra),
            ]
          : <Color>[
              for (final Color c in sweepRamp.colors)
                rampColor(c.a, glowAlpha.extra),
            ];
      canvas.saveLayer(dstRect, Paint());
      _glowPlusPaint.colorFilter = null;
      canvas.drawImageRect(sprite, srcRect, dstRect, _glowPlusPaint);
      _glowRampPaint.shader = LinearGradient(
        colors: extraColors,
        stops: _remapStopsToRect(
          stops: stops,
          rampRect: rampRect,
          dst: dstRect,
        ),
      ).createShader(dstRect);
      _glowRampPaint.blendMode = BlendMode.modulate;
      canvas.drawRect(dstRect, _glowRampPaint);
      canvas.restore();
    }
  }

  static List<double> _remapStopsToRect({
    required List<double> stops,
    required Rect rampRect,
    required Rect dst,
  }) {
    if (dst.width <= 0) return stops;
    final double scale = rampRect.width / dst.width;
    final double shift = (rampRect.left - dst.left) / dst.width;
    return <double>[
      for (final double s in stops) (shift + s * scale).clamp(0.0, 1.0),
    ];
  }

  void _requestCharGlowSprite(
    int wordIndex,
    int charIndex,
    String text,
    double fontSize,
    double rowHeight, {
    bool rebuildOnMismatch = true,
  }) {
    final String key = '$wordIndex:$charIndex';

    if (rebuildOnMismatch) {
      final double? cachedRow = _glowSpriteRowHeight[key];
      if (cachedRow != null && (cachedRow - rowHeight).abs() > 1e-6) {
        _glowSpriteRowHeight.remove(key);
        if (wordIndex < _charGlowSprites.length &&
            charIndex < _charGlowSprites[wordIndex].length) {
          _charGlowSprites[wordIndex][charIndex]?.dispose();
          _charGlowSprites[wordIndex][charIndex] = null;
        }
      }
    } else {
      if (wordIndex < _charGlowSprites.length &&
          charIndex < _charGlowSprites[wordIndex].length &&
          _charGlowSprites[wordIndex][charIndex] != null) {
        return;
      }
      if (_glowSpritePendingRow.containsKey(key)) return;
    }
    if (wordIndex < _charGlowSprites.length &&
        charIndex < _charGlowSprites[wordIndex].length &&
        _charGlowSprites[wordIndex][charIndex] != null) {
      return;
    }

    final double? pendingRow = _glowSpritePendingRow[key];
    if (pendingRow != null && (pendingRow - rowHeight).abs() < 1e-6) {
      return;
    }
    _glowSpritePendingRow[key] = rowHeight;
    _glowSpriteRowHeight[key] = rowHeight;
    final int epoch = _spriteEpoch;

    final double pad = _glowSpritePad(fontSize);
    final double wordH = fontSize * rowHeight;

    if (text.isEmpty || wordH <= 0) {
      _glowSpritePendingRow.remove(key);
      _glowSpriteRowHeight.remove(key);
      return;
    }

    _renderGlowSpriteImage(text, fontSize, pad, rowHeight).then((image) {
      _glowSpritePendingRow.remove(key);
      if (image == null) return;
      if (epoch != _spriteEpoch) {
        image.dispose();
        return;
      }

      final double? curRow = _glowSpriteRowHeight[key];
      if (curRow == null || (curRow - rowHeight).abs() > 1e-6) {
        image.dispose();
        return;
      }
      if (wordIndex < _charGlowSprites.length &&
          charIndex < _charGlowSprites[wordIndex].length) {
        _charGlowSprites[wordIndex][charIndex]?.dispose();
        _charGlowSprites[wordIndex][charIndex] = image;
      }
    });
  }

  Future<ui.Image?> _renderGlowSpriteImage(
    String text,
    double fontSize,
    double pad,
    double rowHeight,
  ) async {
    try {
      final double ss = _glowSpriteSupersample.toDouble();
      final TextPainter fillPainter =
          TextPainter(textDirection: TextDirection.ltr)
            ..text = TextSpan(
              text: text,
              style: TextStyle(
                color: const Color.fromRGBO(255, 255, 255, 1.0),

                fontSize: fontSize * ss,
                height: rowHeight,
                fontFamily: LyricLayout.fontFamily,
                fontWeight: LyricLayout.fontWeight,
              ),
            )
            ..layout();
      final int imgW = (fillPainter.width + pad * 2 * ss).ceil();

      final int imgH = (fontSize * ss * rowHeight + pad * 2 * ss).ceil();
      if (imgW <= 0 || imgH <= 0) {
        fillPainter.dispose();
        return null;
      }

      final recorder = ui.PictureRecorder();
      final glowCanvas = Canvas(recorder);
      final Rect bounds = Rect.fromLTWH(0, 0, imgW.toDouble(), imgH.toDouble());
      final Offset at = Offset(pad * ss, pad * ss);

      const List<double> sigmasEm = <double>[
        _glowRimSigmaEm,
        _glowBloomSigmaEm,
        _glowHazeSigmaEm,
      ];
      const List<double> weights = <double>[
        _glowRimWeight,
        _glowBloomWeight,
        _glowHazeWeight,
      ];
      for (int layer = 0; layer < sigmasEm.length; layer++) {
        final double sigma = sigmasEm[layer] * fontSize * ss;

        glowCanvas.saveLayer(
          bounds,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
              sigmaX: tvBlurSigma(sigma),
              sigmaY: tvBlurSigma(sigma),
            )
            ..color = Color.fromRGBO(255, 255, 255, weights[layer]),
        );
        fillPainter.paint(glowCanvas, at);
        glowCanvas.restore();
      }
      fillPainter.dispose();

      final picture = recorder.endRecording();
      final image = await picture.toImage(imgW, imgH);

      picture.dispose();
      return image;
    } catch (_) {
      return null;
    }
  }

  void _requestCharImage(
    int wordIndex,
    int charIndex,
    String text,
    double fontSize,
    double rowHeight, {
    bool rebuildOnMismatch = true,
  }) {
    if (fontSize <= 0 || rowHeight <= 0 || text.isEmpty) return;
    final String key = '$wordIndex:$charIndex';
    final bool hasCell =
        wordIndex < _charImages.length &&
        charIndex < _charImages[wordIndex].length;
    if (!hasCell) return;
    final ui.Image? cachedImg = _charImages[wordIndex][charIndex];
    final double cachedRow =
        wordIndex < _charImageRowHeights.length &&
            charIndex < _charImageRowHeights[wordIndex].length
        ? _charImageRowHeights[wordIndex][charIndex]
        : -1;
    final bool pending = _charImagePending.contains(key);
    if (!rebuildOnMismatch) {
      if (cachedImg != null || pending) return;
    } else {
      final bool rowMatches = (cachedRow - rowHeight).abs() < 1e-6;
      if (cachedImg != null && rowMatches) return;

      if (cachedImg != null && !rowMatches) {
        cachedImg.dispose();
        _charImages[wordIndex][charIndex] = null;
      }
      if (pending) return;
    }
    _charImagePending.add(key);

    _charImageRowHeights[wordIndex][charIndex] = rowHeight;
    final int epoch = _spriteEpoch;
    _renderCharImage(text, fontSize, rowHeight).then((image) {
      _charImagePending.remove(key);
      if (image == null) return;
      final bool stillWanted =
          epoch == _spriteEpoch &&
          wordIndex < _charImageRowHeights.length &&
          charIndex < _charImageRowHeights[wordIndex].length &&
          (_charImageRowHeights[wordIndex][charIndex] - rowHeight).abs() < 1e-6;
      if (!stillWanted) {
        image.dispose();
        return;
      }
      if (wordIndex < _charImages.length &&
          charIndex < _charImages[wordIndex].length) {
        _charImages[wordIndex][charIndex]?.dispose();
        _charImages[wordIndex][charIndex] = image;
      }
    });
  }

  static const int _charImageSupersample = 3;

  void _requestWordGlyph(int wordIndex, double rowHeight) {
    if (!_glyphBlitActive) return;
    if (wordIndex < 0 || wordIndex >= _wordGlyphImages.length) return;
    if (_wordGlyphPending.contains(wordIndex)) return;
    if (_wordGlyphImages[wordIndex] != null &&
        (_wordGlyphRowHeights[wordIndex] - rowHeight).abs() < 1e-6) {
      return;
    }
    final LyricLine? line = _boundLine;
    if (line == null || wordIndex >= line.words.length) return;
    final double fontSize = _boundFontSize;
    final double wordWidth = wordIndex < _wordWidths.length
        ? _wordWidths[wordIndex]
        : 0;
    if (fontSize <= 0 || wordWidth <= 0 || rowHeight <= 0) return;
    _wordGlyphPending.add(wordIndex);
    final int epoch = _wordGlyphEpoch;
    _renderWordGlyph(
      line.words[wordIndex].text,
      fontSize,
      rowHeight,
      wordWidth,
    ).then((ui.Image? image) {
      _wordGlyphPending.remove(wordIndex);
      if (image == null) return;
      if (epoch != _wordGlyphEpoch) {
        image.dispose();
        return;
      }
      if (wordIndex < _wordGlyphImages.length) {
        _wordGlyphImages[wordIndex]?.dispose();
        _wordGlyphImages[wordIndex] = image;
        _wordGlyphRowHeights[wordIndex] = rowHeight;
      }
    });
  }

  Future<ui.Image?> _renderWordGlyph(
    String text,
    double fontSize,
    double rowHeight,
    double wordWidth,
  ) async {
    try {
      final double renderFontSize = fontSize * _wordGlyphSupersample;

      final double padRender = _softPad(fontSize) * _wordGlyphSupersample;
      final TextPainter textPainter =
          TextPainter(textDirection: TextDirection.ltr)
            ..text = TextSpan(
              text: text,
              style: LyricLayout.paintStyle(
                color: const Color.fromRGBO(255, 255, 255, 1.0),
                fontSize: renderFontSize,
                height: rowHeight,
                softSigma: LyricLayout.softEdgeAntiAlias
                    ? LyricLayout.softEdgeSigma(fontSize) *
                          _wordGlyphSupersample
                    : null,
              ),
            )
            ..layout();
      final int imgW =
          (wordWidth * _wordGlyphSupersample).ceil() + (padRender * 2).ceil();
      final int imgH =
          (renderFontSize * rowHeight).ceil() + (padRender * 2).ceil();
      if (imgW <= 0 || imgH <= 0) {
        textPainter.dispose();
        return null;
      }
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      textPainter.paint(canvas, Offset(padRender, padRender));
      textPainter.dispose();
      final ui.Picture picture = recorder.endRecording();
      final ui.Image image = await picture.toImage(imgW, imgH);

      picture.dispose();
      return image;
    } catch (_) {
      return null;
    }
  }

  bool _blitWordGlyph(
    Canvas canvas,
    int wordIndex,
    double wordX,
    double wordY,
    double width,
    double fontSize,
    double rowHeight,
  ) {
    if (!_glyphBlitActive) return false;
    if (wordIndex < 0 || wordIndex >= _wordGlyphImages.length) return false;
    final ui.Image? image = _wordGlyphImages[wordIndex];
    if (image == null) return false;
    if ((_wordGlyphRowHeights[wordIndex] - rowHeight).abs() > 1e-6)
      return false;

    final double pad = _softPad(fontSize);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(
        wordX - pad,
        wordY - pad,
        width + pad * 2,
        fontSize * rowHeight + pad * 2,
      ),
      _wordGlyphPaint,
    );
    return true;
  }

  double _softPad(double fontSize) =>
      LyricLayout.softEdgeAntiAlias ? LyricLayout.softEdgePad(fontSize) : 0;

  Rect _softLayerRect(Rect rect, double fontSize) {
    final double pad = _softPad(fontSize);
    return pad > 0 ? rect.inflate(pad) : rect;
  }

  ColorFilter _wordGlyphTint(int r, int g, int b, double a) =>
      ColorFilter.matrix(<double>[
        r / 255,
        0,
        0,
        0,
        0,
        0,
        g / 255,
        0,
        0,
        0,
        0,
        0,
        b / 255,
        0,
        0,
        0,
        0,
        0,
        a,
        0,
      ]);

  Future<ui.Image?> _renderCharImage(
    String text,
    double fontSize,
    double rowHeight,
  ) async {
    try {
      final double renderFontSize = fontSize * _charImageSupersample;

      final double padRender = _softPad(fontSize) * _charImageSupersample;
      final textPainter = TextPainter(textDirection: TextDirection.ltr)
        ..text = TextSpan(
          text: text,
          style: LyricLayout.paintStyle(
            color: const Color.fromRGBO(255, 255, 255, 1.0),
            fontSize: renderFontSize,
            height: rowHeight,
            softSigma: LyricLayout.softEdgeAntiAlias
                ? LyricLayout.softEdgeSigma(fontSize) * _charImageSupersample
                : null,
          ),
        )
        ..layout();
      final int imgW = textPainter.width.ceil() + (padRender * 2).ceil();
      final int imgH =
          (renderFontSize * rowHeight).ceil() + (padRender * 2).ceil();
      if (imgW <= 0 || imgH <= 0) {
        textPainter.dispose();
        return null;
      }
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      textPainter.paint(canvas, Offset(padRender, padRender));
      textPainter.dispose();
      final picture = recorder.endRecording();
      final image = await picture.toImage(imgW, imgH);

      picture.dispose();
      return image;
    } catch (_) {
      return null;
    }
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
      '[LyricWrap] WR hasWord=${line.hasWordTiming} '
      'text="${line.text}" maxW=${maxWidth.toStringAsFixed(1)} fs=$fontSize',
    );
    if (line.hasWordTiming) {
      sb.write(' planRows=${plan.rowCount} starts=${plan.rowStarts}');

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
      sb.write(' words[');
      for (int i = 0; i < line.words.length; i++) {
        sb.write(
          '"${line.words[i].text}"(${_wordWidths[i].toStringAsFixed(1)}) ',
        );
      }
      sb.write(']');
    }
    // ignore: avoid_print
    if (kDebugMode) print(sb.toString());
  }

  void prepareFor(LyricLine line, double fontSize) {
    if (identical(_boundLine, line) &&
        _boundFontSize == fontSize &&
        _boundFontWeight == LyricPreferences.instance.fontWeightValue &&
        _boundLineHeight == LyricLayout.lineHeight &&
        _boundSoftEdge == LyricLayout.softEdgeAntiAlias) {
      return;
    }
    _ensureBound(line, fontSize);
  }

  void _ensureBound(LyricLine line, double fontSize) {
    final sameLine = identical(_boundLine, line);
    final sameFontSize = _boundFontSize == fontSize;
    final sameFontWeight =
        _boundFontWeight == LyricPreferences.instance.fontWeightValue;
    final sameLineHeight = _boundLineHeight == LyricLayout.lineHeight;
    final bool sameSoftEdge = _boundSoftEdge == LyricLayout.softEdgeAntiAlias;
    if (sameLine &&
        sameFontSize &&
        sameFontWeight &&
        sameLineHeight &&
        sameSoftEdge &&
        _wordPainters.length == line.words.length) {
      return;
    }
    _boundLine = line;
    _boundFontSize = fontSize;
    _boundFontWeight = LyricPreferences.instance.fontWeightValue;
    _boundLineHeight = LyricLayout.lineHeight;
    _boundSoftEdge = LyricLayout.softEdgeAntiAlias;

    _isMetadataLine = EmphasizeEffect.shouldSkipEmphasizeForLine(line);

    for (final painter in _wordPainters) {
      painter?.dispose();
    }
    for (final charList in _charPainters) {
      for (final p in charList) {
        p.dispose();
      }
    }

    final double dark = _unplayedTextAlpha;

    _spriteEpoch++;
    for (final charList in _charGlowSprites) {
      for (final img in charList) {
        img?.dispose();
      }
    }
    _glowSpritePendingRow.clear();
    _glowSpriteRowHeight.clear();

    for (final charList in _charImages) {
      for (final img in charList) {
        img?.dispose();
      }
    }
    _charImagePending.clear();
    _charImageRowHeights = const <List<double>>[];

    _wordGlyphEpoch++;
    for (final ui.Image? img in _wordGlyphImages) {
      img?.dispose();
    }
    _wordGlyphPending.clear();

    _wordWidths = List<double>.filled(line.words.length, 0);

    _wordPainters = List<TextPainter?>.filled(line.words.length, null);

    _wordEmphasisFlags = List<bool>.filled(line.words.length, false);

    _wordStartXs = List<double>.filled(line.words.length, 0);

    _wordAlphas = List<double>.filled(line.words.length, dark);
    _wordYOffsets = List<double>.filled(line.words.length, 0);
    _lastSetAlphas = List<int>.filled(line.words.length, -2);

    _charPainters = List.generate(
      line.words.length,
      (_) => const <TextPainter>[],
    );
    _charWidths = List.generate(line.words.length, (_) => const <double>[]);
    _charStartXs = List.generate(line.words.length, (_) => const <double>[]);
    _lastSetCharAlphas = List.generate(line.words.length, (_) => const <int>[]);
    _emphasizeCharStates = List.generate(
      line.words.length,
      (_) => const <EmphasizeState>[],
    );
    _charGlowSprites = List.generate(
      line.words.length,
      (_) => const <ui.Image?>[],
    );

    _charImages = List.generate(line.words.length, (_) => const <ui.Image?>[]);

    _charImageRowHeights = List.generate(
      line.words.length,
      (_) => const <double>[],
    );
    _charImagePending.clear();

    _glyphBlitActive =
        !debugDisableGlyphBlit &&
        defaultTargetPlatform == TargetPlatform.windows &&
        LyricPreferences.instance.liftHeightPx > 0.01;
    _wordGlyphImages = List<ui.Image?>.filled(line.words.length, null);
    _wordGlyphRowHeights = List<double>.filled(line.words.length, -1);

    _waveAnchorPosMs = List<double>.filled(line.words.length, -1);
    _waveAdvanceMs = List<double>.filled(line.words.length, 0);
    _waveBumpPhases = List.generate(line.words.length, (_) => const <double>[]);
    _waveFloatPhases = List.generate(
      line.words.length,
      (_) => const <double>[],
    );

    double accumWidth = 0;
    for (int i = 0; i < line.words.length; i++) {
      _wordEmphasisFlags[i] = EmphasizeEffect.shouldEmphasize(
        line.words[i],
        thresholdMs: thresholdMs,
      );

      _wordPainters[i] = TextPainter(textDirection: TextDirection.ltr)
        ..text = TextSpan(
          text: line.words[i].text,
          style: TextStyle(
            fontSize: fontSize,
            height: LyricLayout.lineHeight,

            fontFamily: LyricLayout.fontFamily,
            fontWeight: LyricLayout.fontWeight,
          ),
        )
        ..layout();
      _wordWidths[i] = _wordPainters[i]!.width;
      if (_wordEmphasisFlags[i]) {
        final List<int> runes = line.words[i].text.runes.toList();
        final int n = runes.length;
        final List<TextPainter> chars = List.generate(
          n,
          (_) => TextPainter(textDirection: TextDirection.ltr),
        );
        final List<double> widths = List<double>.filled(n, 0);
        final List<double> starts = List<double>.filled(n, 0);
        for (int k = 0; k < n; k++) {
          final String charText = String.fromCharCode(runes[k]);
          chars[k].text = TextSpan(
            text: charText,
            style: TextStyle(
              color: const Color.fromRGBO(255, 255, 255, 1.0),
              fontSize: fontSize,
              height: LyricLayout.lineHeight,
              fontFamily: LyricLayout.fontFamily,
              fontWeight: LyricLayout.fontWeight,
            ),
          );
          chars[k].layout();
          widths[k] = chars[k].width;
        }

        final List<double>? shapedStarts = shapedCharStarts(
          wordPainter: _wordPainters[i]!,
          text: line.words[i].text,
          runes: runes,
        );
        if (shapedStarts != null) {
          starts.setAll(0, shapedStarts);
        } else {
          double charAccum = 0;
          for (int k = 0; k < n; k++) {
            starts[k] = charAccum;
            charAccum += widths[k];
          }
        }
        _charPainters[i] = chars;
        _charWidths[i] = widths;
        _charStartXs[i] = starts;
        _lastSetCharAlphas[i] = List<int>.filled(n, -2);
        _emphasizeCharStates[i] = List<EmphasizeState>.filled(
          n,
          EmphasizeState.idle,
        );
        _charGlowSprites[i] = List<ui.Image?>.filled(n, null);

        _charImages[i] = List<ui.Image?>.filled(n, null);

        _charImageRowHeights[i] = List<double>.filled(n, -1);

        _waveBumpPhases[i] = List<double>.filled(n, 1.0);
        _waveFloatPhases[i] = List<double>.filled(n, 1.0);
      }
      _wordStartXs[i] = accumWidth;
      accumWidth += _wordWidths[i];
    }

    if (_wordWidths.isEmpty) {
      _transitionHalfWidth = 0;
    } else {
      double sum = 0;
      for (final w in _wordWidths) {
        sum += w;
      }
      _transitionHalfWidth = sum / _wordWidths.length;
    }

    _wordInkSpans = _buildWordInkSpans(line);
    _sweepPath = LyricSweepPath(_wordInkSpans);
    _sweepFront = 0;
  }

  List<LyricInkSpan> _buildWordInkSpans(LyricLine line) {
    final List<LyricInkSpan> spans = List<LyricInkSpan>.filled(
      line.words.length,
      const LyricInkSpan(0, 0),
    );
    for (int i = 0; i < line.words.length; i++) {
      final double startX = i < _wordStartXs.length ? _wordStartXs[i] : 0;
      final double width = i < _wordWidths.length ? _wordWidths[i] : 0;
      final String text = line.words[i].text;
      double left = double.infinity;
      double right = double.negativeInfinity;
      final TextPainter? painter = i < _wordPainters.length
          ? _wordPainters[i]
          : null;
      if (painter != null && text.isNotEmpty) {
        try {
          final List<TextBox> boxes = painter.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length),
          );
          for (final TextBox box in boxes) {
            if (!box.left.isFinite || !box.right.isFinite) continue;
            if (box.right <= box.left) continue;
            if (box.left < left) left = box.left;
            if (box.right > right) right = box.right;
          }
        } catch (_) {}
      }
      if (right > left) {
        spans[i] = LyricInkSpan(startX + left, startX + right);
      } else {
        spans[i] = LyricInkSpan(startX, startX + width);
      }
    }
    return spans;
  }

  @visibleForTesting
  static List<double>? shapedCharStarts({
    required TextPainter wordPainter,
    required String text,
    required List<int> runes,
  }) {
    final int n = runes.length;
    if (n == 0 || text.isEmpty) return null;
    final List<double> starts = List<double>.filled(n, 0);
    int cuOffset = 0;
    double lastRight = 0;
    for (int k = 0; k < n; k++) {
      final int cuLength = runes[k] > 0xFFFF ? 2 : 1;
      final int start = cuOffset;
      final int end = cuOffset + cuLength;
      cuOffset = end;
      if (end > text.length) return null;
      final List<TextBox> boxes;
      try {
        boxes = wordPainter.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
        );
      } catch (_) {
        return null;
      }
      if (boxes.isEmpty) return null;
      final TextBox box = boxes.last;
      if (!box.left.isFinite || !box.right.isFinite || box.right <= box.left) {
        return null;
      }
      if (k > 0 && box.left < starts[k - 1] - 0.01) return null;
      starts[k] = box.left;
      lastRight = box.right;
    }

    if (starts[0].abs() > 1.0) return null;
    if ((lastRight - wordPainter.width).abs() > 1.5) return null;
    return starts;
  }

  void reset() {
    _isActive = false;
    _scale = LyricLayout.inactiveScale;
    _boundLine = null;
    _activeColorValue = null;
    _boundFontSize = -1;
    _boundFontWeight = -1;
    _boundLineHeight = -1;
    _boundSoftEdge = false;
    _wordWidths = const <double>[];
    _wordStartXs = const <double>[];
    _currentWordIdx = -1;
    _intraWordProgress = 0.0;
    _maskX = -1.0;
    _transitionHalfWidth = 0;

    _wordInkSpans = const <LyricInkSpan>[];
    _sweepPath = null;
    _sweepFront = 0;

    _wordEmphasisFlags = const <bool>[];
    _isMetadataLine = false;

    for (final painter in _wordPainters) {
      painter?.dispose();
    }
    for (final charList in _charPainters) {
      for (final p in charList) {
        p.dispose();
      }
    }
    _wordPainters = const <TextPainter?>[];
    _wordAlphas = const <double>[];
    _wordYOffsets = const <double>[];
    _lastSetAlphas = const <int>[];

    _emphasizeCharStates = const <List<EmphasizeState>>[];
    _charPainters = const <List<TextPainter>>[];
    _charWidths = const <List<double>>[];
    _charStartXs = const <List<double>>[];
    _lastSetCharAlphas = const <List<int>>[];

    _spriteEpoch++;
    for (final charList in _charGlowSprites) {
      for (final img in charList) {
        img?.dispose();
      }
    }
    _charGlowSprites = const <List<ui.Image?>>[];
    _glowSpritePendingRow.clear();
    _glowSpriteRowHeight.clear();

    for (final charList in _charImages) {
      for (final img in charList) {
        img?.dispose();
      }
    }
    _charImages = const <List<ui.Image?>>[];
    _charImageRowHeights = const <List<double>>[];
    _charImagePending.clear();

    for (final ui.Image? img in _wordGlyphImages) {
      img?.dispose();
    }
    _wordGlyphImages = const <ui.Image?>[];
    _wordGlyphRowHeights = const <double>[];
    _wordGlyphPending.clear();

    _lastAuxPaintPlan = null;
    _lastAuxPaintAlpha = -1;

    _waveAnchorPosMs = const <double>[];
    _waveAdvanceMs = const <double>[];
    _waveBumpPhases = const <List<double>>[];
    _waveFloatPhases = const <List<double>>[];
  }

  void dispose() {
    reset();
    _translationPainter.dispose();
  }
}
