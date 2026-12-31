library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';

import '../../core/utils/app_haptics.dart';
import 'package:flutter/material.dart';

import '../../core/build_flags.dart';
import '../../core/services/player_frame_driver.dart';
import '../../core/utils/lyric_wrap_plan.dart';
import 'controllers/lyric_scroll_controller.dart';
import 'animation/spring.dart';
import 'layout/duet_layout.dart';
import 'layout/lyric_aux_scope.dart';
import 'layout/lyric_layout.dart';
import 'layout/lyric_preferences.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/lyric_line.dart';
import 'package:coolquack_music/widgets/apple_lyrics/models/aux_text_image.dart';
import 'renderers/emphasize_effect.dart';
import 'renderers/interlude_dots.dart';
import 'renderers/line_renderer.dart';
import 'renderers/word_renderer.dart';
import 'utils/lyric_line_color.dart';

double _minLegibleLineScale(double fontSize) {
  final floor = LyricLayout.clampReadableFontSize(0);
  if (fontSize <= 0 || floor >= fontSize) return 1.0;
  return floor / fontSize;
}

LyricPosition effectiveLyricPosition() =>
    LyricPreferences.instance.useDuetLayout
    ? LyricPosition.left
    : LyricPreferences.instance.lyricPosition;

DuetAlignment _duetAlignmentForPosition(LyricPosition position) =>
    switch (position) {
      LyricPosition.center => DuetAlignment.center,
      LyricPosition.right => DuetAlignment.right,
      LyricPosition.left => DuetAlignment.defaultAlign,
    };

class AppleLyricsView extends StatefulWidget {
  final List<LyricLine> lines;

  final int currentTimeMs;

  final bool isPlaying;

  final bool playbackNotReady;

  final void Function(int timeMs)? onSeek;

  final bool enableScale;

  final bool forceDarkBackground;

  final bool enableInterludeDots;

  final bool doubleTapToJump;

  final Color? accentColor;

  final int? songBpm;

  final ValueListenable<Duration>? positionListenable;

  final int Function(Duration)? adaptTimeMs;

  final VoidCallback? onLongPress;

  final void Function(bool holding)? onUserScrollingChanged;

  final void Function(int lineIndex)? onScrollFocusLineChanged;

  const AppleLyricsView({
    super.key,
    required this.lines,
    required this.currentTimeMs,
    this.isPlaying = false,
    this.playbackNotReady = false,
    this.onSeek,
    this.enableScale = true,
    this.forceDarkBackground = false,
    this.enableInterludeDots = true,
    this.doubleTapToJump = false,
    this.accentColor,
    this.songBpm,
    this.positionListenable,
    this.adaptTimeMs,
    this.onLongPress,
    this.onUserScrollingChanged,
    this.onScrollFocusLineChanged,
  });

  @visibleForTesting
  static int findCurrentLineIndex(List<LyricLine> lines, int currentTimeMs) {
    if (lines.isEmpty) return -1;

    int lo = 0, hi = lines.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (lines[mid].startTime <= currentTimeMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }

    return lo > 0 ? lo - 1 : 0;
  }

  @visibleForTesting
  static int effectiveLineEndTime(LyricLine line) {
    final int lineEnd = line.endTime;
    if (line.words.isEmpty) return lineEnd;
    final LyricWord lastWord = line.words.last;
    final int wordEnd = lastWord.startTime + lastWord.duration;
    return math.min(lineEnd, wordEnd);
  }

  @override
  State<AppleLyricsView> createState() => _AppleLyricsViewState();
}

class _AppleLyricsViewState extends State<AppleLyricsView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  bool _isTickerRunning = false;

  double _lastRepaintPosY = 0;
  double _lastRepaintBlurFade = 0;
  double _lastRepaintEntryBlur = -1;
  double _lastRepaintInterludeProgress = 0;

  int _lastRepaintAuxGeneration = -1;
  int _lastRepaintCurrentLineIndex = -1;

  int _lastRepaintFocusIndex = -2;
  bool _lastRepaintVisualHold = false;
  int _lastRepaintLinesGeneration = -1;
  int _lastRepaintLineHeightsGeneration = -1;
  int _lastRepaintLineTopsGeneration = -1;

  final LyricScrollController _scrollController = LyricScrollController();
  final InterludeDots _interludeDots = InterludeDots();
  final EmphasizeEffect _emphasizeEffect = EmphasizeEffect();

  final Map<int, Spring> _perLineScaleSprings = {};

  List<double> _reusedPerLineScales = const <double>[];

  int _glowThresholdMs = 500;

  final Map<int, WordRenderer> _wordRenderers = <int, WordRenderer>{};

  final Map<int, LineRenderer> _lineRenderers = <int, LineRenderer>{};

  int _currentLineIndex = -1;

  int _earlySwitchTarget = -1;

  int _earlyTimedLine = -1;

  int _earlySwitchAnchorMs = -1;

  bool get _visualHold => _earlySwitchTarget >= 0;

  double _entryFadeDurationMs = 500.0;

  static const int _earlyMinLeadMs = 420;

  bool _lastBlurVisualHold = false;

  @visibleForTesting
  Map<int, int> get blurLevelsForTest => _cachedBlurLevels;

  @visibleForTesting
  double get blurFadeForTest => _blurFade;

  @visibleForTesting
  int get earlySwitchTargetForTest => _earlySwitchTarget;

  @visibleForTesting
  bool get visualHoldForTest => _visualHold;

  @visibleForTesting
  int get currentLineIndexForTest => _currentLineIndex;
  Offset? _tapDownPosition;

  int _currentTimeMsCache = -1;
  Object? _linesCacheRef;

  int _authorityTimeMs = 0;

  @visibleForTesting
  int get authorityTimeMsForTest => _authorityTimeMs;

  double _smoothPosMs = 0;
  int _lastAuthorityPosMs = -1;

  @visibleForTesting
  double get smoothPosMsForTest => _smoothPosMs;

  static const int _smoothPosSeekJumpMs = 500;
  static const double _smoothPosCorrRate = 20.0;

  static const double _smoothPosRewindToleranceMs = 200.0;

  bool _ecoDriverBound = false;

  static const double _tickerGapResumeThreshold = 0.5;

  bool _ecoUnlocked = false;

  @visibleForTesting
  bool get ecoUnlockedForTest => _ecoUnlocked;

  @visibleForTesting
  bool get ecoDriverIsTimerForTest => _ecoDriverBound && !_isTickerRunning;

  @visibleForTesting
  bool get ecoTimerActiveForTest => _ecoDriverBound;

  @visibleForTesting
  LyricScrollController get scrollControllerForTest => _scrollController;

  bool _lifecycleSuspended = false;

  bool _tickerModeMuted = false;

  bool _resumeGapPending = false;

  @visibleForTesting
  bool get interludeDotsActiveForTest => _interludeDots.shouldRender;

  @visibleForTesting
  bool get interludeDotsInExitPhaseForTest => _interludeDots.isInExitPhase;

  @visibleForTesting
  double get interludeDotsAnimationMsForTest => _interludeDots.animationTimeMs;

  @visibleForTesting
  double get interludeExpandProgressForTest => _interludeExpandProgress;

  @visibleForTesting
  int get interludeAnchorIndexForTest => _lastActiveAnchorIdx;

  @visibleForTesting
  double interludeOffsetBeforeForTest(int i) => _interludeOffsetBefore(i);

  @visibleForTesting
  int get focusLineIndexForTest => _focusLineIndex;

  @visibleForTesting
  int blurLevelForTest(int i) => _computeLineBlurRaw(i);

  @visibleForTesting
  double get interludePlaceholderHeightForTest => _interludePlaceholderHeight;

  @visibleForTesting
  double interludeSlotTopForTest(int anchorIdx) => _interludeSlotTop(anchorIdx);

  @visibleForTesting
  double auxSubHeightForTest(int i) => _auxSubHeightOf(i);

  @visibleForTesting
  double lineScaleForTest(int i) => i >= 0 && i < _reusedPerLineScales.length
      ? _reusedPerLineScales[i]
      : double.nan;

  @visibleForTesting
  double get scrollPosYForTest => _scrollController.posY;

  @visibleForTesting
  double get scrollTargetForTest => _scrollController.currentTarget;

  @visibleForTesting
  double lineScreenYForTest(int i) {
    final double fs = _cachedFontSize > 0 ? _cachedFontSize : 0;
    final double mainH = fs * LyricLayout.lineHeight;
    final double top =
        (i < _lineTops.length ? _lineTops[i] : i * mainH) +
        _interludeOffsetBefore(i) +
        _transDeltaBefore(i);
    return top + _scrollController.posY + _effectiveLineOffset(i);
  }

  @visibleForTesting
  bool get lastSwitchWasFastForTest => _lastSwitchWasFast;

  @visibleForTesting
  int get cascadeTopLineForTest => _cascadeTopLine;

  @visibleForTesting
  bool cascadeLineHeldForTest(int i) => (_delayStartTimes[i] ?? -1) >= 0;

  @visibleForTesting
  int cascadeStartLineForTest(int anchorLine) =>
      _cascadeStartLineFor(anchorLine);

  @visibleForTesting
  bool get cascadeRoundActiveForTest => _cascadeRound != null;

  @visibleForTesting
  double auxProgressForTest(int i) => _auxProgressAt(i);

  @visibleForTesting
  double auxTargetForTest(int i) => _auxTargetAt(i);

  @visibleForTesting
  double auxDeltaBeforeForTest(int i) => _transDeltaBefore(i);

  @visibleForTesting
  double auxExtraForTest(int i) => _transExtraHeightFor(i);

  @visibleForTesting
  bool get auxAnimatingForTest => _auxAnimating.isNotEmpty;

  @visibleForTesting
  double sweepFrontForTest(int i) =>
      // ignore: invalid_use_of_visible_for_testing_member
      _wordRenderers[i]?.sweepFrontDebug ?? double.nan;

  int _lastInterludeCheckTimeMs = -1;

  int? _activeLineColorValue;

  int? _aboveLineColorValue;

  int _overscan = 10;

  double _blurFade = 1.0;

  static const double _kBrowseBlurFade = 0.12;

  double get _clearLayerBlurFade {
    final double f = _blurFade.clamp(0.0, 1.0);
    return 1.0 - (1.0 - f) * (1.0 - f);
  }

  double _blurLevelFade = 1.0;

  double _lastRepaintBlurLevelFade = 1.0;

  double _entryBlurProgress = 1.0;

  int _cachedBlurLineIndex = -1;

  bool _cachedBlurHeadSlot = false;
  Map<int, int> _cachedBlurLevels = const {};

  final Map<int, (ui.Image image, String signature)> _lineBlurImages = {};

  final Map<int, (ui.Image image, String signature)> _auxBlurImages = {};

  final Map<int, (Object token, String signature)> _lineBlurPending = {};
  final Map<int, (Object token, String signature)> _auxBlurPending = {};

  final Map<int, AuxTextImage> _auxTextImages = {};
  final Map<int, String> _auxTextSignatures = {};
  final Map<int, (Object token, String signature)> _auxTextPending = {};

  int _auxTextImageFocus = -1;

  final Map<int, ({ui.Image image, int blurLevel})> _lineBlurFading = {};
  final Map<int, ({ui.Image image, int blurLevel})> _auxBlurFading = {};

  double _crossfadeOldWeight(double p, double baseOpacity, double bakedAlpha) {
    final double a = (baseOpacity * bakedAlpha).clamp(0.0, 1.0);
    final double denom = 1.0 - a * p;
    return denom <= 0.0 ? 0.0 : (1.0 - p) / denom;
  }

  void _disposeFadingBlurs() {
    for (final entry in _lineBlurFading.values) {
      entry.image.dispose();
    }
    _lineBlurFading.clear();
    for (final entry in _auxBlurFading.values) {
      entry.image.dispose();
    }
    _auxBlurFading.clear();
  }

  void _finishBlurLevelFade() {
    _blurLevelFade = 1.0;

    _lastRepaintBlurLevelFade = -1.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _disposeFadingBlurs();
    });
  }

  void _stashFadingBlur({
    required Map<int, ({ui.Image image, int blurLevel})> fading,
    required int lineIndex,
    required (ui.Image, String)? old,
  }) {
    if (old == null) return;
    final String geomSig = _blurGeometrySig();
    final int? oldLevel =
        LyricPreferences.instance.blurLevelCrossfade &&
            old.$2.startsWith('$geomSig|')
        ? int.tryParse(old.$2.split('|').last)
        : null;
    if (oldLevel == null || oldLevel <= 0) {
      old.$1.dispose();
      return;
    }

    fading[lineIndex]?.image.dispose();
    fading[lineIndex] = (image: old.$1, blurLevel: oldLevel);
    if (_blurLevelFade >= 1.0) {
      _blurLevelFade = 0.0;

      if (!_isTickerRunning && !_ecoDriverBound) _syncEcoDriver();
    }
  }

  @visibleForTesting
  double get blurLevelFadeForTest => _blurLevelFade;

  @visibleForTesting
  double get entryBlurProgressForTest => _entryBlurProgress;

  @visibleForTesting
  bool get hasFadingBlurForTest =>
      _lineBlurFading.isNotEmpty || _auxBlurFading.isNotEmpty;

  @visibleForTesting
  Future<ui.Image?> Function(int, int, DuetAlignment)? lineBlurRendererForTest;

  @visibleForTesting
  Future<ui.Image?> Function(int, int, DuetAlignment)? auxBlurRendererForTest;

  @visibleForTesting
  Future<AuxTextImage?> Function(int lineIndex)? auxTextRendererForTest;

  @visibleForTesting
  Map<int, AuxTextImage> get auxTextImagesForTest => _auxTextImages;

  List<DuetAlignment> get duetAlignmentsForTest => _duetAlignments;

  @visibleForTesting
  void syncAuxTextImagesForTest(int focus) => _syncAuxTextImages(focus);

  @visibleForTesting
  List<({int? tint, double opacity})>? debugBlurDraws;

  @visibleForTesting
  void updateLineBlurCacheForTest(Map<int, int> levels) =>
      _updateLineBlurCache(levels);

  @visibleForTesting
  ui.Image? lineBlurImageForTest(int index) => _lineBlurImages[index]?.$1;

  @visibleForTesting
  ui.Image? auxBlurImageForTest(int index) => _auxBlurImages[index]?.$1;

  void _updateEarlySwitch() {
    final bool switchOn = LyricPreferences.instance.earlyLineSwitch;

    if (_earlySwitchTarget >= 0) {
      final int target = _earlySwitchTarget;
      final int targetStart = target < widget.lines.length
          ? widget.lines[target].startTime
          : -1;
      if (!switchOn ||
          targetStart < 0 ||
          _scrollController.isUserScrolling ||
          _scrollController.isWaitingForAutoReturn) {
        _earlySwitchTarget = -1;
        return;
      }
      if (_authorityTimeMs >= targetStart) {
        _onEarlySwitchActivated();
        _earlySwitchTarget = -1;
        return;
      }

      if (_earlyTimedLine != target - 1 ||
          _authorityTimeMs < _earlySwitchAnchorMs - 1000) {
        _earlySwitchTarget = -1;
        return;
      }
      return;
    }

    final bool eligible =
        switchOn &&
        widget.isPlaying &&
        !widget.playbackNotReady &&
        !_scrollController.isUserScrolling &&
        !_scrollController.isWaitingForAutoReturn &&
        _cachedHasTimestamps &&
        widget.lines.isNotEmpty;
    if (!eligible) return;
    final int timed = _earlyTimedLine;
    if (timed < 0 || timed >= widget.lines.length - 1) return;
    final current = widget.lines[timed];
    final next = widget.lines[timed + 1];

    if (!current.hasWordTiming) return;

    final int vocalEnd = AppleLyricsView.effectiveLineEndTime(current);

    if (next.startTime - vocalEnd < _earlyMinLeadMs) return;
    if (_authorityTimeMs < vocalEnd) return;
    _earlySwitchAnchorMs = _authorityTimeMs;
    _earlySwitchTarget = timed + 1;
  }

  void _onEarlySwitchActivated() {
    if (LyricPreferences.instance.useGaussianBlur &&
        _currentLineIndex >= 0 &&
        _currentLineIndex < widget.lines.length) {
      _entryFadeDurationMs = LyricPreferences.instance.entryBlurFadeMs;
      _entryBlurProgress = 0.0;
    }
  }

  double _clearAlphaOf(int index) {
    if (index < 0 || index >= widget.lines.length) return 1.0;
    final line = widget.lines[index];
    final int end = AppleLyricsView.effectiveLineEndTime(line);
    final int span = math.max(1, end - line.startTime);
    return ((_authorityTimeMs - line.startTime) / span).clamp(0.0, 1.0);
  }

  void _clearLineBlurCache() {
    _blurBakeQueue.clear();
    _blurBakeTimer?.cancel();
    _blurBakeTimer = null;
    _disposeFadingBlurs();
    _blurLevelFade = 1.0;
    _lineBlurPending.clear();
    for (final entry in _lineBlurImages.values) {
      entry.$1.dispose();
    }
    _lineBlurImages.clear();
    _auxBlurPending.clear();
    for (final entry in _auxBlurImages.values) {
      entry.$1.dispose();
    }
    _auxBlurImages.clear();
    _clearAuxTextImages();
  }

  String _lastBlurGeometrySig = '';
  double _viewportWidth = 0;

  final _FadeShaderCache _fadeShaderCache = _FadeShaderCache();

  List<LyricLine> _cleanedLines = const <LyricLine>[];
  List<DuetAlignment> _duetAlignments = const <DuetAlignment>[];

  Object? _cachedDuetLinesRef;

  bool _cachedUseDuetLayout = false;

  LyricPosition _cachedLyricPosition = LyricPosition.left;

  bool _cachedHasTimestamps = false;

  bool _cachedHasAnyWordTiming = false;

  void _recomputeDuetIfNeeded() {
    final useDuet = LyricPreferences.instance.useDuetLayout;
    final position = effectiveLyricPosition();
    if (useDuet == _cachedUseDuetLayout &&
        position == _cachedLyricPosition &&
        identical(widget.lines, _cachedDuetLinesRef) &&
        _cleanedLines.length == widget.lines.length) {
      return;
    }
    _cachedUseDuetLayout = useDuet;
    _cachedLyricPosition = position;
    _cachedDuetLinesRef = widget.lines;

    _cachedHasTimestamps = widget.lines.any((l) => l.startTime > 0);

    _cachedHasAnyWordTiming = widget.lines.any((l) => l.words.isNotEmpty);
    final result = DuetLayout.process(widget.lines, useDuet);
    _cleanedLines = result.cleanedLines;

    _duetAlignments = useDuet
        ? result.alignments
        : List<DuetAlignment>.filled(
            widget.lines.length,
            _duetAlignmentForPosition(position),
          );

    _cachedLinesRef = null;

    _resetAuxProgressBuffers();

    _clearLineBlurCache();
    _cachedBlurLineIndex = -1;
  }

  final Map<int, Spring> _perLineSprings = {};

  final Map<int, double> _delayStartTimes = {};

  double _cascadePosY = 0;

  double? _lastFramePosY;

  double? _lastFrameTargetY;

  int _previousLineIndex = -1;

  int _cascadeTopLine = 0;

  static const int _cascadeTopLimit = 8;

  static const double _staggerCompWindowSteps = 3.0;

  _CascadeRound? _cascadeRound;

  int _prewarmTarget = -1;

  static const double _fastSwitchThresholdMs = 300;

  int _consecutiveFastSwitches = 0;

  double _lastLineSwitchFrameMs = -1;

  double _frameClockMs = 0;

  bool _lastSwitchWasFast = false;

  int _scaleWindowStart = 0;
  int _scaleWindowEnd = 0;

  double _lastScaleSteady = double.nan;

  List<double> _lineHeights = const <double>[];

  List<LyricWrapPlan> _wrapPlans = const <LyricWrapPlan>[];

  List<LyricWrapPlan> _auxWrapPlans = const <LyricWrapPlan>[];

  static final LyricWrapPlan _emptyPlan = LyricWrapPlan(
    rowStarts: const <int>[0],
    rowTexts: const <String>[''],
    rowWidths: const <double>[0],
    unitSpace: LyricUnitSpace.painterWrap,
  );

  List<double> _lineTops = const <double>[];

  List<int> _interludeAfterIndices = const <int>[];

  static const int _interludeIntroIndex = -1;

  static const int _noInterludeAnchor = -2;

  int _linesGeneration = 0;
  int _lineHeightsGeneration = 0;
  int _lineTopsGeneration = 0;
  int _interludeAfterIndicesGeneration = 0;
  int _perLineOffsetsGeneration = 0;

  List<double> _reusedPerLineOffsets = const <double>[];

  int _offsetsWindowStart = 0;
  int _offsetsWindowEnd = 0;

  _LyricsPainter? _painter;

  _LyricsPainter? _currentPainter;

  _BlurLayersPainter? _blurPainter;

  final Paint _blurImagePaint = Paint()..filterQuality = FilterQuality.medium;

  final _RepaintNotifier _textRepaint = _RepaintNotifier();

  final _RepaintNotifier _currentTextRepaint = _RepaintNotifier();

  final _RepaintNotifier _blurRepaint = _RepaintNotifier();

  final List<({int lineIndex, int blurLevel, bool aux})> _blurBakeQueue =
      <({int lineIndex, int blurLevel, bool aux})>[];
  Timer? _blurBakeTimer;

  static const int _blurBakeBudgetPerTick = 2;

  int _lastBlurRepaintLine = -1;
  bool _lastBlurRepaintVisualHold = false;
  bool _lastBlurRepaintHeadSlot = false;
  double _lastBlurRepaintPosY = double.nan;
  double _lastBlurRepaintBlurFade = double.nan;
  double _lastBlurRepaintEntryBlur = double.nan;
  double _lastBlurRepaintLevelFade = double.nan;
  double _lastBlurRepaintInterlude = double.nan;
  int _lastBlurRepaintAuxGeneration = -1;
  int _lastBlurRepaintActiveInterlude = 1;
  int _lastBlurRepaintAnchor = -999;

  int _activeInterludeIdx = -1;

  int _lastActiveAnchorIdx = _noInterludeAnchor;

  double _interludeExpandProgress = 0;

  Float64List _auxProgress = Float64List(0);

  Float64List _auxTargets = Float64List(0);

  final List<int> _auxAnimating = <int>[];

  Float64List _auxTopsPrefix = Float64List(1);
  bool _auxPrefixDirty = true;

  int _auxProgressGeneration = 0;

  int _auxTargetsSignature = 0;

  static const double _auxSettleEpsilon = 0.001;

  double _auxSwitchDurationMs = 400.0;

  Float64List _auxTransFrom = Float64List(0);
  Float64List _auxTransStartMs = Float64List(0);
  Float64List _auxTransDurMs = Float64List(0);

  double _interludePlaceholderHeight = 0;

  double _cachedFontSize = -1;
  double _cachedViewportWidth = -1;

  double _cachedLineHeight = -1;
  int _cachedLinesLength = -1;
  Object? _cachedLinesRef;

  String? _cachedFontFamily;

  int _cachedFontWeight = -1;

  LyricDisplayMode _cachedDisplayMode = LyricDisplayMode.translation;
  bool _cachedLineBalance = true;

  double _interludeOffsetBefore(int lineIndex) {
    if (_interludeExpandProgress <= 0) return 0;
    final int anchorIdx = _lastActiveAnchorIdx;

    if (anchorIdx == _noInterludeAnchor || anchorIdx >= lineIndex) return 0;
    return _interludePlaceholderHeight * _interludeExpandProgress;
  }

  bool get _introInterludeOwnsSlot =>
      _activeInterludeIdx >= 0 &&
      _activeInterludeIdx < _interludeAfterIndices.length &&
      _interludeAfterIndices[_activeInterludeIdx] == _interludeIntroIndex;

  int get _focusLineIndex =>
      _introInterludeOwnsSlot ? _interludeIntroIndex : _currentLineIndex;

  bool get _interludeSlotVisible =>
      _lastActiveAnchorIdx != _noInterludeAnchor &&
      _interludeExpandProgress > 0;

  double _interludeSlotTop(int anchorIdx) {
    if (anchorIdx < 0 || anchorIdx >= _lineTops.length) return 0;
    final double anchorHeight = anchorIdx < _lineHeights.length
        ? _lineHeights[anchorIdx]
        : 0;
    return _lineTops[anchorIdx] +
        anchorHeight +
        _transDeltaBefore(anchorIdx) +
        _interludeOffsetBefore(anchorIdx);
  }

  List<double> _auxSubHeights = const <double>[];

  double _auxSubHeightOf(int i) =>
      (i >= 0 && i < _auxSubHeights.length) ? _auxSubHeights[i] : 0;

  bool _lineHasAuxText(int i) {
    if (i < 0 || i >= _cleanedLines.length) return false;
    final line = _cleanedLines[i];
    final String? aux =
        LyricPreferences.instance.displayMode == LyricDisplayMode.roma
        ? line.roma
        : line.translation;
    return aux != null && aux.isNotEmpty;
  }

  double _auxProgressAt(int i) =>
      (i >= 0 && i < _auxProgress.length) ? _auxProgress[i] : 0.0;

  double _auxTargetAt(int i) =>
      (i >= 0 && i < _auxTargets.length) ? _auxTargets[i] : 0.0;

  bool _auxExitingAt(int i) => _auxTargetAt(i) < _auxProgressAt(i) - 1e-4;

  @visibleForTesting
  bool auxBlurVisibleForTest(int i) => _auxBlurVisibleAt(i);

  bool _auxBlurVisibleAt(int i) =>
      _auxProgressAt(i) > 0.001 && !_auxExitingAt(i);

  double _transExtraHeightFor(int i) {
    return _auxSubHeightOf(i) * _auxProgressAt(i);
  }

  double _transDeltaBefore(int i) {
    if (i <= 0) return 0;
    _ensureAuxPrefix();
    final int last = _auxTopsPrefix.length - 1;
    if (last <= 0) return 0;
    return _auxTopsPrefix[i < last ? i : last];
  }

  void _ensureAuxPrefix() {
    if (!_auxPrefixDirty) return;
    final int n = _auxSubHeights.length;
    if (_auxTopsPrefix.length != n + 1) {
      _auxTopsPrefix = Float64List(n + 1);
    }
    double acc = 0;
    _auxTopsPrefix[0] = 0;
    for (int i = 0; i < n; i++) {
      acc += _auxSubHeightOf(i) * _auxProgressAt(i);
      _auxTopsPrefix[i + 1] = acc;
    }
    _auxPrefixDirty = false;
  }

  void _rebuildAuxTargets() {
    final int n = _cleanedLines.length;
    if (_auxTargets.length != n) _auxTargets = Float64List(n);
    if (_auxProgress.length != n) {
      final Float64List next = Float64List(n);
      final int copy = math.min(n, _auxProgress.length);
      for (int i = 0; i < copy; i++) {
        next[i] = _auxProgress[i];
      }
      _auxProgress = next;
    }
    if (_auxTransFrom.length != n) _auxTransFrom = Float64List(n);
    if (_auxTransStartMs.length != n) _auxTransStartMs = Float64List(n);
    if (_auxTransDurMs.length != n) _auxTransDurMs = Float64List(n);
    final prefs = LyricPreferences.instance;
    final LyricAuxScope scope = prefs.auxScope;
    final bool enabled = prefs.showTranslation;
    final int current = _focusLineIndex;
    _auxAnimating.clear();
    for (int i = 0; i < n; i++) {
      final double t = resolveAuxTarget(
        scope: scope,
        enabled: enabled,
        hasAuxText: _lineHasAuxText(i),
        lineIndex: i,
        currentLineIndex: current,
      );

      if ((t - _auxTargets[i]).abs() > 1e-6) {
        _auxTransFrom[i] = _auxProgress[i];
        _auxTransStartMs[i] = _frameClockMs;
        _auxTransDurMs[i] = _auxSwitchDurationMs;
      }
      _auxTargets[i] = t;
      if ((t - _auxProgress[i]).abs() > _auxSettleEpsilon) {
        _auxAnimating.add(i);
      }
    }
    _auxPrefixDirty = true;
  }

  int _auxTargetsSignatureNow() {
    final prefs = LyricPreferences.instance;
    return Object.hash(
      _focusLineIndex,
      prefs.auxScope,
      prefs.showTranslation,
      prefs.displayMode,
      _cleanedLines.length,
      _auxSubHeights.length,
    );
  }

  void _resetAuxProgressBuffers() {
    final int n = _cleanedLines.length;
    _auxProgress = Float64List(n);
    _auxTargets = Float64List(n);
    _auxTopsPrefix = Float64List(n + 1);
    _auxTransFrom = Float64List(n);
    _auxTransStartMs = Float64List(n);
    _auxTransDurMs = Float64List(n);
    _auxAnimating.clear();
    _auxPrefixDirty = true;
    _auxTargetsSignature = 0;
    _rebuildAuxTargets();
    for (int i = 0; i < n; i++) {
      _auxProgress[i] = _auxTargets[i];
    }
    _auxAnimating.clear();
    _auxPrefixDirty = true;
    _auxProgressGeneration++;
  }

  void _snapAuxProgressToTargets() {
    bool changed = false;
    for (int i = 0; i < _auxProgress.length; i++) {
      final double t = _auxTargetAt(i);
      if (_auxProgress[i] != t) {
        _auxProgress[i] = t;
        changed = true;
      }
    }
    _auxAnimating.clear();
    if (changed) {
      _auxPrefixDirty = true;
      _auxProgressGeneration++;
    }
  }

  void _advanceAuxProgress(double dt, {required bool fastLineSwitch}) {
    final int sig = _auxTargetsSignatureNow();
    if (sig != _auxTargetsSignature) {
      _auxTargetsSignature = sig;
      _rebuildAuxTargets();
    }
    if (_auxAnimating.isEmpty) return;
    if (fastLineSwitch) {
      _snapAuxProgressToTargets();
      return;
    }
    final double now = _frameClockMs;
    bool changed = false;
    for (int k = _auxAnimating.length - 1; k >= 0; k--) {
      final int i = _auxAnimating[k];
      final double t = _auxTargetAt(i);
      final double dur = _auxTransDurMs[i];
      final double x = dur <= 0.001
          ? 1.0
          : ((now - _auxTransStartMs[i]) / dur).clamp(0.0, 1.0);

      final double e = x * x * (3 - 2 * x);
      final double p = _auxTransFrom[i] + (t - _auxTransFrom[i]) * e;
      final double next = x >= 1.0 ? t : p;
      if (x >= 1.0) {
        _auxAnimating.removeAt(k);
      }
      final double old = _auxProgress[i];
      if (next != old) {
        _auxProgress[i] = next;
        changed = true;
      }
    }
    if (changed) {
      _auxPrefixDirty = true;
      _auxProgressGeneration++;
    }
  }

  double _auxTransitionMsForLine(int lineDurationMs) {
    double ms = lineDurationMs > 0 ? lineDurationMs * 0.4 : 1000.0;
    if (ms > 1000) ms = 1000;
    if (ms < 60) ms = 60;
    return ms;
  }

  void _recomputeLineHeightsIfNeeded(double fontSize, double viewportWidth) {
    final identitySame = identical(_cleanedLines, _cachedLinesRef);
    final currentFontFamily = LyricLayout.fontFamily;
    final currentFontWeight = LyricLayout.fontWeight.value;
    final currentLineHeight = LyricLayout.lineHeight;
    final currentDisplayMode = LyricPreferences.instance.displayMode;
    final currentLineBalance = LyricPreferences.instance.lineBalance;
    if (currentDisplayMode != _cachedDisplayMode) {
      debugPrint(
        '[RomaToggle] AppleLyricsView displayMode 变化: $_cachedDisplayMode -> $currentDisplayMode',
      );
    }
    if (fontSize == _cachedFontSize &&
        viewportWidth == _cachedViewportWidth &&
        currentLineHeight == _cachedLineHeight &&
        _cleanedLines.length == _cachedLinesLength &&
        identitySame &&
        _lineHeights.length == _cleanedLines.length &&
        currentFontFamily == _cachedFontFamily &&
        currentFontWeight == _cachedFontWeight &&
        currentDisplayMode == _cachedDisplayMode &&
        currentLineBalance == _cachedLineBalance) {
      return;
    }
    _cachedFontSize = fontSize;
    _cachedViewportWidth = viewportWidth;
    _cachedLineHeight = currentLineHeight;
    _cachedLinesLength = _cleanedLines.length;
    _cachedLinesRef = _cleanedLines;
    _cachedFontFamily = currentFontFamily;
    _cachedFontWeight = currentFontWeight;
    _cachedDisplayMode = currentDisplayMode;
    _cachedLineBalance = currentLineBalance;

    if (!identitySame) {
      _linesGeneration++;
    }
    _lineHeightsGeneration++;
    _lineTopsGeneration++;
    _interludeAfterIndicesGeneration++;

    _clearAuxTextImages();

    final maxLineWidth = LyricLayout.maxLineWidth(viewportWidth, fontSize);
    final mainLineHeight = fontSize * LyricLayout.lineHeight;

    _interludePlaceholderHeight = mainLineHeight * 1.0;
    final List<double> heights = <double>[];
    final List<double> tops = <double>[];
    final List<int> interludeIndices = <int>[];

    if (widget.enableInterludeDots &&
        _cleanedLines.isNotEmpty &&
        _cleanedLines.first.startTime >= LyricLayout.interludeThresholdMs) {
      interludeIndices.add(_interludeIntroIndex);
    }
    final List<LyricWrapPlan> plans = <LyricWrapPlan>[];
    final TextStyle mainStyle = LyricLayout.mainStyle(fontSize);
    double acc = 0;
    for (int i = 0; i < _cleanedLines.length; i++) {
      final line = _cleanedLines[i];

      final LyricWrapPlan plan = LyricWrapPlanner.forLine(
        line,
        mainStyle,
        maxLineWidth,
        balanced: currentLineBalance,
      );
      plans.add(plan);
      heights.add(LyricLayout.lineHeightForRows(mainLineHeight, plan.rowCount));
      tops.add(acc);
      acc += heights.last;

      if (widget.enableInterludeDots && i < _cleanedLines.length - 1) {
        final next = _cleanedLines[i + 1];

        final gap = next.startTime - AppleLyricsView.effectiveLineEndTime(line);
        if (gap >= LyricLayout.interludeThresholdMs) {
          interludeIndices.add(i);
        }
      }
    }
    _wrapPlans = plans;
    _lineHeights = heights;
    _lineTops = tops;
    _interludeAfterIndices = interludeIndices;

    final List<double> auxHeights = List<double>.filled(
      _cleanedLines.length,
      0,
    );
    final List<LyricWrapPlan> auxPlans = List<LyricWrapPlan>.filled(
      _cleanedLines.length,
      _emptyPlan,
    );
    final TextStyle auxStyle = LyricLayout.auxStyle(fontSize);
    for (int i = 0; i < _cleanedLines.length; i++) {
      final line = _cleanedLines[i];
      final String? auxText = currentDisplayMode == LyricDisplayMode.roma
          ? line.roma
          : line.translation;
      if (auxText == null || auxText.isEmpty) continue;
      final LyricWrapPlan auxPlan = LyricWrapPlanner.forText(
        auxText,
        auxStyle,
        maxLineWidth,
        balanced: currentLineBalance,
      );
      auxPlans[i] = auxPlan;
      auxHeights[i] = LyricLayout.auxSubHeight(fontSize, auxPlan.rowCount);
    }
    _auxSubHeights = auxHeights;
    _auxWrapPlans = auxPlans;

    _auxPrefixDirty = true;
    if (_auxProgress.length != _cleanedLines.length) {
      _resetAuxProgressBuffers();
    }

    _activeInterludeIdx = -1;
    _lastActiveAnchorIdx = _noInterludeAnchor;
    _interludeExpandProgress = 0;
  }

  @override
  void initState() {
    super.initState();

    _glowThresholdMs = EmphasizeEffect.resolveThresholdMs(
      lines: widget.lines,
      songBpm: widget.songBpm,
    );

    _ticker = createTicker(_onTick);

    _lastElapsed = Duration.zero;

    _syncEcoDriver();

    WidgetsBinding.instance.addObserver(this);

    _scrollController.onAutoReturn = () {};

    _authorityTimeMs = widget.currentTimeMs;
    final listenable = widget.positionListenable;
    if (listenable != null) {
      _readAuthorityFrom(listenable);
      listenable.addListener(_onExternalPosition);
    }

    LyricPreferences.instance.addListener(_onPreferencesChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncEcoDriver();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool muted = !TickerMode.valuesOf(context).enabled;
    if (muted != _tickerModeMuted) {
      _tickerModeMuted = muted;
      _syncEcoDriver();

      if (!muted) _scheduleVisibleWindowPrewarm();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool suspended =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (suspended == _lifecycleSuspended) return;
    _lifecycleSuspended = suspended;
    _syncEcoDriver();
  }

  void _startTickerIfNeeded() {
    if (_isTickerRunning) return;
    _isTickerRunning = true;
    _lastElapsed = Duration.zero;
    _ticker.start();
  }

  void _stopTickerIfNeeded() {
    if (!_isTickerRunning) return;
    _isTickerRunning = false;
    _ticker.stop();
  }

  void _readAuthorityFrom(ValueListenable<Duration> listenable) {
    final raw = listenable.value;
    _authorityTimeMs = widget.adaptTimeMs?.call(raw) ?? raw.inMilliseconds;
  }

  void _onExternalPosition() {
    final listenable = widget.positionListenable;
    if (listenable == null || !mounted) return;
    final prev = _authorityTimeMs;
    _readAuthorityFrom(listenable);
    if (_authorityTimeMs == prev) return;

    if (!_isTickerRunning && !_ecoDriverBound) {
      if (_authorityTimeMs >= _smoothPosMs ||
          _smoothPosMs - _authorityTimeMs > _smoothPosSeekJumpMs) {
        _smoothPosMs = _authorityTimeMs.toDouble();
      }
      _lastAuthorityPosMs = _authorityTimeMs;
    }
    if (widget.isPlaying) {
      _syncEcoDriver();
    }
  }

  void _syncEcoDriver() {
    if (_lifecycleSuspended || _tickerModeMuted) {
      _resumeGapPending = true;
      if (_ecoDriverBound) {
        PlayerFrameDriver.instance.removeListener(_onEcoFrameTick);
        _ecoDriverBound = false;
      }
      _blurBakeTimer?.cancel();
      _blurBakeTimer = null;
      return;
    }
    final bool wantTimer = LyricPreferences.instance.ecoMode && !_ecoUnlocked;
    if (wantTimer) {
      if (_isTickerRunning) {
        _stopTickerIfNeeded();
      }
      if (!_ecoDriverBound) {
        PlayerFrameDriver.instance.addListener(_onEcoFrameTick);
        _ecoDriverBound = true;
      }
    } else {
      if (_ecoDriverBound) {
        PlayerFrameDriver.instance.removeListener(_onEcoFrameTick);
        _ecoDriverBound = false;
      }
      if (!_isTickerRunning) {
        _startTickerIfNeeded();
      }
    }

    if (_blurBakeQueue.isNotEmpty) _pumpBlurBakeQueue();
  }

  void _onEcoFrameTick() {
    if (!mounted) return;
    if (_isTickerRunning) {
      return;
    }

    _onTick(_lastElapsed + PlayerFrameDriver.step);
  }

  bool _arePerLineSpringsConverged() {
    final int overscan = _overscan;
    final int startI = _cascadeTopLine;
    final int endI = math.min(
      widget.lines.length,
      _currentLineIndex + overscan,
    );
    for (int i = startI; i < endI; i++) {
      final start = _delayStartTimes[i];
      if (start != null && start >= 0) return false;
      final spring = _perLineSprings[i];
      if (spring != null && !spring.isSettled) return false;
    }
    return true;
  }

  bool _arePerLineScalesConverged() {
    final int len = widget.lines.length;
    final int startI = math.max(0, _currentLineIndex - _overscan);
    final int endI = math.min(len, _currentLineIndex + _overscan);
    for (int i = startI; i < endI; i++) {
      final Spring? s = _perLineScaleSprings[i];
      if (s != null && !s.isSettled) return false;
    }
    return true;
  }

  bool _tickPerLineScales(double dt, {bool snap = false}) {
    final int len = widget.lines.length;
    final double active = LyricLayout.activeScale;
    final double inactive = widget.enableScale
        ? LyricLayout.inactiveScale
        : active;

    final double minLegible = _minLegibleLineScale(
      _cachedFontSize > 0 ? _cachedFontSize : LyricLayout.fontSize(context),
    );

    final double steady = math.max(inactive, minLegible);
    if (_reusedPerLineScales.length != len) {
      _reusedPerLineScales = List<double>.filled(len, steady);
      _scaleWindowStart = 0;
      _scaleWindowEnd = 0;
    }
    final int overscan = _overscan;
    final int startI = math.max(0, _currentLineIndex - overscan);
    final int endI = math.min(len, _currentLineIndex + overscan);
    bool anyChanged = false;
    for (int i = startI; i < endI; i++) {
      final double target = (!_visualHold && i == _focusLineIndex)
          ? active
          : inactive;
      final Spring spring = _perLineScaleSprings[i] ??= Spring(
        mass: LyricLayout.scaleSpringMass,
        damping: LyricLayout.scaleSpringDamping,
        stiffness: LyricLayout.scaleSpringStiffness,

        initialPosition: target,
      );
      if (snap) {
        spring.setPosition(target, 0);
      } else {
        if (spring.target != target) {
          spring.setTarget(target);
        }
        if (!spring.isSettled) {
          spring.tick(dt);
          anyChanged = true;
        }
      }
      final double display = math.max(spring.position, minLegible);
      if (_reusedPerLineScales[i] != display) {
        _reusedPerLineScales[i] = display;
        anyChanged = true;
      }
    }

    if (steady != _lastScaleSteady) {
      _lastScaleSteady = steady;
      for (int i = 0; i < len; i++) {
        if (i >= startI && i < endI) continue;
        if (_pinLineScaleToSteady(i, steady)) anyChanged = true;
      }
    } else {
      for (int i = _scaleWindowStart; i < _scaleWindowEnd && i < len; i++) {
        if (i >= startI && i < endI) continue;
        if (_pinLineScaleToSteady(i, steady)) anyChanged = true;
      }
    }
    _scaleWindowStart = startI;
    _scaleWindowEnd = endI;
    return anyChanged;
  }

  bool _pinLineScaleToSteady(int i, double steady) {
    if (i < 0 || i >= _reusedPerLineScales.length) return false;
    bool changed = false;
    final Spring? spring = _perLineScaleSprings[i];
    if (spring != null && (spring.target != steady || !spring.isSettled)) {
      spring.setPosition(steady, 0);
    }
    if (_reusedPerLineScales[i] != steady) {
      _reusedPerLineScales[i] = steady;
      changed = true;
    }
    return changed;
  }

  bool _areRenderersConverged() {
    final currentRenderer = _wordRenderers[_currentLineIndex];
    if (currentRenderer != null && !currentRenderer.isConverged) {
      return false;
    }
    final int overscan = _overscan;
    final int startIdx = math.max(0, _currentLineIndex - overscan);
    final int endIdx = math.min(
      widget.lines.length,
      _currentLineIndex + overscan,
    );
    for (int i = startIdx; i < endIdx; i++) {
      final renderer = _lineRenderers[i];
      if (renderer != null && !renderer.isConverged) {
        return false;
      }
    }
    return true;
  }

  double _fadeRateForMs(int lineDurationMs) {
    double ms = lineDurationMs > 0 ? lineDurationMs * 0.4 : 1000.0;
    if (ms > 1000) ms = 1000;
    if (ms < 60) ms = 60;
    return math.log(1000.0) / (ms / 1000.0);
  }

  void _onPreferencesChanged() {
    if (!LyricPreferences.instance.blurLevelCrossfade && _blurLevelFade < 1.0) {
      _finishBlurLevelFade();
    }

    final int newGlowThresholdMs = EmphasizeEffect.resolveThresholdMs(
      lines: widget.lines,
      songBpm: widget.songBpm,
    );
    if (newGlowThresholdMs != _glowThresholdMs) {
      _glowThresholdMs = newGlowThresholdMs;
    }

    final currentFontFamily = LyricLayout.fontFamily;
    final currentFontWeight = LyricLayout.fontWeight.value;
    if (currentFontFamily != _cachedFontFamily ||
        currentFontWeight != _cachedFontWeight) {
      _cachedFontFamily = null;
      _cachedFontWeight = -1;

      _clearLineBlurCache();
      _cachedBlurLineIndex = -1;
      _cachedBlurLevels = const {};

      _releaseRendererCaches();
    }

    _syncEcoDriver();

    _textRepaint.fireRepaint();
    _currentTextRepaint.fireRepaint();
    _blurRepaint.fireRepaint();
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant AppleLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);

    _wordRenderers.removeWhere((key, renderer) {
      if (key < widget.lines.length) return false;
      renderer.dispose();
      return true;
    });
    _lineRenderers.removeWhere((key, renderer) {
      if (key < widget.lines.length) return false;
      renderer.dispose();
      return true;
    });

    if (oldWidget.isPlaying != widget.isPlaying && widget.isPlaying) {
      _scrollController.resumeFollowNow();
      _syncEcoDriver();
    }

    if (!identical(oldWidget.lines, widget.lines) ||
        oldWidget.songBpm != widget.songBpm) {
      if (!identical(oldWidget.lines, widget.lines)) {
        _clearLineBlurCache();
        _cachedBlurLineIndex = -1;
        _cachedBlurLevels = const {};
        _releaseRendererCaches();
      }

      _glowThresholdMs = EmphasizeEffect.resolveThresholdMs(
        lines: widget.lines,
        songBpm: widget.songBpm,
      );

      _perLineSprings.clear();
      _delayStartTimes.clear();

      _cascadeRound = null;
      _lastFrameTargetY = null;
      _prewarmTarget = -1;

      _scrollController.resetInitialJump();

      _scrollController.resumeFollowNow();
      _lastReportedHolding = null;
      _lastReportedFocusLine = -1;

      _syncEcoDriver();

      _scheduleVisibleWindowPrewarm();
    }

    if (oldWidget.currentTimeMs != widget.currentTimeMs && widget.isPlaying) {
      _syncEcoDriver();
    }

    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable?.removeListener(_onExternalPosition);
      final listenable = widget.positionListenable;
      if (listenable != null) {
        _readAuthorityFrom(listenable);
        listenable.addListener(_onExternalPosition);
      } else {
        _authorityTimeMs = widget.currentTimeMs;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.positionListenable?.removeListener(_onExternalPosition);
    if (_ecoDriverBound) {
      PlayerFrameDriver.instance.removeListener(_onEcoFrameTick);
      _ecoDriverBound = false;
    }
    _ticker.dispose();
    _scrollController.dispose();
    _blurBakeTimer?.cancel();
    _blurBakeTimer = null;
    _textRepaint.dispose();
    _currentTextRepaint.dispose();
    _blurRepaint.dispose();
    _clearLineBlurCache();
    _releaseRendererCaches();
    LyricPreferences.instance.removeListener(_onPreferencesChanged);
    super.dispose();
  }

  void _releaseRendererCaches() {
    for (final renderer in _wordRenderers.values) {
      renderer.dispose();
    }
    for (final renderer in _lineRenderers.values) {
      renderer.dispose();
    }
    _wordRenderers.clear();
    _lineRenderers.clear();
  }

  @visibleForTesting
  int get rendererCacheSizeForTest =>
      _wordRenderers.length + _lineRenderers.length;

  static const int _rendererCacheMargin = 8;

  void _pruneRendererCaches() {
    final radius = _overscan + _rendererCacheMargin;
    final maxEntries = radius * 2 + 1;
    if (_wordRenderers.length <= maxEntries &&
        _lineRenderers.length <= maxEntries) {
      return;
    }
    final center = _currentLineIndex < 0 ? 0 : _currentLineIndex;
    final minIdx = center - radius;
    final maxIdx = center + radius;
    _wordRenderers.removeWhere((key, renderer) {
      if (key >= minIdx && key <= maxIdx) return false;
      renderer.dispose();
      return true;
    });
    _lineRenderers.removeWhere((key, renderer) {
      if (key >= minIdx && key <= maxIdx) return false;
      renderer.dispose();
      return true;
    });
  }

  WordRenderer _wordRendererFor(int index) {
    _pruneRendererCaches();
    return _wordRenderers.putIfAbsent(index, () => WordRenderer());
  }

  LineRenderer _lineRendererFor(int index) {
    _pruneRendererCaches();
    return _lineRenderers.putIfAbsent(index, () {
      final LineRenderer renderer = LineRenderer();

      renderer.devicePixelRatio =
          ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1.0;
      renderer.onStaticImageReady = _textRepaint.fireRepaint;
      return renderer;
    });
  }

  Spring _perLineSpringFor(int index) => _perLineSprings.putIfAbsent(
    index,
    () =>
        Spring(mass: 1.0, damping: 15.0, stiffness: 100.0, initialPosition: 0),
  );

  void _startCascadeRound({
    required int anchorLine,
    required bool preStarted,
    double leadMs = 0,
  }) {
    final double step = LyricPreferences.instance.cascadeBaseStepMs;
    final int start = _cascadeStartLineFor(anchorLine);
    final double rawNeed = math.max(0, anchorLine - start) * step;

    final double desired = preStarted
        ? leadMs.clamp(0.0, rawNeed)
        : math.min(rawNeed, _staggerCompWindowSteps * step);
    final double scale = rawNeed > 0.01
        ? (desired / rawNeed).clamp(0.0, 1.0)
        : 1.0;

    final double pendingHold = _cascadePosY - _scrollController.posY;
    if (pendingHold.abs() > 0.01) {
      for (final k in _delayStartTimes.keys) {
        if ((_delayStartTimes[k] ?? -1) >= 0) {
          final s = _perLineSpringFor(k);
          s.setPosition(s.position + pendingHold, 0);
          s.setTarget(0);
        }
      }
    }
    _cascadePosY = _scrollController.posY;
    final double now = _frameClockMs;
    final int end = math.min(widget.lines.length, anchorLine + _overscan);
    for (int i = start; i < end; i++) {
      _delayStartTimes[i] = now;
    }
    _delayStartTimes.removeWhere((k, _) => k < start);
    _cascadeTopLine = start;
    _cascadeRound = _CascadeRound(
      anchorLine: anchorLine,
      startLine: start,
      clockMs: now,
      scale: scale,
    );
  }

  void _endCascadeRound({required bool releaseHeld}) {
    if (_cascadeRound == null && _delayStartTimes.isEmpty) return;
    if (releaseHeld) {
      final double holdOffset = _cascadePosY - _scrollController.posY;
      for (final k in _delayStartTimes.keys) {
        if ((_delayStartTimes[k] ?? -1) >= 0) {
          final s = _perLineSpringFor(k);
          s.setPosition(s.position + holdOffset, 0);
          s.setTarget(0);
          _delayStartTimes[k] = -1;
        }
      }
    }
    _cascadeRound = null;
  }

  double _effectiveLineOffset(int i) {
    final base = _perLineSprings[i]?.position ?? 0.0;
    final start = _delayStartTimes[i];
    if (start != null && start >= 0) {
      return base + (_cascadePosY - _scrollController.posY);
    }
    return base;
  }

  int _cascadeStartLineFor(int anchorLine) {
    final int len = widget.lines.length;
    if (len == 0) return 0;
    final double viewportH = _scrollController.viewportHeight > 0
        ? _scrollController.viewportHeight
        : (_painter?.viewportHeight ?? 0);
    final int floor = math.max(0, anchorLine - _cascadeTopLimit);
    if (viewportH <= 0 || _lineTops.isEmpty) return floor;

    final double fs = _cachedFontSize > 0
        ? _cachedFontSize
        : LyricLayout.fontSize(context);
    final double mainLineHeight = fs * LyricLayout.lineHeight;
    final double anchorTop =
        (anchorLine < _lineTops.length
            ? _lineTops[anchorLine]
            : anchorLine * mainLineHeight) +
        _interludeOffsetBefore(anchorLine) +
        _transDeltaBefore(anchorLine);
    final double anchorHeight =
        (anchorLine < _lineHeights.length
            ? _lineHeights[anchorLine]
            : mainLineHeight) +
        _transExtraHeightFor(anchorLine);

    final double targetPosY =
        -(anchorTop + anchorHeight / 2 - viewportH * LyricLayout.alignPosition);
    int l = 0, h = len;
    while (l < h) {
      final int mid = (l + h) ~/ 2;
      final double top = mid < _lineTops.length
          ? _lineTops[mid]
          : mid * mainLineHeight;
      final double lineH = mid < _lineHeights.length
          ? _lineHeights[mid]
          : mainLineHeight;
      final double y =
          top +
          targetPosY +
          _interludeOffsetBefore(mid) +
          _transDeltaBefore(mid);
      if (y + lineH < -LyricLayout.overscanPx) {
        l = mid + 1;
      } else {
        h = mid;
      }
    }
    final int lo = l.clamp(0, len - 1);
    return (lo > floor) ? lo : floor;
  }

  int _computeCascadeTopLine() => _cascadeStartLineFor(_currentLineIndex);

  List<double> _buildPerLineOffsets() {
    final int len = widget.lines.length;
    if (_reusedPerLineOffsets.length != len) {
      _reusedPerLineOffsets = List<double>.filled(len, 0.0);
      _offsetsWindowStart = 0;
      _offsetsWindowEnd = 0;
    }

    final int startI = _cascadeTopLine;
    final int endI = math.min(len, _currentLineIndex + _overscan);

    for (
      int i = _offsetsWindowStart;
      i < _offsetsWindowEnd && i < _reusedPerLineOffsets.length;
      i++
    ) {
      _reusedPerLineOffsets[i] = 0.0;
    }
    for (int i = startI; i < endI; i++) {
      _reusedPerLineOffsets[i] = _effectiveLineOffset(i);
    }
    _offsetsWindowStart = startI;
    _offsetsWindowEnd = endI;
    _perLineOffsetsGeneration++;
    return _reusedPerLineOffsets;
  }

  bool? _lastReportedHolding;
  int _lastReportedFocusLine = -1;

  int _lineIndexAtY(double localY) {
    if (_lineTops.isEmpty) return -1;
    final relativeY = localY - _scrollController.posY;
    double topOf(int i) =>
        _lineTops[i] + _interludeOffsetBefore(i) + _transDeltaBefore(i);
    double heightOf(int i) =>
        (_lineHeights.length > i ? _lineHeights[i] : 0) +
        _transExtraHeightFor(i);
    for (int i = 0; i < _lineTops.length; i++) {
      final top = topOf(i);
      if (relativeY >= top && relativeY < top + heightOf(i)) return i;
    }
    int best = 0;
    double minDiff = double.infinity;
    for (int i = 0; i < _lineTops.length; i++) {
      final diff = (relativeY - (topOf(i) + heightOf(i) / 2)).abs();
      if (diff < minDiff) {
        minDiff = diff;
        best = i;
      }
    }
    return best;
  }

  void _reportUserScrollState() {
    final onHolding = widget.onUserScrollingChanged;
    final onFocus = widget.onScrollFocusLineChanged;
    if (onHolding == null && onFocus == null) return;
    final holding =
        _scrollController.isUserScrolling ||
        _scrollController.isWaitingForAutoReturn;
    if (holding != _lastReportedHolding) {
      _lastReportedHolding = holding;
      onHolding?.call(holding);
    }
    if (holding && onFocus != null) {
      final vh = _scrollController.viewportHeight;
      if (vh > 0) {
        final idx = _lineIndexAtY(vh * LyricLayout.alignPosition);
        if (idx >= 0 && idx != _lastReportedFocusLine) {
          _lastReportedFocusLine = idx;
          onFocus(idx);
        }
      }
    } else if (!holding) {
      _lastReportedFocusLine = -1;
    }
  }

  void _onTick(Duration elapsed) {
    double dt = (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;

    _frameClockMs += dt * 1000;

    final bool tickerGapResume =
        dt > _tickerGapResumeThreshold || _resumeGapPending;
    _resumeGapPending = false;

    if (LyricPreferences.instance.ecoMode) {
      _ecoUnlocked =
          _scrollController.isUserScrolling ||
          (_scrollController.isWaitingForAutoReturn &&
              !_scrollController.isPosYSpringSettled);
      _syncEcoDriver();
    }

    if (widget.isPlaying && !widget.playbackNotReady) {
      _smoothPosMs += dt * 1000;
      if (_authorityTimeMs != _lastAuthorityPosMs) {
        final int jump = (_authorityTimeMs - _lastAuthorityPosMs).abs();
        _lastAuthorityPosMs = _authorityTimeMs;
        if (jump > _smoothPosSeekJumpMs) {
          _smoothPosMs = _authorityTimeMs.toDouble();
        } else if (_authorityTimeMs >= _smoothPosMs ||
            _smoothPosMs - _authorityTimeMs > _smoothPosRewindToleranceMs) {
          final double corr = 1.0 - math.exp(-_smoothPosCorrRate * dt);
          _smoothPosMs += (_authorityTimeMs - _smoothPosMs) * corr;
        }
      } else if (_smoothPosMs - _lastAuthorityPosMs >
          _smoothPosRewindToleranceMs) {
        _smoothPosMs = _lastAuthorityPosMs + _smoothPosRewindToleranceMs;
      }
    } else {
      if (_authorityTimeMs >= _smoothPosMs ||
          _smoothPosMs - _authorityTimeMs > _smoothPosSeekJumpMs) {
        _smoothPosMs = _authorityTimeMs.toDouble();
      }
      _lastAuthorityPosMs = _authorityTimeMs;
    }

    final bool hasTimestamps = _cachedHasTimestamps;

    if (_currentTimeMsCache != _authorityTimeMs ||
        !identical(_linesCacheRef, widget.lines)) {
      _currentTimeMsCache = _authorityTimeMs;
      _linesCacheRef = widget.lines;
      _currentLineIndex = hasTimestamps
          ? AppleLyricsView.findCurrentLineIndex(widget.lines, _authorityTimeMs)
          : -1;
      _earlyTimedLine = _currentLineIndex;
    }

    _updateEarlySwitch();
    if (_earlySwitchTarget >= 0) {
      _currentLineIndex = _earlySwitchTarget;
    } else if (_currentLineIndex != _earlyTimedLine) {
      _currentLineIndex = _earlyTimedLine;
    }

    _syncAuxTextImages(_currentLineIndex);

    if (_cachedFontSize > 0 &&
        _viewportWidth > 0 &&
        LyricPreferences.instance.useGaussianBlur &&
        (_currentLineIndex != _cachedBlurLineIndex ||
            _visualHold != _lastBlurVisualHold ||
            _introInterludeOwnsSlot != _cachedBlurHeadSlot)) {
      _syncBlurLevels(
        _painter?.viewportHeight ?? 0,
        _cachedFontSize * LyricLayout.lineHeight,
      );
    }

    bool fastLineSwitch = false;
    if (_currentLineIndex != _previousLineIndex) {
      final double nowMs = _frameClockMs;
      final double lastMs = _lastLineSwitchFrameMs;
      final bool quickGap =
          lastMs >= 0 &&
          nowMs - lastMs >= 0 &&
          nowMs - lastMs < _fastSwitchThresholdMs;
      _consecutiveFastSwitches = quickGap ? _consecutiveFastSwitches + 1 : 0;

      fastLineSwitch = _consecutiveFastSwitches >= 2;
      _lastLineSwitchFrameMs = nowMs;
      _lastSwitchWasFast = fastLineSwitch;
    }
    if (_currentLineIndex != _previousLineIndex) {
      final int outgoingIdx = _previousLineIndex;
      _auxSwitchDurationMs =
          outgoingIdx >= 0 && outgoingIdx < widget.lines.length
          ? _auxTransitionMsForLine(widget.lines[outgoingIdx].duration)
          : (_currentLineIndex >= 0 && _currentLineIndex < widget.lines.length
                ? _auxTransitionMsForLine(
                    widget.lines[_currentLineIndex].duration,
                  )
                : 400.0);
    }

    if (_currentLineIndex >= 0) {
      final fontSize = _cachedFontSize > 0
          ? _cachedFontSize
          : LyricLayout.fontSize(context);
      final mainLineHeight = fontSize * LyricLayout.lineHeight;

      final bool slotFocus = _interludeSlotVisible;

      final currentLineHeight = slotFocus
          ? _interludePlaceholderHeight
          : (_currentLineIndex < _lineHeights.length
                    ? _lineHeights[_currentLineIndex]
                    : mainLineHeight) +
                _transExtraHeightFor(_currentLineIndex);

      final currentLineRawTop = slotFocus
          ? _interludeSlotTop(_lastActiveAnchorIdx)
          : (_currentLineIndex < _lineTops.length
                ? _lineTops[_currentLineIndex]
                : _currentLineIndex * mainLineHeight);
      final currentLineTop = slotFocus
          ? currentLineRawTop
          : (currentLineRawTop +
                _interludeOffsetBefore(_currentLineIndex) +
                _transDeltaBefore(_currentLineIndex));

      int intervalMs = 0;
      if (_currentLineIndex < widget.lines.length - 1) {
        final current = widget.lines[_currentLineIndex];
        final next = widget.lines[_currentLineIndex + 1];
        intervalMs = next.startTime - current.endTime;
      }

      final bool preStartTargetActive =
          _cascadeRound?.anchorLine == _currentLineIndex + 1;
      if (!preStartTargetActive) {
        _scrollController.setCurrentLine(
          _currentLineIndex,

          isSeeking: !widget.isPlaying,
          lineHeight: currentLineHeight,
          intervalMs: intervalMs,
          lineTop: currentLineTop,

          isInterludeActive: _interludeExpandProgress > 0.01,

          snap: fastLineSwitch,
        );
      }
    }

    if (_currentLineIndex == _previousLineIndex &&
        _currentLineIndex >= 0 &&
        widget.isPlaying &&
        !fastLineSwitch &&
        !_scrollController.isUserScrolling &&
        !_scrollController.isWaitingForAutoReturn) {
      final bool staggerOff = !LyricPreferences.instance.staggerFromCurrentLine;
      final int nextLine = _currentLineIndex + 1;

      if (staggerOff &&
          _interludeExpandProgress <= 0.01 &&
          nextLine < widget.lines.length) {
        final int nextStartMs = widget.lines[nextLine].startTime;
        final int leadMs = nextStartMs - _smoothPosMs.round();

        final int biasMs = LyricPreferences.instance.preStartBiasMs.round();
        final double step = LyricPreferences.instance.cascadeBaseStepMs;

        final bool sticky = _cascadeRound?.anchorLine == nextLine;

        final double maxRawNeed = _cascadeTopLimit * step;
        if (leadMs > biasMs && (sticky || leadMs - biasMs <= maxRawNeed)) {
          if (!sticky) {
            final int start = _cascadeStartLineFor(nextLine);
            final double rawNeed = math.max(0, nextLine - start) * step;

            final double entryLimit = math.min(
              rawNeed,
              LyricPreferences.instance.cascadeMaxDelayMs,
            );
            if (leadMs - biasMs <= entryLimit) {
              _startCascadeRound(
                anchorLine: nextLine,
                preStarted: true,
                leadMs: (leadMs - biasMs).toDouble(),
              );

              _prewarmLine(nextLine);
            }
          }
          if (sticky || _cascadeRound?.anchorLine == nextLine) {
            final double fontSizePre = _cachedFontSize > 0
                ? _cachedFontSize
                : LyricLayout.fontSize(context);
            final double mainLineHeightPre =
                fontSizePre * LyricLayout.lineHeight;
            final int nextIntervalMs;
            if (nextLine < widget.lines.length - 1) {
              nextIntervalMs =
                  widget.lines[nextLine + 1].startTime -
                  widget.lines[nextLine].endTime;
            } else {
              nextIntervalMs = 0;
            }
            _scrollController.setCurrentLine(
              nextLine,
              isSeeking: false,
              lineHeight:
                  (nextLine < _lineHeights.length
                      ? _lineHeights[nextLine]
                      : mainLineHeightPre) +
                  _transExtraHeightFor(nextLine),
              intervalMs: nextIntervalMs,
              lineTop:
                  (nextLine < _lineTops.length
                      ? _lineTops[nextLine]
                      : nextLine * mainLineHeightPre) +
                  _interludeOffsetBefore(nextLine) +
                  _transDeltaBefore(nextLine),

              isInterludeActive: false,
              snap: false,
            );
          }
        }
      } else if (!staggerOff && _cascadeRound != null) {
        _endCascadeRound(releaseHeld: true);
      }
    }
    _scrollController.tick(dt);
    _reportUserScrollState();

    final bool anyScaleChanged = _tickPerLineScales(dt, snap: fastLineSwitch);

    final int overscan = _overscan;
    final int startIdx = math.max(0, _currentLineIndex - overscan);
    final int endIdx = math.min(
      widget.lines.length,
      _currentLineIndex + overscan,
    );

    bool anyRendererAnimating = false;

    bool anyActiveRendererAnimating = false;
    bool anyNonActiveRendererAnimating = false;
    for (int i = startIdx; i < endIdx; i++) {
      final line = widget.lines[i];
      final isActive = !_visualHold && i == _focusLineIndex;

      final scale = isActive
          ? LyricLayout.activeScale
          : (widget.enableScale
                ? LyricLayout.inactiveScale
                : LyricLayout.activeScale);
      final bool useWordRenderer = isActive && line.hasWordTiming;

      final int? lineColorValue = lineColorOverrideValue(
        activeLineColorValue: _activeLineColorValue,
        aboveLineColorValue: _aboveLineColorValue,
        isActive: isActive,
        isAboveCurrent: i < _currentLineIndex,
      );

      final bool blurActive =
          hasTimestamps && LyricPreferences.instance.useGaussianBlur;
      if (useWordRenderer) {
        final renderer = _wordRendererFor(i);
        renderer.emphasizeEffect = _emphasizeEffect;

        renderer.thresholdMs = _glowThresholdMs;

        renderer.translationExpand = _auxProgressAt(i);
        renderer.translationFade = _auxProgressAt(i);
        renderer.translationExiting = false;
        renderer.setLineState(
          isActive: true,
          scale: scale,
          blurFade: _clearLayerBlurFade,
          blurActive: blurActive,
          activeColorValue: lineColorValue,
        );

        renderer.tick(
          dt,
          _smoothPosMs.round(),
          isPlaying: widget.isPlaying && !widget.playbackNotReady,
        );
        if (!renderer.isConverged) {
          anyRendererAnimating = true;
          anyActiveRendererAnimating = true;
        }
      } else {
        final renderer = _lineRendererFor(i);

        final double auxP = _auxProgressAt(i);
        renderer.translationExpand = auxP;
        renderer.translationFade = auxP;
        renderer.translationExiting = _auxTargetAt(i) < auxP - 1e-4;
        renderer.setLineState(
          isActive: isActive,
          scale: scale,
          blurFade: _clearLayerBlurFade,
          blurActive: blurActive,
          activeColorValue: lineColorValue,

          isAboveCurrent: _aboveLineColorValue != null && i < _currentLineIndex,
        );
        renderer.tick(dt);
        if (!renderer.isConverged) {
          anyRendererAnimating = true;
          if (isActive) {
            anyActiveRendererAnimating = true;
          } else {
            anyNonActiveRendererAnimating = true;
          }
        }
      }
    }

    final bool interludeTimeChanged =
        _authorityTimeMs != _lastInterludeCheckTimeMs;
    final bool interludePlaceholderSettled = _activeInterludeIdx >= 0
        ? _interludeExpandProgress >= 0.999
        : _interludeExpandProgress <= 0.001;
    if (interludeTimeChanged ||
        !interludePlaceholderSettled ||
        tickerGapResume) {
      final bool timeRewound = _authorityTimeMs < _lastInterludeCheckTimeMs;

      final bool naturalAdvance =
          !timeRewound &&
          _lastInterludeCheckTimeMs >= 0 &&
          _authorityTimeMs - _lastInterludeCheckTimeMs <= _smoothPosSeekJumpMs;
      _lastInterludeCheckTimeMs = _authorityTimeMs;
      _updateInterlude(
        forceDotsReset: timeRewound,
        naturalAdvance: naturalAdvance,

        alignDotsToRealTime: tickerGapResume,
      );
    }

    if (widget.isPlaying) {
      _interludeDots.tick(dt);
    }

    final double interludeTarget = _activeInterludeIdx >= 0 ? 1.0 : 0.0;

    final double interludeSpeed = _activeInterludeIdx >= 0 ? 18.0 : 9.0;

    if (widget.isPlaying) {
      _interludeExpandProgress +=
          (interludeTarget - _interludeExpandProgress) *
          (1 - math.exp(-interludeSpeed * dt));
    } else {
      _interludeExpandProgress = interludeTarget;
    }

    if (_activeInterludeIdx < 0 && _interludeExpandProgress < 0.001) {
      _interludeExpandProgress = 0;

      _interludeDots.clear();
      _lastActiveAnchorIdx = _noInterludeAnchor;
    }

    _advanceAuxProgress(dt, fastLineSwitch: fastLineSwitch);

    if (_currentLineIndex >= 0 && _currentLineIndex != _previousLineIndex) {
      final int outgoing = _previousLineIndex;
      if (outgoing >= 0 && outgoing < widget.lines.length) {
        final WordRenderer? outgoingWord = _wordRenderers[outgoing];
        final LineRenderer outgoingLine = _lineRendererFor(outgoing);
        final bool outgoingWasWordMode =
            outgoingWord != null && widget.lines[outgoing].hasWordTiming;

        final double exitRate = _fadeRateForMs(widget.lines[outgoing].duration);
        outgoingLine.beginExitFadeFrom(
          outgoingWasWordMode
              ? outgoingWord.averageWordAlpha
              : outgoingLine.currentAlpha,
          rate: exitRate,
        );
      }

      _entryFadeDurationMs = LyricPreferences.instance.blurLevelFadeMs;

      _entryBlurProgress =
          (!_visualHold &&
              LyricPreferences.instance.blurLevelCrossfade &&
              LyricPreferences.instance.useGaussianBlur)
          ? 0.0
          : 1.0;
      if (fastLineSwitch) {
        _cascadeTopLine = math.max(0, _currentLineIndex - _cascadeTopLimit);
        _delayStartTimes.clear();
        for (final s in _perLineSprings.values) {
          s.setPosition(0, 0);
        }
        _cascadePosY = _scrollController.posY;

        _cascadeRound = null;
      } else if (LyricPreferences.instance.staggerFromCurrentLine) {
        _endCascadeRound(releaseHeld: true);

        _cascadePosY = _scrollController.posY;
        _cascadeTopLine = _computeCascadeTopLine();
        final double now = _frameClockMs;
        final int startI = _cascadeTopLine;
        final int endI = math.min(
          widget.lines.length,
          _currentLineIndex + _overscan,
        );
        final int staggerStartLine = math.max(0, _currentLineIndex - 1);
        for (int i = startI; i < endI; i++) {
          _delayStartTimes[i] = i < staggerStartLine ? -1 : now;
        }
        _delayStartTimes.removeWhere((k, _) => k < startI);
      } else if (_cascadeRound?.anchorLine == _currentLineIndex) {
        final _CascadeRound round = _cascadeRound!;

        _cascadeTopLine = round.startLine;
        _delayStartTimes.removeWhere((k, _) => k < round.startLine);
      } else {
        _startCascadeRound(anchorLine: _currentLineIndex, preStarted: false);
      }
    }
    _previousLineIndex = _currentLineIndex;

    _schedulePrewarmNextLine();

    bool anySpringOffsetChanged = false;
    final double posYNow = _scrollController.posY;

    final double? prevPosYForVel = _lastFramePosY;
    final double scrollVel = (prevPosYForVel == null || dt <= 0)
        ? 0.0
        : ((posYNow - prevPosYForVel) / dt).clamp(-4000.0, 4000.0);
    if (!fastLineSwitch) {
      final double cascadeMaxDelay =
          LyricPreferences.instance.cascadeMaxDelayMs;
      final double cascadeBaseStep =
          LyricPreferences.instance.cascadeBaseStepMs;
      final double cascadeDecay = LyricPreferences.instance.cascadeStepDecay;
      final bool staggerFromCurrent =
          LyricPreferences.instance.staggerFromCurrentLine;

      final _CascadeRound? round = staggerFromCurrent ? null : _cascadeRound;
      final int springStartI = round?.startLine ?? _cascadeTopLine;
      final int springEndI = math.min(
        widget.lines.length,
        _currentLineIndex + overscan,
      );

      final int anchorLine = round?.anchorLine ?? _currentLineIndex;

      final int staggerStartLine = staggerFromCurrent
          ? math.max(0, _currentLineIndex - 1)
          : springStartI;
      double delayMs = 0;
      double baseStepMs = cascadeBaseStep;

      double currentCompMs = 0;
      double aboveScale = 1.0;
      if (round != null) {
        aboveScale = round.scale;
        currentCompMs = math.max(
          0.0,
          (round.anchorLine - round.startLine) *
              cascadeBaseStep *
              (1 - round.scale),
        );
      }

      final double nowMs = _frameClockMs;

      final double holdOffset = _cascadePosY - posYNow;

      final bool scaleAboveLines = aboveScale != 1.0;
      bool anyHeldInWindow = false;
      for (int i = springStartI; i < springEndI; i++) {
        if (i == anchorLine) {
          delayMs -= currentCompMs;
        }
        final double? start = _delayStartTimes[i];
        final bool held = start != null && start >= 0;
        if (held) {
          anyHeldInWindow = true;

          final double effectiveDelayMs = scaleAboveLines && i < anchorLine
              ? delayMs * aboveScale
              : delayMs;
          if ((nowMs - start) >= math.min(effectiveDelayMs, cascadeMaxDelay)) {
            final s = _perLineSpringFor(i);
            s.setPosition(s.position + holdOffset, -scrollVel);
            s.setTarget(0);
            _delayStartTimes[i] = -1;
          }
        } else {
          _perLineSprings[i]?.tick(dt);
        }
        if (i < _reusedPerLineOffsets.length &&
            (_effectiveLineOffset(i) - _reusedPerLineOffsets[i]).abs() > 0.5) {
          anySpringOffsetChanged = true;
        }

        if (!staggerFromCurrent || i >= staggerStartLine) {
          delayMs += baseStepMs;
        }
        if (i >= anchorLine) {
          baseStepMs *= cascadeDecay;
        }
      }

      if (round != null &&
          round.anchorLine <= _currentLineIndex &&
          !anyHeldInWindow) {
        _cascadeRound = null;
      }
    }

    final double linePitch =
        (_cachedFontSize > 0
            ? _cachedFontSize
            : LyricLayout.fontSize(context)) *
        LyricLayout.lineHeight;
    final double? prevPosY = _lastFramePosY;
    final double? prevTargetY = _lastFrameTargetY;
    final double targetYNow = _scrollController.currentTarget;
    final bool userBusy =
        _scrollController.isUserScrolling ||
        _scrollController.isWaitingForAutoReturn;

    final bool targetJumped =
        prevTargetY != null &&
        !userBusy &&
        (targetYNow - prevTargetY).abs() > linePitch * 1.5;

    final bool posJumped =
        prevPosY != null && (posYNow - prevPosY).abs() > linePitch * 2;
    if (targetJumped || posJumped) {
      _cascadePosY = posYNow;
      _endCascadeRound(releaseHeld: true);
    }

    if (userBusy) {
      _cascadePosY = posYNow;
    }
    _lastFramePosY = posYNow;
    _lastFrameTargetY = targetYNow;

    final bool browsing =
        _scrollController.isUserScrolling ||
        _scrollController.isWaitingForAutoReturn;
    final double blurFadeTarget = browsing ? _kBrowseBlurFade : 1.0;
    _blurFade += (blurFadeTarget - _blurFade) * (1 - math.exp(-12.0 * dt));
    if ((_blurFade - blurFadeTarget).abs() < 0.005) {
      _blurFade = blurFadeTarget;
    }

    if (_entryBlurProgress < 1.0) {
      final double durationMs = math.max(1.0, _entryFadeDurationMs);
      final double byTime = _entryBlurProgress + dt * 1000.0 / durationMs;
      final double byClear = _clearAlphaOf(_currentLineIndex);
      _entryBlurProgress = math.min(1.0, math.max(byTime, byClear));
    }

    if (_blurLevelFade < 1.0) {
      final double durationMs = LyricPreferences.instance.blurLevelFadeMs;
      if (durationMs <= 0.0) {
        _finishBlurLevelFade();
      } else {
        _blurLevelFade = math.min(
          1.0,
          _blurLevelFade + dt * 1000.0 / durationMs,
        );
        if (_blurLevelFade >= 1.0) _finishBlurLevelFade();
      }
    }

    final bool animConverged =
        _scrollController.isConverged &&
        _arePerLineScalesConverged() &&
        (_blurFade - 1.0).abs() < 0.001 &&
        _blurLevelFade >= 0.999 &&
        _entryBlurProgress >= 0.999 &&
        (_interludeExpandProgress - interludeTarget).abs() < 0.001 &&
        _auxAnimating.isEmpty;

    final bool needsStopDecision =
        !widget.isPlaying || !_cachedHasAnyWordTiming;
    final bool canStopWhilePlaying =
        !_cachedHasAnyWordTiming && _activeInterludeIdx < 0;
    final bool deepConverged =
        !needsStopDecision ||
        (_arePerLineSpringsConverged() && _areRenderersConverged());
    if (animConverged &&
        deepConverged &&
        (!widget.isPlaying || canStopWhilePlaying)) {
      _stopTickerIfNeeded();

      if (_ecoDriverBound) {
        PlayerFrameDriver.instance.removeListener(_onEcoFrameTick);
        _ecoDriverBound = false;
      }

      _textRepaint.fireRepaint();
      _currentTextRepaint.fireRepaint();
      _blurRepaint.fireRepaint();
      setState(() {});
      return;
    }

    final double currentPosY = _scrollController.posY;

    final bool geometryChanged =
        _currentLineIndex != _lastRepaintCurrentLineIndex ||
        _focusLineIndex != _lastRepaintFocusIndex ||
        _visualHold != _lastRepaintVisualHold ||
        _linesGeneration != _lastRepaintLinesGeneration ||
        _lineHeightsGeneration != _lastRepaintLineHeightsGeneration ||
        _lineTopsGeneration != _lastRepaintLineTopsGeneration ||
        (currentPosY - _lastRepaintPosY).abs() > 0.5 ||
        anyScaleChanged ||
        (_blurFade - _lastRepaintBlurFade).abs() > 0.001 ||
        (_entryBlurProgress - _lastRepaintEntryBlur).abs() > 0.001 ||
        (_blurLevelFade - _lastRepaintBlurLevelFade).abs() > 0.001 ||
        (_interludeExpandProgress - _lastRepaintInterludeProgress).abs() >
            0.001 ||
        _auxProgressGeneration != _lastRepaintAuxGeneration ||
        anySpringOffsetChanged;

    final bool interludeAnimating =
        widget.isPlaying && _interludeDots.shouldRender;
    final bool hasVisualChange =
        geometryChanged || anyRendererAnimating || interludeAnimating;

    if (hasVisualChange) {
      _lastRepaintCurrentLineIndex = _currentLineIndex;
      _lastRepaintFocusIndex = _focusLineIndex;
      _lastRepaintVisualHold = _visualHold;
      _lastRepaintLinesGeneration = _linesGeneration;
      _lastRepaintLineHeightsGeneration = _lineHeightsGeneration;
      _lastRepaintLineTopsGeneration = _lineTopsGeneration;
      _lastRepaintPosY = currentPosY;
      _lastRepaintBlurFade = _blurFade;
      _lastRepaintEntryBlur = _entryBlurProgress;
      _lastRepaintBlurLevelFade = _blurLevelFade;
      _lastRepaintInterludeProgress = _interludeExpandProgress;
      _lastRepaintAuxGeneration = _auxProgressGeneration;

      if (_painter != null) {
        final List<double> offsets = _buildPerLineOffsets();
        void update(_LyricsPainter p) {
          p.updatePerFrame(
            focusLineIndex: _focusLineIndex,
            activationHeld: _visualHold,
            posY: currentPosY,
            currentTimeMs: _authorityTimeMs,
            blurFade: _clearLayerBlurFade,
            interludeExpandProgress: _interludeExpandProgress,
            activeInterludeIdx: _activeInterludeIdx,
            lastActiveAnchorIdx: _lastActiveAnchorIdx,
            auxProgress: _auxProgress,
            auxTargets: _auxTargets,
            auxTopsPrefix: _auxTopsPrefix,
            auxProgressGeneration: _auxProgressGeneration,
            auxSubHeights: _auxSubHeights,
            perLineOffsets: offsets,
            perLineOffsetsGeneration: _perLineOffsetsGeneration,
            perLineScales: _reusedPerLineScales,
          );
        }

        update(_painter!);
        if (_currentPainter != null) update(_currentPainter!);

        if (geometryChanged ||
            anyActiveRendererAnimating ||
            interludeAnimating) {
          _currentTextRepaint.fireRepaint();
        }

        if (geometryChanged || anyNonActiveRendererAnimating) {
          _textRepaint.fireRepaint();
        }
      } else {
        setState(() {});
      }
    }

    final bool blurVisualChange =
        _currentLineIndex != _lastBlurRepaintLine ||
        _visualHold != _lastBlurRepaintVisualHold ||
        _introInterludeOwnsSlot != _lastBlurRepaintHeadSlot ||
        (currentPosY - _lastBlurRepaintPosY).abs() > 0.5 ||
        anyScaleChanged ||
        anySpringOffsetChanged ||
        (_blurFade - _lastBlurRepaintBlurFade).abs() > 0.001 ||
        (_entryBlurProgress - _lastBlurRepaintEntryBlur).abs() > 0.001 ||
        (_blurLevelFade - _lastBlurRepaintLevelFade).abs() > 0.001 ||
        (_interludeExpandProgress - _lastBlurRepaintInterlude).abs() > 0.001 ||
        _auxProgressGeneration != _lastBlurRepaintAuxGeneration ||
        _activeInterludeIdx != _lastBlurRepaintActiveInterlude ||
        _lastActiveAnchorIdx != _lastBlurRepaintAnchor;
    if (blurVisualChange) {
      _lastBlurRepaintLine = _currentLineIndex;
      _lastBlurRepaintVisualHold = _visualHold;
      _lastBlurRepaintHeadSlot = _introInterludeOwnsSlot;
      _lastBlurRepaintPosY = currentPosY;
      _lastBlurRepaintBlurFade = _blurFade;
      _lastBlurRepaintEntryBlur = _entryBlurProgress;
      _lastBlurRepaintLevelFade = _blurLevelFade;
      _lastBlurRepaintInterlude = _interludeExpandProgress;
      _lastBlurRepaintAuxGeneration = _auxProgressGeneration;
      _lastBlurRepaintActiveInterlude = _activeInterludeIdx;
      _lastBlurRepaintAnchor = _lastActiveAnchorIdx;
      _blurRepaint.fireRepaint();
    }
  }

  void _updateInterlude({
    bool forceDotsReset = false,
    bool alignDotsToRealTime = false,
    bool naturalAdvance = false,
  }) {
    int foundIdx = -1;
    int? gapStart;
    int? gapEnd;
    int? foundAnchorIdx;
    for (int i = 0; i < _interludeAfterIndices.length; i++) {
      final int lineIdx = _interludeAfterIndices[i];
      final int anchorIdx;
      final int start;
      final int end;
      if (lineIdx == _interludeIntroIndex) {
        if (widget.lines.isEmpty) continue;
        anchorIdx = _interludeIntroIndex;
        start = 0;
        end = widget.lines.first.startTime - LyricLayout.interludeEarlyEndMs;
      } else {
        if (lineIdx < 0 || lineIdx >= widget.lines.length - 1) continue;
        final current = widget.lines[lineIdx];
        final next = widget.lines[lineIdx + 1];

        anchorIdx = lineIdx;
        start = AppleLyricsView.effectiveLineEndTime(current);
        end = next.startTime - LyricLayout.interludeEarlyEndMs;
      }
      if (_authorityTimeMs >= start && _authorityTimeMs < end) {
        foundIdx = i;
        gapStart = start;
        gapEnd = end;
        foundAnchorIdx = anchorIdx;
        break;
      }
    }

    _activeInterludeIdx = foundIdx;

    if (foundIdx >= 0 && gapStart != null && gapEnd != null) {
      _interludeDots.setInterlude(gapStart, gapEnd, forceReset: forceDotsReset);

      if (alignDotsToRealTime ||
          _interludeDots.shouldRealignTo(_authorityTimeMs, driftMs: 1000)) {
        _interludeDots.alignToRealTime(_authorityTimeMs);
      } else {
        _interludeDots.correctDriftGently(_authorityTimeMs);
      }

      if (foundAnchorIdx != null) {
        _lastActiveAnchorIdx = foundAnchorIdx;
      }
    } else {
      if (naturalAdvance) {
        _interludeDots.snapToExitPhase();
      } else if (!_interludeDots.isInExitPhase) {
        _interludeDots.clear();
      }
    }
  }

  void _onTapDown(TapDownDetails details) {
    _syncEcoDriver();
    _tapDownPosition = details.localPosition;
  }

  void _onTapUp(TapUpDetails details) {
    final downPos = _tapDownPosition;
    if (downPos == null) return;
    _tapDownPosition = null;

    final delta = (details.localPosition - downPos).distance;
    if (delta >= LyricLayout.clickThresholdPx) return;

    final posY = _scrollController.posY;
    final relativeY = details.localPosition.dy - posY;
    if (_lineTops.isEmpty) return;
    int index = -1;
    for (int i = 0; i < _lineTops.length; i++) {
      final top =
          _lineTops[i] + _interludeOffsetBefore(i) + _transDeltaBefore(i);
      final height =
          (_lineHeights.length > i ? _lineHeights[i] : 0) +
          _transExtraHeightFor(i);
      if (relativeY >= top && relativeY < top + height) {
        index = i;
        break;
      }
    }
    if (index < 0 && _lineTops.isNotEmpty) {
      index = (_lineTops.length - 1).clamp(0, widget.lines.length - 1);
    }
    if (index >= 0 && index < widget.lines.length) {
      AppHaptics.tick(HapticCategory.gesture);

      _scrollController.resumeFollowNow();
      widget.onSeek?.call(widget.lines[index].startTime);
    }
  }

  void _triggerDoubleTapSeek() {
    final downPos = _tapDownPosition;
    if (downPos == null) return;
    _tapDownPosition = null;

    final posY = _scrollController.posY;
    final relativeY = downPos.dy - posY;
    if (_lineTops.isEmpty) return;
    int index = -1;
    for (int i = 0; i < _lineTops.length; i++) {
      final top =
          _lineTops[i] + _interludeOffsetBefore(i) + _transDeltaBefore(i);
      final height =
          (_lineHeights.length > i ? _lineHeights[i] : 0) +
          _transExtraHeightFor(i);
      if (relativeY >= top && relativeY < top + height) {
        index = i;
        break;
      }
    }
    if (index < 0 && _lineTops.isNotEmpty) {
      index = (_lineTops.length - 1).clamp(0, widget.lines.length - 1);
    }
    if (index >= 0 && index < widget.lines.length) {
      _scrollController.resumeFollowNow();
      widget.onSeek?.call(widget.lines[index].startTime);
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    _ecoUnlocked = true;
    _syncEcoDriver();
    _scrollController.onUserScroll(details.primaryDelta ?? 0);
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    _scrollController.onUserScrollEnd(
      velocity: details.velocity.pixelsPerSecond.dy,
    );
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    if (pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight)) {
      return;
    }
    _ecoUnlocked = true;
    _syncEcoDriver();
    _scrollController.onUserWheelScroll(-event.scrollDelta.dy);
  }

  @override
  Widget build(BuildContext context) {
    final shortestSide = MediaQuery.of(context).size.shortestSide;
    _overscan = shortestSide >= 600 ? 15 : 10;

    final customTextColor = LyricPreferences.instance.customTextColor;
    _activeLineColorValue = resolveActiveLineColorValue(
      useDynamicColor:
          widget.forceDarkBackground &&
          LyricPreferences.instance.useDynamicLyricColor,
      accentColor: widget.accentColor,
      customTextColor: customTextColor,
      mixRatio: LyricPreferences.instance.dynamicColorMixRatio,
    );

    _aboveLineColorValue = LyricPreferences.instance.useAboveLinesPlayedColor
        ? _activeLineColorValue
        : null;

    final isLightTheme = Theme.of(context).brightness == Brightness.light;
    LyricLayout.textColorValue =
        customTextColor?.toARGB32() ??
        ((widget.forceDarkBackground || !isLightTheme)
            ? 0xFFFFFFFF
            : 0xFF000000);

    return LayoutBuilder(
      builder: (context, constraints) {
        _scrollController.setViewportSize(
          Size(constraints.maxWidth, constraints.maxHeight),
        );

        final fontSize = LyricLayout.fontSize(context);
        final mainLineHeight = fontSize * LyricLayout.lineHeight;

        final maxLineWidth = LyricLayout.maxLineWidth(
          constraints.maxWidth,
          fontSize,
        );

        _recomputeDuetIfNeeded();

        _recomputeLineHeightsIfNeeded(fontSize, constraints.maxWidth);

        final useGaussian = LyricPreferences.instance.useGaussianBlur;

        _viewportWidth = constraints.maxWidth;

        _painter ??= _newLyricsPainter(_textRepaint, onlyFocus: false);

        final List<double> offsets = _buildPerLineOffsets();
        _syncLyricsPainter(
          _painter!,
          fontSize: fontSize,
          mainLineHeight: mainLineHeight,
          maxLineWidth: maxLineWidth,
          useGaussian: useGaussian,
          viewportHeight: constraints.maxHeight,
          viewportWidth: constraints.maxWidth,
          perLineOffsets: offsets,
        );
        _currentPainter ??= _newLyricsPainter(
          _currentTextRepaint,
          onlyFocus: true,
        );
        _syncLyricsPainter(
          _currentPainter!,
          fontSize: fontSize,
          mainLineHeight: mainLineHeight,
          maxLineWidth: maxLineWidth,
          useGaussian: useGaussian,
          viewportHeight: constraints.maxHeight,
          viewportWidth: constraints.maxWidth,
          perLineOffsets: offsets,
        );

        final lyricsContent = ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(painter: _painter, size: Size.infinite),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: _currentPainter,
                  size: Size.infinite,
                ),
              ),
            ],
          ),
        );

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerSignal: _onPointerSignal,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: widget.doubleTapToJump ? null : _onTapDown,
            onTapUp: widget.doubleTapToJump ? null : _onTapUp,
            onDoubleTapDown: widget.doubleTapToJump ? _onTapDown : null,
            onDoubleTap: widget.doubleTapToJump ? _triggerDoubleTapSeek : null,
            onVerticalDragUpdate: _onVerticalDragUpdate,
            onVerticalDragEnd: _onVerticalDragEnd,
            onLongPress: widget.onLongPress,

            child: useGaussian
                ? ClipRect(
                    child: Builder(
                      builder: (context) {
                        _viewportWidth = constraints.maxWidth;

                        _syncBlurLevels(constraints.maxHeight, mainLineHeight);
                        _blurPainter ??= _BlurLayersPainter(
                          state: this,
                          repaint: _blurRepaint,
                        );
                        return Stack(
                          children: [
                            lyricsContent,
                            RepaintBoundary(
                              child: CustomPaint(
                                painter: _blurPainter,
                                size: Size.infinite,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  )
                : lyricsContent,
          ),
        );
      },
    );
  }

  int _computeLineBlurRaw(int lineIndex) {
    if (widget.lines.isEmpty) return 0;

    if (_currentLineIndex < 0 && !_introInterludeOwnsSlot) return 0;
    final int focus = _focusLineIndex;

    if (!_visualHold && lineIndex == focus) return 0;

    final int distance = (lineIndex - focus).abs();
    return (1 + distance).clamp(0, 5);
  }

  void _syncBlurLevels(double viewportHeight, double mainLineHeight) {
    if (_currentLineIndex < 0) return;

    final bool isScrolling =
        _scrollController.isUserScrolling ||
        _scrollController.isWaitingForAutoReturn;

    final String geomSig = _blurGeometrySig();

    if ((_currentLineIndex != _cachedBlurLineIndex ||
            _introInterludeOwnsSlot != _cachedBlurHeadSlot ||
            _visualHold != _lastBlurVisualHold ||
            geomSig != _lastBlurGeometrySig) &&
        !isScrolling) {
      _cachedBlurLineIndex = _currentLineIndex;
      _cachedBlurHeadSlot = _introInterludeOwnsSlot;
      _lastBlurVisualHold = _visualHold;
      _lastBlurGeometrySig = geomSig;

      final double visibleRange = viewportHeight / mainLineHeight;
      final int halfRange = (visibleRange / 2).ceil() + 1;
      final int aboveRange = (halfRange * 0.7).ceil();
      final int startIdx = math.max(0, _currentLineIndex - aboveRange);
      final int endIdx = math.min(
        widget.lines.length,
        _currentLineIndex + halfRange + 1,
      );

      final Map<int, int> levels = {};
      for (int i = startIdx; i < endIdx; i++) {
        final int blurLevel = _computeLineBlurRaw(i);
        if (blurLevel > 0) levels[i] = blurLevel;
      }
      _cachedBlurLevels = levels;

      _blurRepaint.fireRepaint();

      _updateLineBlurCache(levels);
    }
  }

  _LyricsPainter _newLyricsPainter(
    Listenable repaint, {
    required bool onlyFocus,
  }) {
    final _LyricsPainter p = _LyricsPainter(
      repaint: repaint,
      lines: _cleanedLines,
      duetAlignments: _duetAlignments,
      focusLineIndex: _focusLineIndex,
      activationHeld: _visualHold,
      posY: _scrollController.posY,
      fontSize: 1,
      mainLineHeight: 1,
      lineHeights: _lineHeights,
      lineTops: _lineTops,
      viewportHeight: 0,
      viewportWidth: 0,
      maxLineWidth: 0,
      currentTimeMs: _authorityTimeMs,
      enableScale: widget.enableScale,
      wordRenderers: _wordRenderers,
      lineRenderers: _lineRenderers,
      perLineScales: _reusedPerLineScales,
      emphasizeEffect: _emphasizeEffect,
      interludeDots: _interludeDots,
      interludeAfterIndices: _interludeAfterIndices,
      interludePlaceholderHeight: _interludePlaceholderHeight,
      activeInterludeIdx: _activeInterludeIdx,
      lastActiveAnchorIdx: _lastActiveAnchorIdx,
      interludeExpandProgress: _interludeExpandProgress,
      auxProgress: _auxProgress,
      auxTargets: _auxTargets,
      auxTopsPrefix: _auxTopsPrefix,
      auxProgressGeneration: _auxProgressGeneration,
      auxSubHeights: _auxSubHeights,
      wrapPlans: _wrapPlans,
      auxPlans: _auxWrapPlans,
      perLineOffsets: _buildPerLineOffsets(),
      blurFade: _clearLayerBlurFade,
      blurActive: false,
      blurReadyLineIndices: _lineBlurImages.keys,
      auxBlurReadyLineIndices: _auxBlurImages.keys,
      auxTextImages: _auxTextImages,
      textColorValue: LyricLayout.textColorValue,
      activeLineColorValue: _activeLineColorValue,
      aboveLineColorValue: _aboveLineColorValue,
      linesGeneration: _linesGeneration,
      lineHeightsGeneration: _lineHeightsGeneration,
      lineTopsGeneration: _lineTopsGeneration,
      interludeAfterIndicesGeneration: _interludeAfterIndicesGeneration,
      perLineOffsetsGeneration: _perLineOffsetsGeneration,
    );
    p.onlyFocusLine = onlyFocus;
    p.skipFocusLine = !onlyFocus;
    return p;
  }

  void _syncLyricsPainter(
    _LyricsPainter p, {
    required double fontSize,
    required double mainLineHeight,
    required double maxLineWidth,
    required bool useGaussian,
    required double viewportHeight,
    required double viewportWidth,
    required List<double> perLineOffsets,
  }) {
    p.lines = _cleanedLines;
    p.duetAlignments = _duetAlignments;
    p.focusLineIndex = _focusLineIndex;
    p.activationHeld = _visualHold;
    p.posY = _scrollController.posY;
    p.fontSize = fontSize;
    p.mainLineHeight = mainLineHeight;
    p.lineHeights = _lineHeights;
    p.lineTops = _lineTops;
    p.viewportHeight = viewportHeight;
    p.viewportWidth = viewportWidth;
    p.maxLineWidth = maxLineWidth;
    p.currentTimeMs = _authorityTimeMs;
    p.enableScale = widget.enableScale;
    p.wordRenderers = _wordRenderers;
    p.lineRenderers = _lineRenderers;
    p.perLineScales = _reusedPerLineScales;
    p.emphasizeEffect = _emphasizeEffect;
    p.interludeDots = _interludeDots;
    p.interludeAfterIndices = _interludeAfterIndices;
    p.interludePlaceholderHeight = _interludePlaceholderHeight;
    p.activeInterludeIdx = _activeInterludeIdx;
    p.lastActiveAnchorIdx = _lastActiveAnchorIdx;
    p.interludeExpandProgress = _interludeExpandProgress;
    p.auxProgress = _auxProgress;
    p.auxTargets = _auxTargets;
    p.auxTopsPrefix = _auxTopsPrefix;
    p.auxProgressGeneration = _auxProgressGeneration;
    p.auxSubHeights = _auxSubHeights;
    p.wrapPlans = _wrapPlans;
    p.auxPlans = _auxWrapPlans;
    p.perLineOffsets = perLineOffsets;
    p.blurFade = _clearLayerBlurFade;
    p.blurActive = useGaussian;
    p.blurReadyLineIndices = _lineBlurImages.keys;
    p.auxBlurReadyLineIndices = _auxBlurImages.keys;
    p.auxTextImages = _auxTextImages;
    p.textColorValue = LyricLayout.textColorValue;
    p.activeLineColorValue = _activeLineColorValue;
    p.aboveLineColorValue = _aboveLineColorValue;
    p.linesGeneration = _linesGeneration;
    p.lineHeightsGeneration = _lineHeightsGeneration;
    p.lineTopsGeneration = _lineTopsGeneration;
    p.interludeAfterIndicesGeneration = _interludeAfterIndicesGeneration;
    p.perLineOffsetsGeneration = _perLineOffsetsGeneration;
  }

  Rect? _edgeFadeRect(double top, double height, Size size) {
    const double fadeHeight = 24.0;
    final double bottom = top + height;
    if (top >= fadeHeight && bottom <= size.height - fadeHeight) return null;
    final Rect rect = Rect.fromLTWH(
      0,
      top,
      size.width,
      height,
    ).intersect(Offset.zero & size);
    return rect.isEmpty ? null : rect;
  }

  void _applyEdgeFade(Canvas canvas, Rect rect, Size size) {
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _fadeShaderCache.forBounds(Offset.zero & size),
    );
  }

  void _paintBlurLayers(Canvas canvas, Size size) {
    debugBlurDraws?.clear();
    if (_currentLineIndex < 0) return;

    final double fontSize = _cachedFontSize;
    if (fontSize <= 0) return;
    final double viewportW = _viewportWidth;
    if (viewportW <= 0) return;
    final double mainLineHeight = fontSize * LyricLayout.lineHeight;
    final double viewportHeight = size.height;
    final double startX = fontSize;
    final double bakeScale = LyricLayout.blurRenderScale(
      enableScale: widget.enableScale,
    );
    final double blurIntensity = LyricPreferences.instance.blurIntensity;
    final bool crossfade = LyricPreferences.instance.blurLevelCrossfade;
    final List<double> offsets = _reusedPerLineOffsets;
    final double posY = _scrollController.posY;
    final double fallbackScale = math.max(
      LyricLayout.inactiveScale,
      _minLegibleLineScale(fontSize),
    );

    for (final entry in _cachedBlurLevels.entries) {
      final int i = entry.key;

      final double sigma = (entry.value * blurIntensity).clamp(0.5, 10.0);
      if (sigma < 0.1) continue;
      final cached = _lineBlurImages[i];
      if (cached == null) continue;

      final double blockHeight = i < _lineHeights.length
          ? _lineHeights[i]
          : mainLineHeight;
      final double padding = sigma * 3;
      final double imageHeight = blockHeight + padding * 2;
      final double lineTop =
          (i < _lineTops.length ? _lineTops[i] : i * mainLineHeight) +
          _interludeOffsetBefore(i) +
          _transDeltaBefore(i);

      final double springOffset = (i < offsets.length) ? offsets[i] : 0.0;
      final double y = lineTop + posY + springOffset;
      if (y + blockHeight < 0 || y > viewportHeight) continue;

      final double auxP = _auxProgressAt(i);
      final double auxSubH = _auxSubHeightOf(i);

      final double currentScale = i < _reusedPerLineScales.length
          ? _reusedPerLineScales[i]
          : fallbackScale;
      final double k = bakeScale > 0 && imageHeight > 0
          ? currentScale / bakeScale
          : 1.0;

      final DuetAlignment al = _duetAlignmentAt(i);
      final double pivotX = al == DuetAlignment.right
          ? viewportW - startX
          : al == DuetAlignment.center
          ? viewportW / 2
          : startX;
      final double widgetPivotY = padding + blockHeight / 2;

      final bool isAbove = i < _currentLineIndex;
      final double prefScale = LyricLayout.blurOpacityScaleFor(
        isAbove: isAbove,
      );
      final int? tint = lineColorOverrideValue(
        activeLineColorValue: _activeLineColorValue,
        aboveLineColorValue: _aboveLineColorValue,
        isActive: false,
        isAboveCurrent: isAbove,
      );

      final double dyMain =
          LyricLayout.blurPivotShiftMain(
            auxSubHeight: auxSubH,
            auxProgress: auxP,
          ) *
          (1 - currentScale);

      final Rect? fadeRect = _edgeFadeRect(
        y - padding,
        blockHeight + auxSubH + padding * 2,
        size,
      );
      if (fadeRect != null) canvas.saveLayer(fadeRect, Paint());

      final fadingMain = _lineBlurFading[i];
      final bool mainCrossfading =
          crossfade && fadingMain != null && _blurLevelFade < 1.0;
      if (mainCrossfading) {
        final double oldSigma = (fadingMain.blurLevel * blurIntensity).clamp(
          0.5,
          10.0,
        );
        final double oldPadding = oldSigma * 3;
        final double oldImageHeight = blockHeight + oldPadding * 2;
        final double oldPivotY = oldPadding + blockHeight / 2;
        final double opacity =
            (_blurFade *
                    prefScale *
                    _crossfadeOldWeight(
                      _blurLevelFade,
                      _blurFade * prefScale,
                      LyricLayout.blurBakedAlpha,
                    ))
                .clamp(0.0, 1.0);
        _drawBlurImage(
          canvas,
          image: fadingMain.image,
          top: y - oldPadding + dyMain,
          width: viewportW,
          height: oldImageHeight,
          pivotX: pivotX,
          pivotY: oldPivotY,
          scale: k,
          tint: tint,
          opacity: opacity,
        );
      }
      _drawBlurImage(
        canvas,
        image: cached.$1,
        top: y - padding + dyMain,
        width: viewportW,
        height: imageHeight,
        pivotX: pivotX,
        pivotY: widgetPivotY,
        scale: k,
        tint: tint,
        opacity:
            (_blurFade * prefScale * (mainCrossfading ? _blurLevelFade : 1.0))
                .clamp(0.0, 1.0),
      );

      if (auxP > 0.001 && auxSubH > 0 && !_auxExitingAt(i)) {
        final auxCached = _auxBlurImages[i];
        if (auxCached != null) {
          final double auxPadding = sigma * 3;
          final double auxImageHeight = auxSubH + auxPadding * 2;
          final double mainHeight = blockHeight;
          final double gap = LyricLayout.auxGap(fontSize);
          final double auxTop = y + mainHeight + gap + auxSubH * (auxP - 1.0);
          final double auxK = bakeScale > 0 && auxImageHeight > 0
              ? currentScale / bakeScale
              : 1.0;

          final double dyAux =
              LyricLayout.blurPivotShiftAux(
                mainHeight: mainHeight,
                auxSubHeight: auxSubH,
                auxProgress: auxP,
                auxGap: gap,
              ) *
              (1 - currentScale);
          final double auxPivotY = auxPadding + auxSubH / 2;

          final fadingAux = _auxBlurFading[i];
          final bool auxCrossfading =
              crossfade && fadingAux != null && _blurLevelFade < 1.0;
          if (auxCrossfading) {
            final double oldAuxSigma = (fadingAux.blurLevel * blurIntensity)
                .clamp(0.5, 10.0);
            final double oldAuxPadding = oldAuxSigma * 3;
            final double oldAuxImageHeight = auxSubH + oldAuxPadding * 2;
            final double oldAuxPivotY = oldAuxPadding + auxSubH / 2;
            final double opacity =
                (_blurFade *
                        prefScale *
                        auxP *
                        _crossfadeOldWeight(
                          _blurLevelFade,
                          _blurFade * prefScale * auxP,
                          LyricLayout.blurAuxBakedAlpha,
                        ))
                    .clamp(0.0, 1.0);
            _drawBlurImage(
              canvas,
              image: fadingAux.image,
              top: auxTop - oldAuxPadding + dyAux,
              width: viewportW,
              height: oldAuxImageHeight,
              pivotX: pivotX,
              pivotY: oldAuxPivotY,
              scale: auxK,
              tint: tint,
              opacity: opacity,
            );
          }
          _drawBlurImage(
            canvas,
            image: auxCached.$1,
            top: auxTop - auxPadding + dyAux,
            width: viewportW,
            height: auxImageHeight,
            pivotX: pivotX,
            pivotY: auxPivotY,
            scale: auxK,
            tint: tint,

            opacity:
                (_blurFade *
                        prefScale *
                        auxP *
                        (auxCrossfading ? _blurLevelFade : 1.0))
                    .clamp(0.0, 1.0),
          );
        }
      }

      if (fadeRect != null) {
        _applyEdgeFade(canvas, fadeRect, size);
        canvas.restore();
      }
    }

    if (_entryBlurProgress < 0.999) {
      final int ci = _currentLineIndex;
      if (ci >= 0 &&
          ci < widget.lines.length &&
          !_cachedBlurLevels.containsKey(ci)) {
        final cached = _lineBlurImages[ci];

        if (cached != null && cached.$2.startsWith('$_lastBlurGeometrySig|')) {
          final double ePadding = (1 * blurIntensity).clamp(0.5, 10.0) * 3;
          final double eBlockHeight = ci < _lineHeights.length
              ? _lineHeights[ci]
              : mainLineHeight;
          final double eImageHeight = eBlockHeight + ePadding * 2;
          final double lineTop =
              (ci < _lineTops.length ? _lineTops[ci] : ci * mainLineHeight) +
              _interludeOffsetBefore(ci) +
              _transDeltaBefore(ci);
          final double springOffset = (ci < offsets.length) ? offsets[ci] : 0.0;
          final double y = lineTop + posY + springOffset;
          if (y + eBlockHeight >= 0 && y <= viewportHeight) {
            final double currentScale = ci < _reusedPerLineScales.length
                ? _reusedPerLineScales[ci]
                : LyricLayout.activeScale;
            final double kentry = bakeScale > 0 && eImageHeight > 0
                ? currentScale / bakeScale
                : 1.0;
            final DuetAlignment eal = _duetAlignmentAt(ci);
            final double ePivotX = eal == DuetAlignment.right
                ? viewportW - startX
                : eal == DuetAlignment.center
                ? viewportW / 2
                : startX;
            final double ePivotY = ePadding + eBlockHeight / 2;

            final double baseAlpha =
                _blurFade * LyricLayout.blurOpacityScaleFor(isAbove: false);
            final double edyMain =
                LyricLayout.blurPivotShiftMain(
                  auxSubHeight: _auxSubHeightOf(ci),
                  auxProgress: _auxProgressAt(ci),
                ) *
                (1 - currentScale);
            _drawBlurImage(
              canvas,
              image: cached.$1,
              top: y - ePadding + edyMain,
              width: viewportW,
              height: eImageHeight,
              pivotX: ePivotX,
              pivotY: ePivotY,
              scale: kentry,
              tint: null,
              opacity: ((1.0 - _entryBlurProgress) * baseAlpha.clamp(0.0, 1.0))
                  .clamp(0.0, 1.0),
            );
          }
        }
      }
    }
  }

  void _drawBlurImage(
    Canvas canvas, {
    required ui.Image image,
    required double top,
    required double width,
    required double height,
    required double pivotX,
    required double pivotY,
    required double scale,
    int? tint,
    required double opacity,
  }) {
    if (opacity <= 0.001 || width <= 0 || height <= 0) return;
    debugBlurDraws?.add((tint: tint, opacity: opacity));
    final Rect src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final Rect dst = Rect.fromLTWH(0, 0, width, height);
    canvas.save();
    canvas.translate(0, top);
    if (scale != 1.0) {
      canvas.translate(pivotX, pivotY);
      canvas.scale(scale, scale);
      canvas.translate(-pivotX, -pivotY);
    }
    if (tint != null) {
      _blurImagePaint.colorFilter = ColorFilter.mode(
        Color.fromRGBO(
          (tint >> 16) & 0xFF,
          (tint >> 8) & 0xFF,
          tint & 0xFF,
          opacity,
        ),
        BlendMode.srcIn,
      );
    } else if (opacity < 0.999) {
      _blurImagePaint.colorFilter = ColorFilter.mode(
        Color.fromRGBO(255, 255, 255, opacity),
        BlendMode.dstIn,
      );
    } else {
      _blurImagePaint.colorFilter = null;
    }
    canvas.drawImageRect(image, src, dst, _blurImagePaint);
    canvas.restore();
  }

  void _updateLineBlurCache(Map<int, int> levels) {
    _lineBlurPending.removeWhere((index, _) => !levels.containsKey(index));

    _blurBakeQueue.clear();
    if (levels.isNotEmpty) {
      final List<int> order = levels.keys.toList()
        ..sort(
          (a, b) => (a - _currentLineIndex).abs().compareTo(
            (b - _currentLineIndex).abs(),
          ),
        );
      for (final lineIndex in order) {
        final int blurLevel = levels[lineIndex]!;

        final String signature = _blurCacheSignature(lineIndex, blurLevel);
        final cached = _lineBlurImages[lineIndex];
        if (cached != null && cached.$2 == signature) continue;
        if (_lineBlurPending[lineIndex]?.$2 == signature) continue;
        _blurBakeQueue.add((
          lineIndex: lineIndex,
          blurLevel: blurLevel,
          aux: false,
        ));
      }

      for (final lineIndex in order) {
        final int blurLevel = levels[lineIndex]!;
        if (_auxSubHeightOf(lineIndex) > 0 &&
            !_auxExitingAt(lineIndex) &&
            (_auxProgressAt(lineIndex) > 0.001 ||
                _auxTargetAt(lineIndex) > 0.001)) {
          _blurBakeQueue.add((
            lineIndex: lineIndex,
            blurLevel: blurLevel,
            aux: true,
          ));
        }
      }
    }

    final String geomSig = _blurGeometrySig();
    final keysToRemove = _lineBlurImages.keys.where((k) {
      if (levels.containsKey(k)) return false;
      if (k == _currentLineIndex &&
          (_lineBlurImages[k]?.$2.startsWith('$geomSig|') ?? false)) {
        return false;
      }
      return true;
    }).toList();
    for (final key in keysToRemove) {
      _lineBlurImages[key]?.$1.dispose();
      _lineBlurImages.remove(key);
      _lineBlurFading.remove(key)?.image.dispose();
    }

    _auxBlurPending.removeWhere((index, _) => !levels.containsKey(index));
    final auxKeysToRemove = _auxBlurImages.keys.where((k) {
      if (levels.containsKey(k) && _auxSubHeightOf(k) > 0) return false;
      if (k == _currentLineIndex &&
          (_auxBlurImages[k]?.$2.startsWith('$geomSig|') ?? false)) {
        return false;
      }
      return true;
    }).toList();
    for (final key in auxKeysToRemove) {
      _auxBlurImages[key]?.$1.dispose();
      _auxBlurImages.remove(key);
      _auxBlurFading.remove(key)?.image.dispose();
    }

    _pumpBlurBakeQueue();
  }

  void _requestLineBlur(int lineIndex, int blurLevel) {
    final String signature = _blurCacheSignature(lineIndex, blurLevel);
    final cached = _lineBlurImages[lineIndex];
    if (cached != null && cached.$2 == signature) return;
    if (_lineBlurPending[lineIndex]?.$2 == signature) return;
    final token = Object();
    _lineBlurPending[lineIndex] = (token, signature);

    (lineBlurRendererForTest ?? _renderLineBlur)(
      lineIndex,
      blurLevel,
      _duetAlignmentAt(lineIndex),
    ).then((image) {
      if (!mounted || _lineBlurPending[lineIndex]?.$1 != token) {
        image?.dispose();
        if (kDebugMode) {
          debugPrint('[LyricRender] discard stale blur line=$lineIndex');
        }
        return;
      }
      _lineBlurPending.remove(lineIndex);
      if (_blurCacheSignature(lineIndex, blurLevel) != signature) {
        image?.dispose();
        return;
      }
      if (image != null) {
        _stashFadingBlur(
          fading: _lineBlurFading,
          lineIndex: lineIndex,
          old: _lineBlurImages[lineIndex],
        );
        _lineBlurImages[lineIndex] = (image, signature);

        _blurRepaint.fireRepaint();
      }
    });
  }

  void _pumpBlurBakeQueue() {
    if (_blurBakeQueue.isEmpty || _lifecycleSuspended || _tickerModeMuted) {
      _blurBakeTimer?.cancel();
      _blurBakeTimer = null;
      return;
    }
    int budget = _blurBakeBudgetPerTick;
    while (budget > 0 && _blurBakeQueue.isNotEmpty) {
      final ({int lineIndex, int blurLevel, bool aux}) job = _blurBakeQueue
          .removeAt(0);
      if (job.aux) {
        _requestAuxBlur(job.lineIndex, job.blurLevel);
      } else {
        _requestLineBlur(job.lineIndex, job.blurLevel);
      }
      budget--;
    }
    if (_blurBakeQueue.isEmpty) {
      _blurBakeTimer?.cancel();
      _blurBakeTimer = null;
    } else {
      _blurBakeTimer ??= Timer.periodic(
        const Duration(milliseconds: 16),
        (_) => _pumpBlurBakeQueue(),
      );
    }
  }

  void _requestAuxBlur(int lineIndex, int blurLevel) {
    final String signature = _auxBlurCacheSignature(lineIndex, blurLevel);
    final cached = _auxBlurImages[lineIndex];
    if (cached != null && cached.$2 == signature) return;
    if (_auxBlurPending[lineIndex]?.$2 == signature) return;
    final token = Object();
    _auxBlurPending[lineIndex] = (token, signature);
    (auxBlurRendererForTest ?? _renderAuxBlur)(
      lineIndex,
      blurLevel,
      _duetAlignmentAt(lineIndex),
    ).then((image) {
      if (!mounted || _auxBlurPending[lineIndex]?.$1 != token) {
        image?.dispose();
        return;
      }
      _auxBlurPending.remove(lineIndex);
      if (_auxBlurCacheSignature(lineIndex, blurLevel) != signature) {
        image?.dispose();
        return;
      }
      if (image != null) {
        _stashFadingBlur(
          fading: _auxBlurFading,
          lineIndex: lineIndex,
          old: _auxBlurImages[lineIndex],
        );
        _auxBlurImages[lineIndex] = (image, signature);
        _blurRepaint.fireRepaint();
      }
    });
  }

  DuetAlignment _duetAlignmentAt(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= _duetAlignments.length) {
      return DuetAlignment.defaultAlign;
    }
    return _duetAlignments[lineIndex];
  }

  void _syncAuxTextImages(int focus) {
    if (focus == _auxTextImageFocus) return;
    if (_viewportWidth <= 0 || _auxWrapPlans.length != _cleanedLines.length) {
      return;
    }
    _auxTextImageFocus = focus;
    final int n = _cleanedLines.length;
    if (n == 0) {
      _clearAuxTextImages();
      return;
    }
    final int lo = math.max(0, focus - 1);
    final int hi = math.min(n, focus + 3);

    final List<int> outside = _auxTextImages.keys
        .where((k) => k < lo || k >= hi)
        .toList();
    for (final k in outside) {
      _auxTextImages.remove(k)?.dispose();
      _auxTextSignatures.remove(k);
    }
    _auxTextPending.removeWhere((k, _) => k < lo || k >= hi);
    for (int i = lo; i < hi; i++) {
      if (_auxSubHeightOf(i) > 0) _requestAuxTextImage(i);
    }
  }

  void _prewarmLine(int index) {
    if (index < 0 || index >= widget.lines.length) return;

    if (index == _currentLineIndex) return;
    final line = widget.lines[index];
    if (line.hasWordTiming && _cachedFontSize > 0) {
      _wordRendererFor(index).prepareFor(line, _cachedFontSize);
    }
    if (_auxSubHeightOf(index) > 0) _requestAuxTextImage(index);
  }

  int _prewarmWindowCursor = 0;
  bool _prewarmWindowScheduled = false;

  void _scheduleVisibleWindowPrewarm() {
    if (_prewarmWindowScheduled || _tickerModeMuted || _lifecycleSuspended) {
      return;
    }
    _prewarmWindowScheduled = true;
    _prewarmWindowCursor = 0;
    SchedulerBinding.instance.addPostFrameCallback(_pumpVisibleWindowPrewarm);
  }

  void _pumpVisibleWindowPrewarm(Duration _) {
    _prewarmWindowScheduled = false;
    if (!mounted || _tickerModeMuted || _lifecycleSuspended) return;

    const offsets = [-3, -2, -1, 1, 2, 3, 4, 5, 6, 7, 8];
    while (_prewarmWindowCursor < offsets.length) {
      final index = _currentLineIndex + offsets[_prewarmWindowCursor++];
      if (index < 0 || index >= widget.lines.length) continue;
      _prewarmLine(index);
      break;
    }
    if (_prewarmWindowCursor < offsets.length) {
      _prewarmWindowScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback(_pumpVisibleWindowPrewarm);
    }
  }

  void _schedulePrewarmNextLine() {
    final int target = _currentLineIndex + 1;
    if (target < 0 || target >= widget.lines.length) return;
    if (_prewarmTarget == target) return;
    _prewarmTarget = target;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (_currentLineIndex + 1 != target) return;
      _prewarmLine(target);
    });
  }

  void _requestAuxTextImage(int lineIndex) {
    if (lineIndex < 0 || lineIndex >= _cleanedLines.length) return;
    final String signature = _auxTextImageSignature(lineIndex);
    if (_auxTextSignatures[lineIndex] == signature) return;
    if (_auxTextPending[lineIndex]?.$2 == signature) return;
    final token = Object();
    _auxTextPending[lineIndex] = (token, signature);
    (auxTextRendererForTest ?? _renderAuxTextImage).call(lineIndex).then((
      image,
    ) {
      if (!mounted || _auxTextPending[lineIndex]?.$1 != token) {
        image?.dispose();
        return;
      }
      _auxTextPending.remove(lineIndex);
      if (image == null) return;
      if (lineIndex >= _cleanedLines.length ||
          _auxTextImageSignature(lineIndex) != signature) {
        image.dispose();
        return;
      }
      final AuxTextImage? old = _auxTextImages.remove(lineIndex);
      _auxTextImages[lineIndex] = image;
      _auxTextSignatures[lineIndex] = signature;

      _textRepaint.fireRepaint();
      _currentTextRepaint.fireRepaint();
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    });
  }

  String _auxTextImageSignature(int lineIndex) {
    final LyricLine line = _cleanedLines[lineIndex];
    final String auxText =
        LyricPreferences.instance.displayMode == LyricDisplayMode.roma
        ? (line.roma ?? '')
        : (line.translation ?? '');
    final int rows = lineIndex < _auxWrapPlans.length
        ? _auxWrapPlans[lineIndex].rowCount
        : 0;
    return '${_blurGeometrySig()}|auxtext|$rows|${auxText.hashCode}'
        '|${_duetAlignmentAt(lineIndex).name}'
        '|${_auxTextBakeScale().toStringAsFixed(2)}'
        '|soft=${LyricLayout.softEdgeAntiAlias}';
  }

  double _auxTextBakeScale() {
    final double dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    return dpr.clamp(1.0, 2.0);
  }

  Future<AuxTextImage?> _renderAuxTextImage(int lineIndex) async {
    try {
      if (_viewportWidth <= 0) return null;
      if (lineIndex < 0 || lineIndex >= _cleanedLines.length) return null;
      final LyricLine line = _cleanedLines[lineIndex];
      final String? auxText =
          LyricPreferences.instance.displayMode == LyricDisplayMode.roma
          ? line.roma
          : line.translation;
      if (auxText == null || auxText.isEmpty) return null;
      final double fontSize = LyricLayout.fontSize(context);
      final double maxTextWidth = LyricLayout.maxLineWidth(
        _viewportWidth,
        fontSize,
      );
      if (maxTextWidth <= 0) return null;

      final LyricWrapPlan plan = lineIndex < _auxWrapPlans.length
          ? _auxWrapPlans[lineIndex]
          : _emptyPlan;
      final DuetAlignment alignment = _duetAlignmentAt(lineIndex);

      final double transFontSize = LyricLayout.translationFontSize(fontSize);
      final double softPad = LyricLayout.softEdgeAntiAlias
          ? LyricLayout.softEdgePad(transFontSize)
          : 0;
      final TextPainter painter =
          TextPainter(
              textAlign: alignment == DuetAlignment.right
                  ? TextAlign.right
                  : alignment == DuetAlignment.center
                  ? TextAlign.center
                  : TextAlign.left,
              textDirection: TextDirection.ltr,
            )
            ..text = TextSpan(
              text: plan.rowTexts.join('\n'),
              style: LyricLayout.paintStyle(
                color: const Color(0xFFFFFFFF),
                fontSize: transFontSize,
                height: LyricLayout.translationLineHeight,
              ),
            );
      painter.layout(maxWidth: maxTextWidth);
      final double logicalWidth = painter.width;
      final double logicalHeight = painter.height;
      if (logicalWidth <= 0 || logicalHeight <= 0) {
        painter.dispose();
        return null;
      }
      final double scale = _auxTextBakeScale();
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder);
      canvas.scale(scale, scale);
      painter.paint(canvas, Offset(softPad, softPad));
      painter.dispose();
      final ui.Picture picture = recorder.endRecording();
      final ui.Image image = await picture.toImage(
        ((logicalWidth + softPad * 2) * scale).ceil(),
        ((logicalHeight + softPad * 2) * scale).ceil(),
      );
      picture.dispose();
      return AuxTextImage(
        image: image,
        width: logicalWidth,
        height: logicalHeight,
        pad: softPad,
      );
    } catch (_) {
      return null;
    }
  }

  void _clearAuxTextImages() {
    _auxTextPending.clear();
    _auxTextSignatures.clear();
    for (final image in _auxTextImages.values) {
      image.dispose();
    }
    _auxTextImages.clear();
    _auxTextImageFocus = -1;
  }

  ({
    double sigma,
    double padding,
    double blockHeight,
    double fontSize,
    double imageHeight,
  })
  _blurGeometry(int lineIndex, int blurLevel) {
    final double sigma = (blurLevel * LyricPreferences.instance.blurIntensity)
        .clamp(0.5, 10.0);
    final double fontSize = LyricLayout.fontSize(context);
    final double blockHeight = lineIndex < _lineHeights.length
        ? _lineHeights[lineIndex]
        : fontSize * LyricLayout.lineHeight;
    final double padding = sigma * 3;
    return (
      sigma: sigma,
      padding: padding,
      blockHeight: blockHeight,
      fontSize: fontSize,
      imageHeight: blockHeight + padding * 2,
    );
  }

  ({
    double sigma,
    double padding,
    double blockHeight,
    double fontSize,
    double imageHeight,
  })
  _auxBlurGeometry(int lineIndex, int blurLevel) {
    final double sigma = (blurLevel * LyricPreferences.instance.blurIntensity)
        .clamp(0.5, 10.0);
    final double fontSize = LyricLayout.fontSize(context);
    final double blockHeight = _auxSubHeightOf(lineIndex);
    final double padding = sigma * 3;
    return (
      sigma: sigma,
      padding: padding,
      blockHeight: blockHeight,
      fontSize: fontSize,
      imageHeight: blockHeight + padding * 2,
    );
  }

  String _blurGeometrySig() {
    final double fontSize = LyricLayout.fontSize(context);
    return '${fontSize.toStringAsFixed(2)}|${_viewportWidth.toStringAsFixed(2)}'
        '|${widget.enableScale}|${LyricLayout.inactiveScale.toStringAsFixed(4)}'
        '|${LyricLayout.lineHeight.toStringAsFixed(4)}'
        '|${LyricLayout.fontFamily}|${LyricPreferences.instance.blurIntensity.toStringAsFixed(4)}'
        '|${LyricLayout.fontWeight.value}'
        '|${LyricPreferences.instance.displayMode.name}';
  }

  String _blurCacheSignature(int lineIndex, int blurLevel) {
    final String text = lineIndex < _cleanedLines.length
        ? _cleanedLines[lineIndex].text
        : '';
    return '${_blurGeometrySig()}|${_duetAlignmentAt(lineIndex).name}'
        '|${text.length}:${text.hashCode}|$blurLevel';
  }

  String _auxBlurCacheSignature(int lineIndex, int blurLevel) {
    final String text = lineIndex < _auxWrapPlans.length
        ? _auxWrapPlans[lineIndex].rowTexts.join('\n')
        : '';
    return '${_blurGeometrySig()}|${_duetAlignmentAt(lineIndex).name}'
        '|aux|${text.length}:${text.hashCode}|$blurLevel';
  }

  Future<ui.Image?> _renderLineBlur(
    int lineIndex,
    int blurLevel,
    DuetAlignment alignment,
  ) async {
    try {
      if (_viewportWidth <= 0) return null;

      final geom = _blurGeometry(lineIndex, blurLevel);
      final double sigma = geom.sigma;
      final double padding = geom.padding;
      final double fontSize = geom.fontSize;
      final double renderHeight = geom.imageHeight;
      final double leftPadding = fontSize;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      final textPainter = TextPainter(textDirection: TextDirection.ltr);
      textPainter.text = TextSpan(
        text: _cleanedLines[lineIndex].text,
        style: TextStyle(
          color: Color.fromRGBO(
            LyricLayout.textRed,
            LyricLayout.textGreen,
            LyricLayout.textBlue,
            LyricLayout.blurBakedAlpha,
          ),
          fontSize: fontSize,
          height: LyricLayout.lineHeight,

          fontFamily: LyricLayout.fontFamily,
          fontWeight: LyricLayout.fontWeight,
        ),
      );

      textPainter.layout(maxWidth: double.infinity);

      final blurPaint = Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: tvBlurSigma(sigma),
          sigmaY: tvBlurSigma(sigma),
        );
      canvas.saveLayer(
        Rect.fromLTWH(0, 0, _viewportWidth, renderHeight),
        blurPaint,
      );

      final double blurScale = LyricLayout.blurRenderScale(
        enableScale: widget.enableScale,
      );
      final double pivotX = alignment == DuetAlignment.right
          ? _viewportWidth - leftPadding
          : alignment == DuetAlignment.center
          ? _viewportWidth / 2
          : leftPadding;
      final double pivotY = padding + geom.blockHeight / 2;
      canvas.save();
      canvas.translate(pivotX, pivotY);
      canvas.scale(blurScale, blurScale);
      canvas.translate(-pivotX, -pivotY);

      final LyricWrapPlan blurPlan = lineIndex < _wrapPlans.length
          ? _wrapPlans[lineIndex]
          : _emptyPlan;
      final bool isMultiLine = blurPlan.rowCount > 1;
      if (!isMultiLine) {
        final double x = _blurAlignX(
          alignment,
          leftPadding,
          textPainter.width,
          _viewportWidth,
        );
        textPainter.paint(canvas, Offset(x, padding));
      } else {
        _paintBlurMultiLineAligned(
          canvas,
          textPainter,
          alignment,
          leftPadding,
          padding,
          fontSize,
          _viewportWidth,
          blurPlan,
        );
      }
      canvas.restore();
      canvas.restore();

      final picture = recorder.endRecording();

      final image = await picture.toImage(
        _viewportWidth.round(),
        renderHeight.round(),
      );

      picture.dispose();
      return image;
    } catch (_) {
      return null;
    }
  }

  Future<ui.Image?> _renderAuxBlur(
    int lineIndex,
    int blurLevel,
    DuetAlignment alignment,
  ) async {
    try {
      if (_viewportWidth <= 0) return null;
      if (lineIndex < 0 || lineIndex >= _cleanedLines.length) return null;
      final geom = _auxBlurGeometry(lineIndex, blurLevel);
      if (geom.blockHeight <= 0) return null;

      final double sigma = geom.sigma;
      final double padding = geom.padding;
      final double fontSize = geom.fontSize;
      final double renderHeight = geom.imageHeight;
      final double leftPadding = fontSize;
      final double maxTextWidth = _viewportWidth - fontSize * 2;

      final LyricLine line = _cleanedLines[lineIndex];
      final String? auxText =
          LyricPreferences.instance.displayMode == LyricDisplayMode.roma
          ? line.roma
          : line.translation;
      if (auxText == null || auxText.isEmpty) return null;

      final LyricWrapPlan auxPlan = lineIndex < _auxWrapPlans.length
          ? _auxWrapPlans[lineIndex]
          : LyricWrapPlanner.forText(
              auxText,
              LyricLayout.auxStyle(fontSize),
              maxTextWidth,
              balanced: LyricPreferences.instance.lineBalance,
            );

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      final textPainter = TextPainter(
        textAlign: alignment == DuetAlignment.right
            ? TextAlign.right
            : alignment == DuetAlignment.center
            ? TextAlign.center
            : TextAlign.left,
        textDirection: TextDirection.ltr,
      );
      textPainter.text = TextSpan(
        text: auxPlan.rowTexts.join('\n'),
        style: TextStyle(
          color: Color.fromRGBO(
            LyricLayout.textRed,
            LyricLayout.textGreen,
            LyricLayout.textBlue,
            LyricLayout.blurAuxBakedAlpha,
          ),
          fontSize: LyricLayout.translationFontSize(fontSize),
          height: LyricLayout.translationLineHeight,
          fontFamily: LyricLayout.fontFamily,
          fontWeight: LyricLayout.fontWeight,
        ),
      );
      textPainter.layout(maxWidth: maxTextWidth);

      final blurPaint = Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: tvBlurSigma(sigma),
          sigmaY: tvBlurSigma(sigma),
        );
      canvas.saveLayer(
        Rect.fromLTWH(0, 0, _viewportWidth, renderHeight),
        blurPaint,
      );

      final double blurScale = LyricLayout.blurRenderScale(
        enableScale: widget.enableScale,
      );
      final double pivotX = alignment == DuetAlignment.right
          ? _viewportWidth - leftPadding
          : alignment == DuetAlignment.center
          ? _viewportWidth / 2
          : leftPadding;

      final double pivotY = padding + geom.blockHeight / 2;
      canvas.save();
      canvas.translate(pivotX, pivotY);
      canvas.scale(blurScale, blurScale);
      canvas.translate(-pivotX, -pivotY);
      canvas.save();
      canvas.translate(leftPadding, padding);
      textPainter.paint(canvas, Offset.zero);
      canvas.restore();
      canvas.restore();
      canvas.restore();

      final picture = recorder.endRecording();
      final image = await picture.toImage(
        _viewportWidth.round(),
        renderHeight.round(),
      );
      picture.dispose();
      return image;
    } catch (_) {
      return null;
    }
  }

  double _blurAlignX(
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

  void _paintBlurMultiLineAligned(
    Canvas canvas,
    TextPainter painter,
    DuetAlignment alignment,
    double leftPadding,
    double padding,
    double fontSize,
    double viewportWidth,
    LyricWrapPlan plan,
  ) {
    final String text = painter.text?.toPlainText() ?? '';
    if (text.isEmpty) return;

    final List<String> rowTexts = plan.rowTexts;

    final double mainLineHeight = fontSize * LyricLayout.lineHeight;
    final double wrapLineHeight =
        mainLineHeight * LyricLayout.wrapLineHeightFactor;
    final lineMeasurer = TextPainter(textDirection: TextDirection.ltr);
    for (int i = 0; i < rowTexts.length; i++) {
      final bool isFirstRow = i == 0;
      final double rowHeight = isFirstRow
          ? LyricLayout.lineHeight
          : LyricLayout.lineHeight * LyricLayout.wrapLineHeightFactor;
      lineMeasurer.text = TextSpan(
        text: rowTexts[i],
        style: painter.text!.style!.copyWith(height: rowHeight),
      );
      lineMeasurer.layout(maxWidth: double.infinity);
      final double x = _blurAlignX(
        alignment,
        leftPadding,
        lineMeasurer.width,
        viewportWidth,
      );
      final double y = isFirstRow
          ? padding
          : padding + mainLineHeight + (i - 1) * wrapLineHeight;
      lineMeasurer.paint(canvas, Offset(x, y));
    }
    lineMeasurer.dispose();
  }
}

class _CascadeRound {
  const _CascadeRound({
    required this.anchorLine,
    required this.startLine,
    required this.clockMs,
    required this.scale,
  });

  final int anchorLine;

  final int startLine;

  final double clockMs;

  final double scale;
}

class _FadeShaderCache {
  ui.Shader? _shader;
  Rect? _bounds;

  ui.Shader forBounds(Rect bounds) {
    if (_shader != null && bounds == _bounds) return _shader!;
    const double fadeHeight = 24.0;
    final double fadeRatio = (fadeHeight / bounds.height).clamp(0.0, 0.5);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [
        Colors.transparent,
        Colors.black,
        Colors.black,
        Colors.transparent,
      ],
      stops: [0.0, fadeRatio, 1.0 - fadeRatio, 1.0],
    ).createShader(bounds);
    _shader = shader;
    _bounds = bounds;
    return shader;
  }
}

class _BlurLayersPainter extends CustomPainter {
  _BlurLayersPainter({required this.state, required Listenable repaint})
    : super(repaint: repaint);

  final _AppleLyricsViewState state;

  @override
  void paint(Canvas canvas, Size size) => state._paintBlurLayers(canvas, size);

  @override
  bool shouldRepaint(covariant _BlurLayersPainter oldDelegate) => true;
}

class _LyricsPainter extends CustomPainter {
  List<LyricLine> lines;
  List<DuetAlignment> duetAlignments;

  int focusLineIndex;

  bool activationHeld;
  double posY;
  double fontSize;
  double mainLineHeight;
  List<double> lineHeights;
  List<double> lineTops;
  double viewportHeight;
  double viewportWidth;

  bool onlyFocusLine = false;

  bool skipFocusLine = false;

  final _FadeShaderCache _fade = _FadeShaderCache();
  double maxLineWidth;
  int currentTimeMs;
  bool enableScale;
  Map<int, WordRenderer> wordRenderers;
  Map<int, LineRenderer> lineRenderers;

  List<double> perLineScales;
  EmphasizeEffect emphasizeEffect;
  InterludeDots interludeDots;
  List<int> interludeAfterIndices;
  double interludePlaceholderHeight;
  int activeInterludeIdx;
  int lastActiveAnchorIdx;
  double interludeExpandProgress;

  List<double> auxProgress;
  List<double> auxTargets;
  List<double> auxTopsPrefix;
  int auxProgressGeneration;

  List<double> auxSubHeights;

  List<LyricWrapPlan> wrapPlans;
  List<LyricWrapPlan> auxPlans;
  List<double> perLineOffsets;
  double blurFade;
  bool blurActive;

  Iterable<int> blurReadyLineIndices;

  Iterable<int> auxBlurReadyLineIndices;

  Map<int, AuxTextImage> auxTextImages;
  int textColorValue;
  int? activeLineColorValue;

  int? aboveLineColorValue;
  int linesGeneration;
  int lineHeightsGeneration;
  int lineTopsGeneration;
  int interludeAfterIndicesGeneration;
  int perLineOffsetsGeneration;

  _LyricsPainter({
    super.repaint,
    required this.lines,
    required this.duetAlignments,
    required this.focusLineIndex,
    required this.activationHeld,
    required this.posY,
    required this.fontSize,
    required this.mainLineHeight,
    required this.lineHeights,
    required this.lineTops,
    required this.viewportHeight,
    required this.viewportWidth,
    required this.maxLineWidth,
    required this.currentTimeMs,
    required this.enableScale,
    required this.wordRenderers,
    required this.lineRenderers,
    required this.perLineScales,
    required this.emphasizeEffect,
    required this.interludeDots,
    required this.interludeAfterIndices,
    required this.interludePlaceholderHeight,
    required this.activeInterludeIdx,
    required this.lastActiveAnchorIdx,
    required this.interludeExpandProgress,
    required this.auxProgress,
    required this.auxTargets,
    required this.auxTopsPrefix,
    required this.auxProgressGeneration,
    required this.auxSubHeights,
    required this.wrapPlans,
    required this.auxPlans,
    required this.perLineOffsets,
    required this.blurFade,
    required this.blurActive,
    this.blurReadyLineIndices = const <int>[],
    this.auxBlurReadyLineIndices = const <int>[],
    this.auxTextImages = const <int, AuxTextImage>{},
    required this.textColorValue,
    required this.activeLineColorValue,
    required this.aboveLineColorValue,
    required this.linesGeneration,
    required this.lineHeightsGeneration,
    required this.lineTopsGeneration,
    required this.interludeAfterIndicesGeneration,
    required this.perLineOffsetsGeneration,
  });

  void updatePerFrame({
    required int focusLineIndex,
    required bool activationHeld,
    required double posY,
    required int currentTimeMs,
    required double blurFade,
    required double interludeExpandProgress,
    required int activeInterludeIdx,
    required int lastActiveAnchorIdx,
    required List<double> auxProgress,
    required List<double> auxTargets,
    required List<double> auxTopsPrefix,
    required int auxProgressGeneration,
    required List<double> auxSubHeights,
    required List<double> perLineOffsets,
    required int perLineOffsetsGeneration,
    required List<double> perLineScales,
  }) {
    this.focusLineIndex = focusLineIndex;
    this.activationHeld = activationHeld;
    this.posY = posY;
    this.currentTimeMs = currentTimeMs;
    this.blurFade = blurFade;
    this.interludeExpandProgress = interludeExpandProgress;
    this.activeInterludeIdx = activeInterludeIdx;
    this.lastActiveAnchorIdx = lastActiveAnchorIdx;
    this.auxProgress = auxProgress;
    this.auxTargets = auxTargets;
    this.auxTopsPrefix = auxTopsPrefix;
    this.auxProgressGeneration = auxProgressGeneration;
    this.auxSubHeights = auxSubHeights;
    this.perLineOffsets = perLineOffsets;
    this.perLineOffsetsGeneration = perLineOffsetsGeneration;
    this.perLineScales = perLineScales;
  }

  double _heightOf(int i) =>
      (i < lineHeights.length ? lineHeights[i] : mainLineHeight) +
      _transExtra(i);

  double _topOf(int i) =>
      i < lineTops.length ? lineTops[i] : i * mainLineHeight;

  double _auxSubHeightOf(int i) =>
      (i >= 0 && i < auxSubHeights.length) ? auxSubHeights[i] : 0;

  double _auxProgressAt(int i) =>
      (i >= 0 && i < auxProgress.length) ? auxProgress[i] : 0.0;

  double _transExtra(int i) => _auxSubHeightOf(i) * _auxProgressAt(i);

  double _transDeltaBefore(int i) {
    if (i <= 0) return 0;
    final int last = auxTopsPrefix.length - 1;
    if (last <= 0) return 0;
    return auxTopsPrefix[i < last ? i : last];
  }

  double _interludeOffsetBefore(int lineIndex) {
    if (interludeExpandProgress <= 0) return 0;
    final int anchorIdx = lastActiveAnchorIdx;
    if (anchorIdx == _AppleLyricsViewState._noInterludeAnchor ||
        anchorIdx >= lineIndex) {
      return 0;
    }
    return interludePlaceholderHeight * interludeExpandProgress;
  }

  Rect? _edgeFadeRect(double top, double height, Size size) {
    const double fadeHeight = 24.0;
    final double bottom = top + height;
    if (top >= fadeHeight && bottom <= size.height - fadeHeight) return null;
    final Rect rect = Rect.fromLTWH(
      0,
      top,
      size.width,
      height,
    ).intersect(Offset.zero & size);
    return rect.isEmpty ? null : rect;
  }

  void _applyEdgeFade(Canvas canvas, Rect rect, Size size) {
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = _fade.forBounds(Offset.zero & size),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double startX = fontSize * 1.0;

    final double paintPad = fontSize * 2.0;

    int startI = 0;
    if (lineTops.isNotEmpty && lines.isNotEmpty) {
      int lo = 0, hi = lines.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        final double yMid = _topOf(mid) + _transDeltaBefore(mid) + posY;
        if (yMid + _heightOf(mid) < -paintPad) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }

      startI = math.max(0, lo - 2);
    }

    for (int i = startI; i < lines.length; i++) {
      final line = lines[i];
      final double lineHeight = _heightOf(i);

      final double offset = i < perLineOffsets.length ? perLineOffsets[i] : 0.0;
      final double y =
          _topOf(i) +
          _transDeltaBefore(i) +
          _interludeOffsetBefore(i) +
          posY +
          offset;

      if (y + lineHeight < -paintPad) continue;
      if (y > viewportHeight + paintPad) break;

      final bool isActive = !activationHeld && i == focusLineIndex;

      if (onlyFocusLine && i != focusLineIndex) continue;
      if (skipFocusLine && i == focusLineIndex) continue;

      final bool auxExiting =
          i < auxTargets.length && auxTargets[i] < _auxProgressAt(i) - 1e-4;
      final bool auxBlurReady =
          _auxProgressAt(i) <= 0.001 ||
          (auxBlurReadyLineIndices.contains(i) && !auxExiting);
      if (blurActive &&
          blurFade > 0.99 &&
          !isActive &&
          auxBlurReady &&
          blurReadyLineIndices.contains(i) &&
          !(lineRenderers[i]?.isExitFading ?? false)) {
        continue;
      }

      final double steadyScale = enableScale
          ? math.max(LyricLayout.inactiveScale, _minLegibleLineScale(fontSize))
          : LyricLayout.activeScale;
      final double scale = i < perLineScales.length
          ? perLineScales[i]
          : steadyScale;
      final double alphaScale = isActive
          ? LyricLayout.activeScale
          : (enableScale ? LyricLayout.inactiveScale : LyricLayout.activeScale);

      final DuetAlignment alignment = i < duetAlignments.length
          ? duetAlignments[i]
          : DuetAlignment.defaultAlign;

      final Rect? fadeRect = _edgeFadeRect(
        y - fontSize * 0.4,
        lineHeight + _transExtra(i) + fontSize * 0.8,
        size,
      );
      if (fadeRect != null) canvas.saveLayer(fadeRect, Paint());

      canvas.save();
      final double pivotX;
      if (alignment == DuetAlignment.right) {
        pivotX = viewportWidth - startX;
      } else if (alignment == DuetAlignment.center) {
        pivotX = viewportWidth / 2;
      } else {
        pivotX = startX;
      }
      final double pivotY = y + lineHeight / 2;
      canvas.translate(pivotX, pivotY);
      canvas.scale(scale, scale);
      canvas.translate(-pivotX, -pivotY);

      final bool useWordRenderer = isActive && line.hasWordTiming;

      final int? lineColorValue = lineColorOverrideValue(
        activeLineColorValue: activeLineColorValue,
        aboveLineColorValue: aboveLineColorValue,
        isActive: isActive,
        isAboveCurrent: i < focusLineIndex,
      );

      final bool auxBlurCovers =
          blurActive &&
          !isActive &&
          auxBlurReadyLineIndices.contains(i) &&
          i < auxTargets.length &&
          !(auxTargets[i] < _auxProgressAt(i) - 1e-4);
      final double auxClearFade = auxBlurCovers ? (1.0 - blurFade) : 1.0;
      if (useWordRenderer) {
        final renderer = wordRenderers[i] ?? WordRenderer();

        final double auxP = _auxProgressAt(i);
        renderer.translationExpand = auxP;
        renderer.translationFade = auxP * auxClearFade;
        renderer.translationExiting = false;
        renderer.setLineState(
          isActive: true,
          scale: alphaScale,
          blurFade: blurFade,
          blurActive: blurActive,
          activeColorValue: lineColorValue,
        );
        renderer.paintLine(
          canvas,
          Offset(startX, y),
          line,
          fontSize,
          maxWidth: maxLineWidth,
          alignment: alignment,
          viewportWidth: viewportWidth,
          wrapPlan: i < wrapPlans.length ? wrapPlans[i] : null,
          auxPlan: i < auxPlans.length ? auxPlans[i] : null,
          auxImage: auxTextImages[i],
        );
      } else {
        final renderer = lineRenderers[i] ?? LineRenderer();

        final double auxP = _auxProgressAt(i);
        final double auxT = (i >= 0 && i < auxTargets.length)
            ? auxTargets[i]
            : 0.0;
        renderer.translationExpand = auxP;
        renderer.translationFade = auxP * auxClearFade;
        renderer.translationExiting = auxT < auxP - 1e-4;
        renderer.setLineState(
          isActive: isActive,
          scale: alphaScale,
          blurFade: blurFade,
          blurActive: blurActive,
          activeColorValue: lineColorValue,

          isAboveCurrent: aboveLineColorValue != null && i < focusLineIndex,
        );
        final bool staticPainted =
            !isActive &&
            auxP <= 0.001 &&
            renderer.tryPaintLineStatic(
              canvas,
              Offset(startX, y),
              line,
              fontSize,
              maxWidth: maxLineWidth,
              alignment: alignment,
              viewportWidth: viewportWidth,
              wrapPlan: i < wrapPlans.length ? wrapPlans[i] : null,
              colorValue: lineColorValue,
            );
        if (!staticPainted) {
          renderer.paintLine(
            canvas,
            Offset(startX, y),
            line,
            fontSize,
            maxWidth: maxLineWidth,
            alignment: alignment,
            viewportWidth: viewportWidth,
            wrapPlan: i < wrapPlans.length ? wrapPlans[i] : null,
            auxPlan: i < auxPlans.length ? auxPlans[i] : null,
            auxImage: auxTextImages[i],
          );
        }
      }

      canvas.restore();
      if (fadeRect != null) {
        _applyEdgeFade(canvas, fadeRect, size);
        canvas.restore();
      }
    }

    if (onlyFocusLine &&
        interludeDots.shouldRender &&
        interludeExpandProgress > 0 &&
        lastActiveAnchorIdx != _AppleLyricsViewState._noInterludeAnchor &&
        lastActiveAnchorIdx < lines.length) {
      final int anchorIdx = lastActiveAnchorIdx;
      final double anchorBottomY;
      if (anchorIdx < 0) {
        anchorBottomY = _topOf(0) + _transDeltaBefore(0) + posY;
      } else {
        anchorBottomY =
            _topOf(anchorIdx) +
            _heightOf(anchorIdx) +
            _transDeltaBefore(anchorIdx) +
            _interludeOffsetBefore(anchorIdx) +
            posY;
      }

      final double centerY = anchorBottomY + interludePlaceholderHeight / 2;

      final double dotRadius =
          fontSize * LyricPreferences.instance.interludeDotRadius;
      final double dotSpacing =
          fontSize * LyricPreferences.instance.interludeDotSpacing;

      double dotsStartX =
          fontSize * LyricPreferences.instance.interludeDotsStartX;
      final LyricPosition position = effectiveLyricPosition();
      if (position == LyricPosition.center) {
        dotsStartX = (viewportWidth / 2 - (dotSpacing + dotRadius)).clamp(
          0.0,
          viewportWidth,
        );
      } else if (position == LyricPosition.right) {
        dotsStartX =
            (viewportWidth -
                    fontSize * LyricPreferences.instance.interludeDotsStartX -
                    2 * (dotSpacing + dotRadius))
                .clamp(0.0, viewportWidth);
      }
      interludeDots.paintAtLineY(
        canvas,
        dotsStartX,
        centerY,
        dotRadius: dotRadius,
        spacing: dotSpacing,

        colorValue: activeLineColorValue ?? LyricLayout.textColorValue,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LyricsPainter oldDelegate) {
    return false;
  }
}

class _RepaintNotifier extends ChangeNotifier {
  void fireRepaint() {
    notifyListeners();
  }
}
