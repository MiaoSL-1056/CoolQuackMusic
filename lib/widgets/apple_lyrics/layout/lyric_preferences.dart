import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/windows_default_font.dart';
import 'lyric_aux_scope.dart';

enum LyricFontSource { system, bundled, custom }

enum LyricDisplayMode { translation, roma }

enum LyricFillMode { classic, sweep }

enum GlowThresholdMode { adaptive, fixed }

enum LyricPosition { left, center, right }

LyricPosition lyricPositionFromName(String? name) => switch (name) {
  'center' => LyricPosition.center,
  'right' => LyricPosition.right,
  _ => LyricPosition.left,
};

String lyricPositionLabel(LyricPosition position) => switch (position) {
  LyricPosition.left => '置左',
  LyricPosition.center => '居中',
  LyricPosition.right => '置右',
};

class LyricPreferences extends ChangeNotifier {
  LyricPreferences._();
  static final LyricPreferences instance = LyricPreferences._();

  static const String lyricCustomFontFamily = 'LyricUserCustomFont';

  static const double minFontSize = 12;

  static const double maxFontSize = 50;

  static const double defaultFontSize = 15;

  static const double defaultUserFontSize = 22;

  static const double minLineSpacing = 0.5;

  static const double maxLineSpacing = 2.0;

  static const double defaultLineSpacing = 1.5;

  static const int minFontWeight = 300;

  static const int maxFontWeight = 900;

  static const int defaultFontWeight = 400;

  static const double minGlowThresholdFactor = 1.0;

  static const double maxGlowThresholdFactor = 2.0;

  static const double defaultGlowThresholdFactor = 1.2;

  static const double minGlowFixedThresholdMs = 500;

  static const double maxGlowFixedThresholdMs = 2000;

  static const double defaultGlowFixedThresholdMs = 1000;

  static const double minInactiveScale = 0.80;

  static const double maxInactiveScale = 1.00;

  static const double defaultInactiveScale = 0.850;

  static const int inactiveScaleDivisions = 40;

  static const double minAlignPosition = 0.15;

  static const double maxAlignPosition = 0.65;

  static const double defaultAlignPosition = 0.35;

  static const int alignPositionDivisions = 50;

  static const double minCascadeMaxDelayMs = 100;

  static const double maxCascadeMaxDelayMs = 2000;

  static const double defaultCascadeMaxDelayMs = 750;

  static const double minCascadeBaseStepMs = 20;

  static const double maxCascadeBaseStepMs = 200;

  static const double defaultCascadeBaseStepMs = 60;

  static const double minCascadeDecayX = 1.0;

  static const double maxCascadeDecayX = 2.0;

  static const double defaultCascadeDecayX = 1.1;

  static const double minPreStartBiasMs = 0;

  static const double maxPreStartBiasMs = 300;

  static const double defaultPreStartBiasMs = 0;

  static const double minLiftHeightPx = 0.0;

  static const double maxLiftHeightPx = 10.0;

  static const double defaultLiftHeightPx = 3.0;

  static const double minPlayedOpacity = 0.0;

  static const double maxPlayedOpacity = 1.0;

  static const double defaultPlayedOpacity = 1.0;

  static const double minUnplayedOpacity = 0.0;

  static const double maxUnplayedOpacity = 1.0;

  static const double defaultUnplayedOpacity = 0.4;

  static double get minFontSizeForCurrentPlatform =>
      Platform.isWindows ? 12 : minFontSize;
  static double get maxFontSizeForCurrentPlatform =>
      Platform.isWindows ? 88 : maxFontSize;
  static double get defaultFontSizeForCurrentPlatform =>
      Platform.isWindows ? 50 : _deviceDefaultFontSize;

  static int get minFontWeightForCurrentPlatform =>
      Platform.isWindows ? 300 : minFontWeight;
  static int get maxFontWeightForCurrentPlatform =>
      Platform.isWindows ? 900 : maxFontWeight;
  static int get defaultFontWeightForCurrentPlatform =>
      Platform.isWindows ? 900 : _deviceDefaultFontWeight;

  static double get minLineSpacingForCurrentPlatform =>
      Platform.isWindows ? 0.4 : minLineSpacing;
  static double get maxLineSpacingForCurrentPlatform =>
      Platform.isWindows ? 1.2 : maxLineSpacing;
  static double get defaultLineSpacingForCurrentPlatform =>
      Platform.isWindows ? 0.8 : _deviceDefaultLineSpacing;

  static double get minInactiveScaleForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.0 : minInactiveScale;
  static double get maxInactiveScaleForCurrentPlatform => maxInactiveScale;
  static double get defaultInactiveScaleForCurrentPlatform =>
      Platform.isWindows ? 0.60 : defaultInactiveScale;

  static double get minAlignPositionForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.05 : minAlignPosition;
  static double get maxAlignPositionForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.65 : maxAlignPosition;
  static double get defaultAlignPositionForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.35 : defaultAlignPosition;

  static double get minLiftHeightPxForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.0 : minLiftHeightPx;
  static double get maxLiftHeightPxForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 3.4 : maxLiftHeightPx;
  static double get defaultLiftHeightPxForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 1.7 : defaultLiftHeightPx;

  static double get minInterludeDotsStartXForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.0 : minInterludeDotsStartX;
  static double get maxInterludeDotsStartXForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 3.0 : maxInterludeDotsStartX;
  static double get defaultInterludeDotsStartXForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid
      ? 1.5
      : defaultInterludeDotsStartX;

  static double get minInterludeDotRadiusForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.04 : minInterludeDotRadius;
  static double get maxInterludeDotRadiusForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.32 : maxInterludeDotRadius;
  static double get defaultInterludeDotRadiusForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid
      ? 0.18
      : defaultInterludeDotRadius;

  static double get minInterludeDotSpacingForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.30 : minInterludeDotSpacing;
  static double get maxInterludeDotSpacingForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 1.50 : maxInterludeDotSpacing;
  static double get defaultInterludeDotSpacingForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid
      ? 0.90
      : defaultInterludeDotSpacing;

  static double get minCascadeMaxDelayMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0 : minCascadeMaxDelayMs;
  static double get maxCascadeMaxDelayMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 1980 : maxCascadeMaxDelayMs;
  static double get defaultCascadeMaxDelayMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 990 : defaultCascadeMaxDelayMs;

  static double get minCascadeBaseStepMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0 : minCascadeBaseStepMs;
  static double get maxCascadeBaseStepMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 160 : maxCascadeBaseStepMs;
  static double get defaultCascadeBaseStepMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 80 : defaultCascadeBaseStepMs;

  static double get minCascadeDecayXForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 0.50 : minCascadeDecayX;
  static double get maxCascadeDecayXForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 1.50 : maxCascadeDecayX;
  static double get defaultCascadeDecayXForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 1.00 : defaultCascadeDecayX;

  static double get minGlowFixedThresholdMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 100 : minGlowFixedThresholdMs;
  static double get maxGlowFixedThresholdMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid ? 900 : maxGlowFixedThresholdMs;
  static double get defaultGlowFixedThresholdMsForCurrentPlatform =>
      Platform.isWindows || Platform.isAndroid
      ? 500
      : defaultGlowFixedThresholdMs;

  static double get minBlurIntensityForCurrentPlatform =>
      Platform.isWindows ? 0.5 : minBlurIntensity;
  static double get maxBlurIntensityForCurrentPlatform =>
      Platform.isWindows ? 1.5 : maxBlurIntensity;
  static double get defaultBlurIntensityForCurrentPlatform =>
      defaultBlurIntensity;

  static double get minDynamicColorMixRatioForCurrentPlatform =>
      minDynamicColorMixRatio;
  static double get maxDynamicColorMixRatioForCurrentPlatform =>
      Platform.isWindows ? 0.30 : maxDynamicColorMixRatio;
  static double get defaultDynamicColorMixRatioForCurrentPlatform =>
      defaultDynamicColorMixRatio;

  static double get minGlowIntensityForCurrentPlatform => minGlowIntensity;
  static double get maxGlowIntensityForCurrentPlatform =>
      Platform.isWindows ? 1.8 : maxGlowIntensity;
  static double get defaultGlowIntensityForCurrentPlatform =>
      defaultGlowIntensity;

  static double get minGlowThresholdFactorForCurrentPlatform =>
      Platform.isWindows ? 0.6 : minGlowThresholdFactor;
  static double get maxGlowThresholdFactorForCurrentPlatform =>
      Platform.isWindows ? 1.8 : maxGlowThresholdFactor;
  static double get defaultGlowThresholdFactorForCurrentPlatform =>
      defaultGlowThresholdFactor;

  static const bool defaultStaggerFromCurrentLine = true;

  static double get minPlayedOpacityForCurrentPlatform => minPlayedOpacity;
  static double get maxPlayedOpacityForCurrentPlatform => maxPlayedOpacity;
  static double get defaultPlayedOpacityForCurrentPlatform =>
      defaultPlayedOpacity;
  static double get minUnplayedOpacityForCurrentPlatform => minUnplayedOpacity;
  static double get maxUnplayedOpacityForCurrentPlatform => maxUnplayedOpacity;
  static double get defaultUnplayedOpacityForCurrentPlatform =>
      defaultUnplayedOpacity;

  static const double minBlurIntensity = 0.5;

  static const double maxBlurIntensity = 2.0;

  static const double defaultBlurIntensity = 1.0;

  static const double minBlurLevelFadeMs = 50.0;

  static const double maxBlurLevelFadeMs = 1000.0;

  static const double defaultBlurLevelFadeMs = 500.0;

  static const double minEntryBlurFadeMs = 100.0;

  static const double maxEntryBlurFadeMs = 1000.0;

  static const double defaultEntryBlurFadeMs = 600.0;

  static const double minDynamicColorMixRatio = 0.0;

  static const double maxDynamicColorMixRatio = 1.0;

  static const double defaultDynamicColorMixRatio = 0.15;

  static const bool defaultUseAboveLinesPlayedColor = false;

  static const double minGlowIntensity = 0.2;

  static const double maxGlowIntensity = 2.0;

  static const double defaultGlowIntensity = 1.0;

  static const bool defaultGlowCharScale = true;

  static const bool defaultSoftEdgeAntiAlias = false;

  static const double minInterludeDotsStartX = 0.0;

  static const double maxInterludeDotsStartX = 6.0;

  static const double defaultInterludeDotsStartX = 1.5;

  static const double minInterludeDotRadius = 0.04;

  static const double maxInterludeDotRadius = 0.40;

  static const double defaultInterludeDotRadius = 0.18;

  static const double minInterludeDotSpacing = 0.3;

  static const double maxInterludeDotSpacing = 2.5;

  static const double defaultInterludeDotSpacing = 0.9;

  static double get _deviceDefaultFontSize =>
      Platform.isWindows ? 50 : (_isPadDevice() ? 40 : 29);

  static int get _deviceDefaultFontWeight =>
      Platform.isWindows ? 900 : (_isPadDevice() ? 900 : 600);

  static double get _deviceDefaultLineSpacing =>
      Platform.isWindows ? 0.8 : (_isPadDevice() ? 0.9 : 1.4);

  static bool _isPadDevice() {
    final view = ui.PlatformDispatcher.instance.views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    return size.shortestSide >= 600;
  }

  static const String _keyFontSize = 'lyric_font_size';
  static const String _keyLineSpacing = 'lyric_line_spacing';
  static const String _keyFontWeight = 'lyric_font_weight';
  static const String _keyUseGaussianBlur = 'lyric_use_gaussian_blur';
  static const String _keyBlurIntensity = 'lyric_blur_intensity';
  static const String _keyBlurLevelCrossfade = 'lyric_blur_level_crossfade';
  static const String _keyBlurLevelFadeMs = 'lyric_blur_level_fade_ms';
  static const String _keyEarlyLineSwitch = 'lyric_early_line_switch';
  static const String _keyEntryBlurFadeMs = 'lyric_entry_blur_fade_ms';
  static const String _keyUseGlowEffect = 'lyric_use_glow_effect';
  static const String _keyGlowIntensity = 'lyric_glow_intensity';
  static const String _keyGlowCharScale = 'lyric_glow_char_scale';
  static const String _keySoftEdgeAntiAlias = 'lyric_soft_edge_antialias';
  static const String _keyUseFlowingBackground = 'lyric_use_flowing_background';
  static const String _keyFontSource = 'lyric_font_source';
  static const String _keyCustomFontPath = 'lyric_custom_font_path';
  static const String _keyCustomTextColor = 'lyric_custom_text_color';
  static const String _keyShowTranslation = 'lyric_show_translation';
  static const String _keyDisplayMode = 'lyric_display_mode';
  static const String _keyUseDuetLayout = 'lyric_use_duet_layout';
  static const String _keyLyricPosition = 'lyric_position';
  static const String _keyLineBalance = 'lyric_line_balance';
  static const String _keyEcoMode = 'lyric_eco_mode';
  static const String _keyUseDynamicLyricColor = 'lyric_dynamic_color';
  static const String _keyDynamicColorMixRatio =
      'lyric_dynamic_color_mix_ratio';
  static const String _keyAboveLinesPlayedColor =
      'lyric_above_lines_played_color';
  static const String _keyGlowThresholdFactor = 'lyric_glow_threshold_factor';
  static const String _keyGlowThresholdMode = 'lyric_glow_threshold_mode';
  static const String _keyGlowFixedThresholdMs =
      'lyric_glow_fixed_threshold_ms';
  static const String _keyInactiveScale = 'lyric_inactive_scale';
  static const String _keyAlignPosition = 'lyric_align_position';
  static const String _keyCascadeMaxDelayMs = 'lyric_cascade_max_delay_ms';
  static const String _keyCascadeBaseStepMs = 'lyric_cascade_base_step_ms';
  static const String _keyCascadeDecayX = 'lyric_cascade_decay_x';
  static const String _keyPreStartBiasMs = 'lyric_prestart_bias_ms';
  static const String _keyLiftHeightPx = 'lyric_lift_height_px';
  static const String _keyStaggerFromCurrentLine = 'lyric_stagger_from_current';
  static const String _keyFillMode = 'lyric_fill_mode';
  static const String _keyHideLyricCredits = 'lyric_hide_credits';
  static const String _keyCreditPattern = 'lyric_credit_pattern';
  static const String _keyInterludeDotsStartX = 'lyric_interlude_dots_start_x';
  static const String _keyInterludeDotRadius = 'lyric_interlude_dot_radius';
  static const String _keyInterludeDotSpacing = 'lyric_interlude_dot_spacing';
  static const String _keyPlayedOpacity = 'lyric_played_opacity';
  static const String _keyUnplayedOpacity = 'lyric_unplayed_opacity';
  static const String _keyAuxScope = 'lyric_aux_scope';

  static const String _keyAuxScopeMigrated = 'lyric_aux_scope_migrated_v2';

  double _fontSize = defaultFontSizeForCurrentPlatform;
  double _lineSpacing = defaultLineSpacingForCurrentPlatform;
  int _fontWeight = defaultFontWeightForCurrentPlatform;
  bool _useGaussianBlur = false;

  double _blurIntensity = defaultBlurIntensityForCurrentPlatform;

  bool _blurLevelCrossfade = false;

  double _blurLevelFadeMs = defaultBlurLevelFadeMs;

  bool _earlyLineSwitch = false;

  double _entryBlurFadeMs = defaultEntryBlurFadeMs;
  bool _useGlowEffect = false;

  double _glowIntensity = defaultGlowIntensityForCurrentPlatform;

  bool _glowCharScale = defaultGlowCharScale;

  bool _softEdgeAntiAlias = defaultSoftEdgeAntiAlias;
  bool _useFlowingBackground = false;
  bool _useDuetLayout = false;

  LyricPosition _lyricPosition = LyricPosition.left;

  bool _lineBalance = false;
  bool _showTranslation = true;
  LyricDisplayMode _displayMode = LyricDisplayMode.translation;
  LyricFontSource _fontSource = LyricFontSource.system;
  String? _customFontPath;
  ui.Color? _customTextColor;

  bool _ecoMode = false;

  bool _useDynamicLyricColor = false;

  double _dynamicColorMixRatio = defaultDynamicColorMixRatioForCurrentPlatform;

  bool _useAboveLinesPlayedColor = defaultUseAboveLinesPlayedColor;

  double _glowThresholdFactor = defaultGlowThresholdFactorForCurrentPlatform;

  GlowThresholdMode _glowThresholdMode = GlowThresholdMode.fixed;

  double _glowFixedThresholdMs = defaultGlowFixedThresholdMsForCurrentPlatform;

  double _inactiveScale = defaultInactiveScaleForCurrentPlatform;

  double _alignPosition = defaultAlignPositionForCurrentPlatform;

  double _cascadeMaxDelayMs = defaultCascadeMaxDelayMsForCurrentPlatform;
  double _cascadeBaseStepMs = defaultCascadeBaseStepMsForCurrentPlatform;
  double _cascadeDecayX = defaultCascadeDecayXForCurrentPlatform;

  double _preStartBiasMs = defaultPreStartBiasMs;

  double _liftHeightPx = defaultLiftHeightPxForCurrentPlatform;

  bool _staggerFromCurrentLine = defaultStaggerFromCurrentLine;

  LyricFillMode _fillMode = LyricFillMode.sweep;

  bool _hideLyricCredits = false;

  String _creditPattern = '';

  double _interludeDotsStartX = defaultInterludeDotsStartX;
  double _interludeDotRadius = defaultInterludeDotRadius;
  double _interludeDotSpacing = defaultInterludeDotSpacingForCurrentPlatform;

  double _playedOpacity = defaultPlayedOpacityForCurrentPlatform;
  double _unplayedOpacity = defaultUnplayedOpacityForCurrentPlatform;

  LyricAuxScope _auxScope = LyricAuxScope.currentLine;

  String? _loadedCustomFontFamily;
  bool _loaded = false;

  double get fontSize => _fontSize;
  double get lineSpacing => _lineSpacing;

  int get fontWeightValue => _fontWeight;

  FontWeight get fontWeight => FontWeight(_fontWeight);
  bool get useGaussianBlur => _useGaussianBlur;

  double get blurIntensity => _blurIntensity;

  bool get blurLevelCrossfade => _blurLevelCrossfade;

  double get blurLevelFadeMs => _blurLevelFadeMs;

  bool get earlyLineSwitch => _earlyLineSwitch;

  double get entryBlurFadeMs => _entryBlurFadeMs;

  bool get useGlowEffect => _useGlowEffect;

  double get glowIntensity => _glowIntensity;

  bool get useGlowCharScale => _glowCharScale;

  bool get softEdgeAntiAlias => _softEdgeAntiAlias;
  bool get useFlowingBackground => _useFlowingBackground;
  bool get useDuetLayout => _useDuetLayout;

  LyricPosition get lyricPosition => _lyricPosition;

  bool get lineBalance => _lineBalance;
  bool get showTranslation => _showTranslation;
  LyricDisplayMode get displayMode => _displayMode;

  LyricAuxScope get auxScope => _auxScope;
  LyricFontSource get fontSource => _fontSource;
  String? get customFontPath => _customFontPath;
  ui.Color? get customTextColor => _customTextColor;

  bool get ecoMode => _ecoMode;

  bool get useDynamicLyricColor => _useDynamicLyricColor;

  double get dynamicColorMixRatio => _dynamicColorMixRatio;

  bool get useAboveLinesPlayedColor => _useAboveLinesPlayedColor;

  double get glowThresholdFactor => _glowThresholdFactor;

  GlowThresholdMode get glowThresholdMode => _glowThresholdMode;

  double get glowFixedThresholdMs => _glowFixedThresholdMs;

  double get inactiveScale => _inactiveScale;

  double get alignPosition => _alignPosition;

  double get cascadeMaxDelayMs => _cascadeMaxDelayMs;

  double get cascadeBaseStepMs => _cascadeBaseStepMs;

  double get cascadeDecayX => _cascadeDecayX;

  double get cascadeStepDecay => 1.0 / _cascadeDecayX;

  double get preStartBiasMs => _preStartBiasMs;

  double get liftHeightPx => _liftHeightPx;

  bool get staggerFromCurrentLine => _staggerFromCurrentLine;
  LyricFillMode get fillMode => _fillMode;

  bool get hideLyricCredits => _hideLyricCredits;

  String get creditPattern => _creditPattern;

  double get interludeDotsStartX => _interludeDotsStartX;

  double get interludeDotRadius => _interludeDotRadius;

  double get interludeDotSpacing => _interludeDotSpacing;

  double get playedOpacity => _playedOpacity;

  double get unplayedOpacity => _unplayedOpacity;

  bool get customFontLoaded => _loadedCustomFontFamily != null;

  String? get effectiveFontFamily {
    switch (_fontSource) {
      case LyricFontSource.system:
      case LyricFontSource.bundled:
        return WindowsDefaultFont.loadedFamily;
      case LyricFontSource.custom:
        return _loadedCustomFontFamily ?? WindowsDefaultFont.loadedFamily;
    }
  }

  double get lineHeightMultiplier =>
      (_fontSize / defaultFontSize) * _lineSpacing;

  Future<void> seedCoolQuackDefaults() async {
    final prefs = await SharedPreferences.getInstance();
    final seeded = <String, Object>{};
    void seed(String key, Object value) {
      if (!prefs.containsKey(key)) seeded[key] = value;
    }

    seed(_keyUseGaussianBlur, true);
    seed(_keyBlurLevelCrossfade, true);
    seed(_keyUseGlowEffect, true);
    seed(_keyUseFlowingBackground, true);
    seed(_keyAlignPosition, 0.38);

    seed(_keyAuxScope, LyricAuxScope.currentLine.name);
    if (seeded.isNotEmpty) {
      for (final entry in seeded.entries) {
        final value = entry.value;
        if (value is bool) await prefs.setBool(entry.key, value);
        if (value is double) await prefs.setDouble(entry.key, value);
        if (value is String) await prefs.setString(entry.key, value);
      }
      _loaded = false;
    }

    if (!prefs.containsKey(_keyAuxScopeMigrated)) {
      await prefs.setString(_keyAuxScope, LyricAuxScope.currentLine.name);
      await prefs.setBool(_keyAuxScopeMigrated, true);
      _loaded = false;
    }
    await load();
  }

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();

    _fontSize =
        (prefs.getDouble(_keyFontSize) ?? defaultFontSizeForCurrentPlatform)
            .clamp(
              minFontSizeForCurrentPlatform,
              maxFontSizeForCurrentPlatform,
            );
    _lineSpacing =
        (prefs.getDouble(_keyLineSpacing) ??
                defaultLineSpacingForCurrentPlatform)
            .clamp(
              minLineSpacingForCurrentPlatform,
              maxLineSpacingForCurrentPlatform,
            );
    _fontWeight =
        (prefs.getInt(_keyFontWeight) ?? defaultFontWeightForCurrentPlatform)
            .clamp(
              minFontWeightForCurrentPlatform,
              maxFontWeightForCurrentPlatform,
            );
    _useGaussianBlur = prefs.getBool(_keyUseGaussianBlur) ?? false;
    _blurLevelCrossfade = prefs.getBool(_keyBlurLevelCrossfade) ?? false;
    _blurLevelFadeMs =
        (prefs.getDouble(_keyBlurLevelFadeMs) ?? defaultBlurLevelFadeMs).clamp(
          minBlurLevelFadeMs,
          maxBlurLevelFadeMs,
        );
    _earlyLineSwitch = prefs.getBool(_keyEarlyLineSwitch) ?? false;
    _entryBlurFadeMs =
        (prefs.getDouble(_keyEntryBlurFadeMs) ?? defaultEntryBlurFadeMs).clamp(
          minEntryBlurFadeMs,
          maxEntryBlurFadeMs,
        );
    _blurIntensity =
        (prefs.getDouble(_keyBlurIntensity) ??
                defaultBlurIntensityForCurrentPlatform)
            .clamp(
              minBlurIntensityForCurrentPlatform,
              maxBlurIntensityForCurrentPlatform,
            );
    _useGlowEffect = prefs.getBool(_keyUseGlowEffect) ?? false;
    _glowIntensity =
        (prefs.getDouble(_keyGlowIntensity) ??
                defaultGlowIntensityForCurrentPlatform)
            .clamp(
              minGlowIntensityForCurrentPlatform,
              maxGlowIntensityForCurrentPlatform,
            );
    _glowCharScale = prefs.getBool(_keyGlowCharScale) ?? defaultGlowCharScale;
    _softEdgeAntiAlias =
        prefs.getBool(_keySoftEdgeAntiAlias) ?? defaultSoftEdgeAntiAlias;
    _useFlowingBackground = prefs.getBool(_keyUseFlowingBackground) ?? false;
    _useDuetLayout = prefs.getBool(_keyUseDuetLayout) ?? false;
    _lyricPosition = lyricPositionFromName(prefs.getString(_keyLyricPosition));
    _lineBalance = prefs.getBool(_keyLineBalance) ?? false;
    _showTranslation = prefs.getBool(_keyShowTranslation) ?? true;
    _displayMode = _displayModeFromName(prefs.getString(_keyDisplayMode));
    _auxScope = auxScopeFromName(prefs.getString(_keyAuxScope));
    _fontSource = _fontSourceFromName(prefs.getString(_keyFontSource));
    _customFontPath = prefs.getString(_keyCustomFontPath);
    final colorValue = prefs.getInt(_keyCustomTextColor);
    _customTextColor = colorValue == null ? null : ui.Color(colorValue);
    _ecoMode = prefs.getBool(_keyEcoMode) ?? _defaultEcoMode();
    _useDynamicLyricColor = prefs.getBool(_keyUseDynamicLyricColor) ?? false;
    _dynamicColorMixRatio =
        (prefs.getDouble(_keyDynamicColorMixRatio) ??
                defaultDynamicColorMixRatioForCurrentPlatform)
            .clamp(
              minDynamicColorMixRatioForCurrentPlatform,
              maxDynamicColorMixRatioForCurrentPlatform,
            );
    _useAboveLinesPlayedColor =
        prefs.getBool(_keyAboveLinesPlayedColor) ??
        defaultUseAboveLinesPlayedColor;
    _glowThresholdFactor =
        (prefs.getDouble(_keyGlowThresholdFactor) ??
                defaultGlowThresholdFactorForCurrentPlatform)
            .clamp(
              minGlowThresholdFactorForCurrentPlatform,
              maxGlowThresholdFactorForCurrentPlatform,
            );
    _glowThresholdMode = _glowThresholdModeFromName(
      prefs.getString(_keyGlowThresholdMode),
    );
    _glowFixedThresholdMs =
        (prefs.getDouble(_keyGlowFixedThresholdMs) ??
                defaultGlowFixedThresholdMsForCurrentPlatform)
            .clamp(
              minGlowFixedThresholdMsForCurrentPlatform,
              maxGlowFixedThresholdMsForCurrentPlatform,
            );
    _inactiveScale =
        (prefs.getDouble(_keyInactiveScale) ??
                defaultInactiveScaleForCurrentPlatform)
            .clamp(
              minInactiveScaleForCurrentPlatform,
              maxInactiveScaleForCurrentPlatform,
            );
    _alignPosition =
        (prefs.getDouble(_keyAlignPosition) ??
                defaultAlignPositionForCurrentPlatform)
            .clamp(
              minAlignPositionForCurrentPlatform,
              maxAlignPositionForCurrentPlatform,
            );
    _cascadeMaxDelayMs =
        (prefs.getDouble(_keyCascadeMaxDelayMs) ??
                defaultCascadeMaxDelayMsForCurrentPlatform)
            .clamp(
              minCascadeMaxDelayMsForCurrentPlatform,
              maxCascadeMaxDelayMsForCurrentPlatform,
            );
    _cascadeBaseStepMs =
        (prefs.getDouble(_keyCascadeBaseStepMs) ??
                defaultCascadeBaseStepMsForCurrentPlatform)
            .clamp(
              minCascadeBaseStepMsForCurrentPlatform,
              maxCascadeBaseStepMsForCurrentPlatform,
            );
    _cascadeDecayX =
        (prefs.getDouble(_keyCascadeDecayX) ??
                defaultCascadeDecayXForCurrentPlatform)
            .clamp(
              minCascadeDecayXForCurrentPlatform,
              maxCascadeDecayXForCurrentPlatform,
            );
    _preStartBiasMs =
        (prefs.getDouble(_keyPreStartBiasMs) ?? defaultPreStartBiasMs).clamp(
          minPreStartBiasMs,
          maxPreStartBiasMs,
        );
    _liftHeightPx =
        (prefs.getDouble(_keyLiftHeightPx) ??
                defaultLiftHeightPxForCurrentPlatform)
            .clamp(
              minLiftHeightPxForCurrentPlatform,
              maxLiftHeightPxForCurrentPlatform,
            );
    _staggerFromCurrentLine =
        prefs.getBool(_keyStaggerFromCurrentLine) ??
        defaultStaggerFromCurrentLine;
    _fillMode = _fillModeFromName(prefs.getString(_keyFillMode));
    _hideLyricCredits = prefs.getBool(_keyHideLyricCredits) ?? false;
    _creditPattern = prefs.getString(_keyCreditPattern) ?? '';
    _interludeDotsStartX =
        (prefs.getDouble(_keyInterludeDotsStartX) ??
                defaultInterludeDotsStartXForCurrentPlatform)
            .clamp(
              minInterludeDotsStartXForCurrentPlatform,
              maxInterludeDotsStartXForCurrentPlatform,
            );
    _interludeDotRadius =
        (prefs.getDouble(_keyInterludeDotRadius) ??
                defaultInterludeDotRadiusForCurrentPlatform)
            .clamp(
              minInterludeDotRadiusForCurrentPlatform,
              maxInterludeDotRadiusForCurrentPlatform,
            );
    _interludeDotSpacing =
        (prefs.getDouble(_keyInterludeDotSpacing) ??
                defaultInterludeDotSpacingForCurrentPlatform)
            .clamp(
              minInterludeDotSpacingForCurrentPlatform,
              maxInterludeDotSpacingForCurrentPlatform,
            );
    _playedOpacity =
        (prefs.getDouble(_keyPlayedOpacity) ??
                defaultPlayedOpacityForCurrentPlatform)
            .clamp(
              minPlayedOpacityForCurrentPlatform,
              maxPlayedOpacityForCurrentPlatform,
            );
    _unplayedOpacity =
        (prefs.getDouble(_keyUnplayedOpacity) ??
                defaultUnplayedOpacityForCurrentPlatform)
            .clamp(
              minUnplayedOpacityForCurrentPlatform,
              maxUnplayedOpacityForCurrentPlatform,
            );
    _loaded = true;
    notifyListeners();

    if (_fontSource == LyricFontSource.custom) {
      await _tryLoadCustomFont();
    }
  }

  static bool _defaultEcoMode() {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    for (final ui.Display display in ui.PlatformDispatcher.instance.displays) {
      final double rate = display.refreshRate;
      if (rate.isFinite && rate > 90) return true;
    }
    return false;
  }

  Future<void> setFontSize(double size) async {
    final clamped = size.clamp(
      minFontSizeForCurrentPlatform,
      maxFontSizeForCurrentPlatform,
    );
    if (clamped == _fontSize) return;
    _fontSize = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFontSize, _fontSize);
  }

  Future<void> setLineSpacing(double spacing) async {
    final clamped = spacing.clamp(
      minLineSpacingForCurrentPlatform,
      maxLineSpacingForCurrentPlatform,
    );
    if (clamped == _lineSpacing) return;
    _lineSpacing = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyLineSpacing, _lineSpacing);
  }

  Future<void> setFontWeight(int value) async {
    final clamped = value.clamp(
      minFontWeightForCurrentPlatform,
      maxFontWeightForCurrentPlatform,
    );
    if (clamped == _fontWeight) return;
    _fontWeight = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyFontWeight, _fontWeight);
  }

  Future<void> setUseGaussianBlur(bool enabled) async {
    if (_useGaussianBlur == enabled) return;
    _useGaussianBlur = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyUseGaussianBlur, enabled);
  }

  Future<void> setBlurLevelCrossfade(bool enabled) async {
    if (_blurLevelCrossfade == enabled) return;
    _blurLevelCrossfade = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBlurLevelCrossfade, enabled);
  }

  Future<void> setEarlyLineSwitch(bool enabled) async {
    if (_earlyLineSwitch == enabled) return;
    _earlyLineSwitch = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEarlyLineSwitch, enabled);
  }

  Future<void> setBlurLevelFadeMs(double value) async {
    final clamped = value.clamp(minBlurLevelFadeMs, maxBlurLevelFadeMs);
    if (clamped == _blurLevelFadeMs) return;
    _blurLevelFadeMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyBlurLevelFadeMs, _blurLevelFadeMs);
  }

  Future<void> setEntryBlurFadeMs(double value) async {
    final clamped = value.clamp(minEntryBlurFadeMs, maxEntryBlurFadeMs);
    if (clamped == _entryBlurFadeMs) return;
    _entryBlurFadeMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyEntryBlurFadeMs, _entryBlurFadeMs);
  }

  Future<void> setBlurIntensity(double value) async {
    final clamped = value.clamp(
      minBlurIntensityForCurrentPlatform,
      maxBlurIntensityForCurrentPlatform,
    );
    if (clamped == _blurIntensity) return;
    _blurIntensity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyBlurIntensity, _blurIntensity);
  }

  Future<void> setUseGlowEffect(bool enabled) async {
    if (_useGlowEffect == enabled) return;
    _useGlowEffect = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyUseGlowEffect, enabled);
  }

  Future<void> setGlowIntensity(double value) async {
    final clamped = value.clamp(
      minGlowIntensityForCurrentPlatform,
      maxGlowIntensityForCurrentPlatform,
    );
    if (clamped == _glowIntensity) return;
    _glowIntensity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyGlowIntensity, _glowIntensity);
  }

  Future<void> setUseGlowCharScale(bool enabled) async {
    if (_glowCharScale == enabled) return;
    _glowCharScale = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyGlowCharScale, enabled);
  }

  Future<void> setSoftEdgeAntiAlias(bool enabled) async {
    if (_softEdgeAntiAlias == enabled) return;
    _softEdgeAntiAlias = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySoftEdgeAntiAlias, enabled);
  }

  Future<void> setUseFlowingBackground(bool enabled) async {
    if (_useFlowingBackground == enabled) return;
    _useFlowingBackground = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyUseFlowingBackground, enabled);
  }

  Future<void> setUseDuetLayout(bool enabled) async {
    if (_useDuetLayout == enabled) return;
    _useDuetLayout = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyUseDuetLayout, enabled);
  }

  Future<void> setLyricPosition(LyricPosition position) async {
    if (_lyricPosition == position) return;
    _lyricPosition = position;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLyricPosition, position.name);
  }

  Future<void> setLineBalance(bool enabled) async {
    if (_lineBalance == enabled) return;
    _lineBalance = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyLineBalance, enabled);
  }

  Future<void> setEcoMode(bool enabled) async {
    if (_ecoMode == enabled) return;
    _ecoMode = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEcoMode, enabled);
  }

  Future<void> setUseDynamicLyricColor(bool enabled) async {
    if (_useDynamicLyricColor == enabled) return;
    _useDynamicLyricColor = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyUseDynamicLyricColor, enabled);
  }

  Future<void> setDynamicColorMixRatio(double ratio) async {
    final clamped = ratio.clamp(
      minDynamicColorMixRatioForCurrentPlatform,
      maxDynamicColorMixRatioForCurrentPlatform,
    );
    if (clamped == _dynamicColorMixRatio) return;
    _dynamicColorMixRatio = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyDynamicColorMixRatio, _dynamicColorMixRatio);
  }

  Future<void> setUseAboveLinesPlayedColor(bool enabled) async {
    if (_useAboveLinesPlayedColor == enabled) return;
    _useAboveLinesPlayedColor = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAboveLinesPlayedColor, enabled);
  }

  Future<void> setGlowThresholdFactor(double value) async {
    final clamped = value.clamp(
      minGlowThresholdFactorForCurrentPlatform,
      maxGlowThresholdFactorForCurrentPlatform,
    );
    if (clamped == _glowThresholdFactor) return;
    _glowThresholdFactor = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyGlowThresholdFactor, _glowThresholdFactor);
  }

  Future<void> setGlowThresholdMode(GlowThresholdMode mode) async {
    if (_glowThresholdMode == mode) return;
    _glowThresholdMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyGlowThresholdMode, mode.name);
  }

  Future<void> setGlowFixedThresholdMs(double value) async {
    final clamped = value.clamp(
      minGlowFixedThresholdMsForCurrentPlatform,
      maxGlowFixedThresholdMsForCurrentPlatform,
    );
    if (clamped == _glowFixedThresholdMs) return;
    _glowFixedThresholdMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyGlowFixedThresholdMs, _glowFixedThresholdMs);
  }

  Future<void> setInactiveScale(double value) async {
    final clamped = value.clamp(
      minInactiveScaleForCurrentPlatform,
      maxInactiveScaleForCurrentPlatform,
    );
    if (clamped == _inactiveScale) return;
    _inactiveScale = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyInactiveScale, _inactiveScale);
  }

  Future<void> setAlignPosition(double value) async {
    final clamped = value.clamp(
      minAlignPositionForCurrentPlatform,
      maxAlignPositionForCurrentPlatform,
    );
    if (clamped == _alignPosition) return;
    _alignPosition = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyAlignPosition, _alignPosition);
  }

  Future<void> setCascadeMaxDelayMs(double value) async {
    final clamped = value.clamp(
      minCascadeMaxDelayMsForCurrentPlatform,
      maxCascadeMaxDelayMsForCurrentPlatform,
    );
    if (clamped == _cascadeMaxDelayMs) return;
    _cascadeMaxDelayMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyCascadeMaxDelayMs, _cascadeMaxDelayMs);
  }

  Future<void> setCascadeBaseStepMs(double value) async {
    final clamped = value.clamp(
      minCascadeBaseStepMsForCurrentPlatform,
      maxCascadeBaseStepMsForCurrentPlatform,
    );
    if (clamped == _cascadeBaseStepMs) return;
    _cascadeBaseStepMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyCascadeBaseStepMs, _cascadeBaseStepMs);
  }

  Future<void> setCascadeDecayX(double value) async {
    final clamped = value.clamp(
      minCascadeDecayXForCurrentPlatform,
      maxCascadeDecayXForCurrentPlatform,
    );
    if (clamped == _cascadeDecayX) return;
    _cascadeDecayX = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyCascadeDecayX, _cascadeDecayX);
  }

  Future<void> setPreStartBiasMs(double value) async {
    final clamped = value.clamp(minPreStartBiasMs, maxPreStartBiasMs);
    if (clamped == _preStartBiasMs) return;
    _preStartBiasMs = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyPreStartBiasMs, _preStartBiasMs);
  }

  Future<void> setLiftHeightPx(double value) async {
    final clamped = value.clamp(
      minLiftHeightPxForCurrentPlatform,
      maxLiftHeightPxForCurrentPlatform,
    );
    if (clamped == _liftHeightPx) return;
    _liftHeightPx = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyLiftHeightPx, _liftHeightPx);
  }

  Future<void> setPlayedOpacity(double value) async {
    final clamped = value.clamp(
      minPlayedOpacityForCurrentPlatform,
      maxPlayedOpacityForCurrentPlatform,
    );
    if (clamped == _playedOpacity) return;
    _playedOpacity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyPlayedOpacity, _playedOpacity);
  }

  Future<void> setUnplayedOpacity(double value) async {
    final clamped = value.clamp(
      minUnplayedOpacityForCurrentPlatform,
      maxUnplayedOpacityForCurrentPlatform,
    );
    if (clamped == _unplayedOpacity) return;
    _unplayedOpacity = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyUnplayedOpacity, _unplayedOpacity);
  }

  Future<void> setStaggerFromCurrentLine(bool enabled) async {
    if (_staggerFromCurrentLine == enabled) return;
    _staggerFromCurrentLine = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyStaggerFromCurrentLine, enabled);
  }

  Future<void> setFillMode(LyricFillMode mode) async {
    if (_fillMode == mode) return;
    _fillMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyFillMode, mode.name);
  }

  Future<void> setShowTranslation(bool enabled) async {
    if (_showTranslation == enabled) return;
    _showTranslation = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowTranslation, enabled);
  }

  Future<void> setDisplayMode(LyricDisplayMode mode) async {
    if (_displayMode == mode) return;
    _displayMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDisplayMode, mode.name);
  }

  Future<void> setAuxScope(LyricAuxScope scope) async {
    if (_auxScope == scope) return;
    _auxScope = scope;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyAuxScope, scope.name);
  }

  Future<void> setHideLyricCredits(bool enabled) async {
    if (_hideLyricCredits == enabled) return;
    _hideLyricCredits = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHideLyricCredits, enabled);
  }

  Future<void> setCreditPattern(String pattern) async {
    final trimmed = pattern.trim();
    if (_creditPattern == trimmed) return;
    _creditPattern = trimmed;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (trimmed.isEmpty) {
      await prefs.remove(_keyCreditPattern);
    } else {
      await prefs.setString(_keyCreditPattern, trimmed);
    }
  }

  Future<void> setInterludeDotsStartX(double value) async {
    final clamped = value.clamp(
      minInterludeDotsStartXForCurrentPlatform,
      maxInterludeDotsStartXForCurrentPlatform,
    );
    if (clamped == _interludeDotsStartX) return;
    _interludeDotsStartX = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyInterludeDotsStartX, _interludeDotsStartX);
  }

  Future<void> setInterludeDotRadius(double value) async {
    final clamped = value.clamp(
      minInterludeDotRadiusForCurrentPlatform,
      maxInterludeDotRadiusForCurrentPlatform,
    );
    if (clamped == _interludeDotRadius) return;
    _interludeDotRadius = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyInterludeDotRadius, _interludeDotRadius);
  }

  Future<void> setInterludeDotSpacing(double value) async {
    final clamped = value.clamp(
      minInterludeDotSpacingForCurrentPlatform,
      maxInterludeDotSpacingForCurrentPlatform,
    );
    if (clamped == _interludeDotSpacing) return;
    _interludeDotSpacing = clamped;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyInterludeDotSpacing, _interludeDotSpacing);
  }

  static const List<String> _animationNumValueKeys = <String>[
    'inactiveScale',
    'alignPosition',
    'liftHeightPx',
    'interludeDotsStartX',
    'interludeDotRadius',
    'interludeDotSpacing',
    'cascadeMaxDelayMs',
    'cascadeBaseStepMs',
    'cascadeDecayX',
    'preStartBiasMs',
    'dynamicColorMixRatio',
    'blurIntensity',
    'glowIntensity',
    'glowThresholdFactor',
    'glowFixedThresholdMs',
    'playedOpacity',
    'unplayedOpacity',
  ];

  static const Map<String, Set<String>> _animationEnumValueKeys =
      <String, Set<String>>{
        'glowThresholdMode': <String>{'adaptive', 'fixed'},
        'fillMode': <String>{'classic', 'sweep'},
      };

  static const List<String> animationValueKeys = <String>[
    ..._animationNumValueKeys,
    'staggerFromCurrentLine',
    ...<String>['glowThresholdMode', 'fillMode'],
  ];

  static Map<String, Object?> sanitizeAnimationValues(Object? raw) {
    if (raw is! Map) return <String, Object?>{};
    final result = <String, Object?>{};
    for (final key in _animationNumValueKeys) {
      final value = raw[key];
      if (value is num) result[key] = value.toDouble();
    }
    final stagger = raw['staggerFromCurrentLine'];
    if (stagger is bool) result['staggerFromCurrentLine'] = stagger;
    for (final entry in _animationEnumValueKeys.entries) {
      final value = raw[entry.key];
      if (value is String && entry.value.contains(value)) {
        result[entry.key] = value;
      }
    }
    return result;
  }

  Map<String, Object?> exportAnimationValues() => <String, Object?>{
    'inactiveScale': _inactiveScale,
    'alignPosition': _alignPosition,
    'liftHeightPx': _liftHeightPx,
    'interludeDotsStartX': _interludeDotsStartX,
    'interludeDotRadius': _interludeDotRadius,
    'interludeDotSpacing': _interludeDotSpacing,
    'cascadeMaxDelayMs': _cascadeMaxDelayMs,
    'cascadeBaseStepMs': _cascadeBaseStepMs,
    'cascadeDecayX': _cascadeDecayX,
    'staggerFromCurrentLine': _staggerFromCurrentLine,
    'preStartBiasMs': _preStartBiasMs,
    'dynamicColorMixRatio': _dynamicColorMixRatio,
    'blurIntensity': _blurIntensity,
    'glowIntensity': _glowIntensity,
    'glowThresholdMode': _glowThresholdMode.name,
    'glowThresholdFactor': _glowThresholdFactor,
    'glowFixedThresholdMs': _glowFixedThresholdMs,
    'fillMode': _fillMode.name,
    'playedOpacity': _playedOpacity,
    'unplayedOpacity': _unplayedOpacity,
  };

  Future<void> applyAnimationValues(Map<String, Object?> rawValues) async {
    final values = sanitizeAnimationValues(rawValues);
    if (values.isEmpty) return;

    final inactiveScale = values['inactiveScale'];
    if (inactiveScale is double) await setInactiveScale(inactiveScale);
    final alignPosition = values['alignPosition'];
    if (alignPosition is double) await setAlignPosition(alignPosition);
    final liftHeightPx = values['liftHeightPx'];
    if (liftHeightPx is double) await setLiftHeightPx(liftHeightPx);
    final interludeDotsStartX = values['interludeDotsStartX'];
    if (interludeDotsStartX is double) {
      await setInterludeDotsStartX(interludeDotsStartX);
    }
    final interludeDotRadius = values['interludeDotRadius'];
    if (interludeDotRadius is double) {
      await setInterludeDotRadius(interludeDotRadius);
    }
    final interludeDotSpacing = values['interludeDotSpacing'];
    if (interludeDotSpacing is double) {
      await setInterludeDotSpacing(interludeDotSpacing);
    }
    final cascadeMaxDelayMs = values['cascadeMaxDelayMs'];
    if (cascadeMaxDelayMs is double) {
      await setCascadeMaxDelayMs(cascadeMaxDelayMs);
    }
    final cascadeBaseStepMs = values['cascadeBaseStepMs'];
    if (cascadeBaseStepMs is double) {
      await setCascadeBaseStepMs(cascadeBaseStepMs);
    }
    final cascadeDecayX = values['cascadeDecayX'];
    if (cascadeDecayX is double) await setCascadeDecayX(cascadeDecayX);
    final staggerFromCurrentLine = values['staggerFromCurrentLine'];
    if (staggerFromCurrentLine is bool) {
      await setStaggerFromCurrentLine(staggerFromCurrentLine);
    }
    final preStartBiasMs = values['preStartBiasMs'];
    if (preStartBiasMs is double) await setPreStartBiasMs(preStartBiasMs);
    final dynamicColorMixRatio = values['dynamicColorMixRatio'];
    if (dynamicColorMixRatio is double) {
      await setDynamicColorMixRatio(dynamicColorMixRatio);
    }
    final blurIntensity = values['blurIntensity'];
    if (blurIntensity is double) await setBlurIntensity(blurIntensity);
    final glowIntensity = values['glowIntensity'];
    if (glowIntensity is double) await setGlowIntensity(glowIntensity);
    final glowThresholdMode = values['glowThresholdMode'];
    if (glowThresholdMode is String) {
      await setGlowThresholdMode(
        glowThresholdMode == 'adaptive'
            ? GlowThresholdMode.adaptive
            : GlowThresholdMode.fixed,
      );
    }
    final glowThresholdFactor = values['glowThresholdFactor'];
    if (glowThresholdFactor is double) {
      await setGlowThresholdFactor(glowThresholdFactor);
    }
    final glowFixedThresholdMs = values['glowFixedThresholdMs'];
    if (glowFixedThresholdMs is double) {
      await setGlowFixedThresholdMs(glowFixedThresholdMs);
    }
    final fillMode = values['fillMode'];
    if (fillMode is String) {
      await setFillMode(
        fillMode == 'classic' ? LyricFillMode.classic : LyricFillMode.sweep,
      );
    }
    final playedOpacity = values['playedOpacity'];
    if (playedOpacity is double) await setPlayedOpacity(playedOpacity);
    final unplayedOpacity = values['unplayedOpacity'];
    if (unplayedOpacity is double) await setUnplayedOpacity(unplayedOpacity);
  }

  Future<void> setFontSource(LyricFontSource source) async {
    if (_fontSource == source) return;
    _fontSource = source;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyFontSource, source.name);
  }

  Future<void> setCustomFontPath(String? path) async {
    if (_customFontPath == path) return;
    _customFontPath = path;
    final prefs = await SharedPreferences.getInstance();
    if (path != null) {
      await prefs.setString(_keyCustomFontPath, path);
      await _tryLoadCustomFont();
    } else {
      await prefs.remove(_keyCustomFontPath);
      _loadedCustomFontFamily = null;
      notifyListeners();
    }
  }

  Future<void> setCustomTextColor(ui.Color? color) async {
    if (_customTextColor?.toARGB32() == color?.toARGB32()) return;
    _customTextColor = color;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (color == null) {
      await prefs.remove(_keyCustomTextColor);
    } else {
      await prefs.setInt(_keyCustomTextColor, color.toARGB32());
    }
  }

  int _fontLoadCounter = 0;
  Future<void> _tryLoadCustomFont() async {
    final path = _customFontPath;
    if (path == null || path.isEmpty) {
      _loadedCustomFontFamily = null;
      return;
    }
    final file = File(path);
    if (!file.existsSync()) {
      debugPrint('[LyricPreferences] 字体文件不存在: $path');
      _loadedCustomFontFamily = null;
      return;
    }
    try {
      final bytes = await file.readAsBytes();

      _fontLoadCounter++;
      final familyName = '$lyricCustomFontFamily#$_fontLoadCounter';
      final loader = FontLoader(familyName);
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedCustomFontFamily = familyName;
      notifyListeners();
    } catch (e) {
      debugPrint('[LyricPreferences] 字体加载失败: $e');
      _loadedCustomFontFamily = null;
      notifyListeners();
    }
  }

  static LyricFontSource _fontSourceFromName(String? name) {
    switch (name) {
      case 'custom':
        return LyricFontSource.custom;
      default:
        return LyricFontSource.system;
    }
  }

  static LyricDisplayMode _displayModeFromName(String? name) {
    return name == 'roma'
        ? LyricDisplayMode.roma
        : LyricDisplayMode.translation;
  }

  static LyricFillMode _fillModeFromName(String? name) {
    return name == 'classic' ? LyricFillMode.classic : LyricFillMode.sweep;
  }

  static GlowThresholdMode _glowThresholdModeFromName(String? name) {
    return name == 'adaptive'
        ? GlowThresholdMode.adaptive
        : GlowThresholdMode.fixed;
  }

  Future<void> reset() async {
    _fontSize = defaultFontSizeForCurrentPlatform;
    _lineSpacing = defaultLineSpacingForCurrentPlatform;
    _fontWeight = defaultFontWeightForCurrentPlatform;
    _useGaussianBlur = false;
    _blurIntensity = defaultBlurIntensity;
    _blurLevelCrossfade = false;
    _blurLevelFadeMs = defaultBlurLevelFadeMs;
    _earlyLineSwitch = false;
    _entryBlurFadeMs = defaultEntryBlurFadeMs;
    _useGlowEffect = false;
    _useFlowingBackground = false;
    _useDuetLayout = false;
    _lyricPosition = LyricPosition.left;
    _lineBalance = false;
    _showTranslation = true;
    _displayMode = LyricDisplayMode.translation;
    _fontSource = LyricFontSource.system;
    _customFontPath = null;
    _customTextColor = null;
    _loadedCustomFontFamily = null;
    _ecoMode = false;
    _useDynamicLyricColor = false;
    _dynamicColorMixRatio = defaultDynamicColorMixRatioForCurrentPlatform;
    _useAboveLinesPlayedColor = defaultUseAboveLinesPlayedColor;
    _glowThresholdFactor = defaultGlowThresholdFactorForCurrentPlatform;
    _glowThresholdMode = GlowThresholdMode.fixed;
    _glowFixedThresholdMs = defaultGlowFixedThresholdMsForCurrentPlatform;
    _glowIntensity = defaultGlowIntensityForCurrentPlatform;
    _glowCharScale = defaultGlowCharScale;
    _softEdgeAntiAlias = defaultSoftEdgeAntiAlias;
    _inactiveScale = defaultInactiveScaleForCurrentPlatform;
    _alignPosition = defaultAlignPositionForCurrentPlatform;
    _cascadeMaxDelayMs = defaultCascadeMaxDelayMsForCurrentPlatform;
    _cascadeBaseStepMs = defaultCascadeBaseStepMsForCurrentPlatform;
    _cascadeDecayX = defaultCascadeDecayXForCurrentPlatform;
    _preStartBiasMs = defaultPreStartBiasMs;
    _liftHeightPx = defaultLiftHeightPxForCurrentPlatform;
    _staggerFromCurrentLine = defaultStaggerFromCurrentLine;
    _fillMode = LyricFillMode.sweep;
    _hideLyricCredits = false;
    _creditPattern = '';
    _interludeDotsStartX = defaultInterludeDotsStartXForCurrentPlatform;
    _interludeDotRadius = defaultInterludeDotRadiusForCurrentPlatform;
    _interludeDotSpacing = defaultInterludeDotSpacingForCurrentPlatform;
    _playedOpacity = defaultPlayedOpacityForCurrentPlatform;
    _unplayedOpacity = defaultUnplayedOpacityForCurrentPlatform;
    _auxScope = LyricAuxScope.currentLine;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyFontSize, _fontSize);
    await prefs.setDouble(_keyLineSpacing, _lineSpacing);
    await prefs.setInt(_keyFontWeight, _fontWeight);
    await prefs.setBool(_keyUseGaussianBlur, _useGaussianBlur);
    await prefs.remove(_keyBlurIntensity);
    await prefs.remove(_keyBlurLevelCrossfade);
    await prefs.remove(_keyBlurLevelFadeMs);
    await prefs.remove(_keyEarlyLineSwitch);
    await prefs.setBool(_keyUseGlowEffect, _useGlowEffect);
    await prefs.setBool(_keyUseFlowingBackground, _useFlowingBackground);
    await prefs.setBool(_keyUseDuetLayout, _useDuetLayout);
    await prefs.remove(_keyLyricPosition);
    await prefs.setBool(_keyLineBalance, _lineBalance);
    await prefs.setBool(_keyShowTranslation, _showTranslation);
    await prefs.setString(_keyDisplayMode, _displayMode.name);
    await prefs.remove(_keyEcoMode);
    await prefs.remove(_keyUseDynamicLyricColor);
    await prefs.remove(_keyDynamicColorMixRatio);
    await prefs.remove(_keyAboveLinesPlayedColor);
    await prefs.remove(_keyGlowThresholdFactor);
    await prefs.remove(_keyGlowThresholdMode);
    await prefs.remove(_keyGlowFixedThresholdMs);
    await prefs.remove(_keyGlowIntensity);
    await prefs.remove(_keyGlowCharScale);
    await prefs.remove(_keySoftEdgeAntiAlias);
    await prefs.remove(_keyInactiveScale);
    await prefs.remove(_keyAlignPosition);
    await prefs.remove(_keyCascadeMaxDelayMs);
    await prefs.remove(_keyCascadeBaseStepMs);
    await prefs.remove(_keyCascadeDecayX);
    await prefs.remove(_keyPreStartBiasMs);
    await prefs.remove(_keyLiftHeightPx);
    await prefs.remove(_keyStaggerFromCurrentLine);
    await prefs.remove(_keyFillMode);
    await prefs.remove(_keyHideLyricCredits);
    await prefs.remove(_keyCreditPattern);
    await prefs.remove(_keyInterludeDotsStartX);
    await prefs.remove(_keyInterludeDotRadius);
    await prefs.remove(_keyInterludeDotSpacing);
    await prefs.remove(_keyPlayedOpacity);
    await prefs.remove(_keyUnplayedOpacity);
    await prefs.remove(_keyAuxScope);
    await prefs.remove(_keyFontSource);
    await prefs.remove(_keyCustomFontPath);
    await prefs.remove(_keyCustomTextColor);
  }
}
