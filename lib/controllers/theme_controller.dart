import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/home_identify_icon.dart';
import '../models/startup_page.dart';
import '../services/device_info_service.dart';
import '../ui/adaptive_layout.dart';
import '../ui/background_crop.dart';
import '../ui/form_factor.dart';

const int backgroundImageDecodeCapDesktop = 1920;

const int backgroundImageDecodeCapMobile = 1440;

const int backgroundPreviewDecodeCap = 800;

int get backgroundImageDecodeCap => isDesktopFormFactor
    ? backgroundImageDecodeCapDesktop
    : backgroundImageDecodeCapMobile;

ImageProvider buildBackgroundImageProvider(String path, {int? cap}) {
  final size = cap ?? backgroundImageDecodeCap;
  return ResizeImage(
    FileImage(File(path)),
    width: size,
    height: size,
    policy: ResizeImagePolicy.fit,
  );
}

class BackgroundImageException implements Exception {
  BackgroundImageException(this.message);

  final String message;

  @override
  String toString() => message;
}

enum UiStyle {
  material('material'),
  coolQuack('cool_quack');

  const UiStyle(this.storageValue);
  final String storageValue;

  static UiStyle fromStorage(String? raw) =>
      raw == material.storageValue ? material : coolQuack;
}

class ThemeController extends ChangeNotifier {
  ThemeController() {
    _instance = this;
  }

  static ThemeController? _instance;
  static ThemeController get instance => _instance ??= ThemeController();

  static const _seedColorKey = 'theme.seed_color';
  static const _uiStyleKey = 'theme.ui_style';
  static const _useSystemFontKey = 'theme.use_system_font';

  static const _appFontKey = 'theme.app_font';
  static const _uiStyleBeforeSeedKey = 'theme.ui_style_before_seed';
  static const _uiStyleBeforeModeKey = 'theme.ui_style_before_mode';
  static const _uiStyleBeforeGoogleKey = 'theme.ui_style_before_google';
  static const _bgEnabledKey = 'theme.bg_enabled';
  static const _bgImagePathKey = 'theme.bg_image_path';
  static const _bgOpacityKey = 'theme.bg_opacity';
  static const _bgCropKey = 'theme.bg_crop';
  static const _landscapeEnabledKey = 'theme.landscape_enabled';
  static const _homeIdentifyIconKey = 'theme.home_identify_icon';
  static const _startupPageKey = 'theme.startup_page';
  static const _startupPageExplicitKey = 'theme.startup_page_explicit';

  static const _startupPageMaterialKey = 'theme.startup_page_material';
  static const _startupPageMaterialExplicitKey =
      'theme.startup_page_material_explicit';
  static const _startupPageCoolQuackKey = 'theme.startup_page_cool_quack';
  static const _startupPageCoolQuackExplicitKey =
      'theme.startup_page_cool_quack_explicit';

  static const _libraryCloudInQuickGridKey =
      'theme.library_cloud_in_quick_grid';

  static const _carModeEnabledKey = 'theme.car_mode_enabled';

  static const _carModeAutoKey = 'theme.car_mode_auto_resolved';
  static const _fontScaleKey = 'theme.font_scale';
  static const _themeModeKey = 'theme.mode';

  static const _glassEnabledKey = 'theme.liquid_glass_enabled';

  static const _showHotSearchKey = 'theme.show_hot_search';
  static const _legacySettingsGroupingKey = 'theme.legacy_settings_grouping';
  static const _carDisplayScaleKey = 'theme.car_display_scale';
  static const _carMarginTopKey = 'theme.car_margin_top';
  static const _carMarginBottomKey = 'theme.car_margin_bottom';

  static const fontScaleOptions = [1.0, 1.1, 1.2, 1.3];

  static const double carModeFontScaleFactor = 1.12;

  static const carDisplayScaleOptions = [0.8, 0.9, 1.0, 1.15, 1.3];

  static const double carMarginMax = 100;

  static const presetColors = <_PresetColor>[
    _PresetColor(name: '蓝', color: Color(0xFF6399FC)),
    _PresetColor(name: '红', color: Color(0xFFFF1744)),
    _PresetColor(name: '绿', color: Color(0xFF00C853)),
    _PresetColor(name: '紫', color: Color(0xFF7C4DFF)),
    _PresetColor(name: '橙', color: Color(0xFFFF9100)),
    _PresetColor(name: '粉', color: Color(0xFFFF4081)),
    _PresetColor(name: '青', color: Color(0xFF00E5FF)),
    _PresetColor(name: '黄', color: Color(0xFFFFD600)),
    _PresetColor(name: '灰', color: Color(0xFF546E7A)),
  ];

  static const defaultSeedColor = Color(0xFF6399FC);

  static const _legacyDefaultSeedColor = Color(0xFF1478FF);
  static const _legacyPresetBlue = Color(0xFF0066FF);

  Color _seedColor = defaultSeedColor;
  ThemeMode _themeMode = ThemeMode.system;
  bool _glassEnabled = true;
  bool _showHotSearch = false;
  bool _legacySettingsGrouping = false;

  UiStyle _uiStyle = UiStyle.material;
  String _appFont = 'sourceHan';
  Color? _seedBeforeCoolQuack;
  ThemeMode? _modeBeforeCoolQuack;
  bool? _googleBeforeCoolQuack;
  static const _googlePaletteKey = 'google_palette';

  bool _backgroundEnabled = false;

  bool _googlePalette = true;
  bool get googlePalette => _googlePalette;

  Future<void> setGooglePalette(bool value) async {
    if (_googlePalette == value) return;
    _googlePalette = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_googlePaletteKey, value);
    } catch (_) {}
    notifyListeners();
  }

  String? _backgroundImagePath;
  double _backgroundOpacity = 0.35;
  BackgroundCrop _backgroundCrop = BackgroundCrop.center;
  bool _landscapeEnabled = false;

  HomeIdentifyIconStyle _homeIdentifyIconStyle = HomeIdentifyIconStyle.waveform;

  StartupPage _startupPage = StartupPage.favorite;
  bool _startupPageExplicit = false;

  bool _libraryCloudInQuickGrid = false;

  bool? _carModeExplicit;

  bool? _carModeAutoResolved;
  double _fontScale = 1.0;
  double _carDisplayScale = 1.0;
  double _carMarginTop = 0;
  double _carMarginBottom = 0;

  bool _isAutomotiveDevice = false;

  bool _automotiveDetectionPending = false;

  bool _recheckInFlight = false;

  DeviceInfoService? _deviceInfo;

  bool? _lastAppliedIsTablet;
  bool? _lastAppliedLandscapeEnabled;
  bool? _lastAppliedCarModeEnabled;

  Color get seedColor => _seedColor;
  UiStyle get uiStyle => _uiStyle;

  bool get useSystemFont => _appFont == 'system';

  String get appFont => _appFont;

  static const appFontOptions = <(String, String, String)>[
    ('sourceHan', 'Poppins', '拉丁与数字，中文思源黑体'),
    ('hanyi', '汉仪文黑 85W', '原神字体，双字重'),
    ('system', '系统字体', '跟随系统'),
  ];
  bool get isCoolQuack => _uiStyle == UiStyle.coolQuack;

  ThemeMode get themeMode => _themeMode;

  bool get glassEnabled => _glassEnabled;

  bool get showHotSearch => _showHotSearch;

  bool get legacySettingsGrouping => _legacySettingsGrouping;

  String get themeModeLabel => switch (_themeMode) {
    ThemeMode.system => '跟随系统',
    ThemeMode.light => '浅色模式',
    ThemeMode.dark => '深色模式',
  };

  bool get backgroundEnabled => _backgroundEnabled;
  String? get backgroundImagePath => _backgroundImagePath;
  double get backgroundOpacity => _backgroundOpacity;

  BackgroundCrop get backgroundCrop => _backgroundCrop;

  bool get landscapeEnabled => _landscapeEnabled;

  HomeIdentifyIconStyle get homeIdentifyIconStyle => _homeIdentifyIconStyle;

  StartupPage get startupPage => _startupPage;

  bool get libraryCloudInQuickGrid => _libraryCloudInQuickGrid;

  bool get carModeEnabled => _rawCarModeEnabled && !isDesktopFormFactor;

  bool get _rawCarModeEnabled =>
      _carModeExplicit ?? _carModeAutoResolved ?? false;

  bool get hasExplicitCarModeChoice => _carModeExplicit != null;

  bool? get resolvedCarMode => _carModeAutoResolved;

  bool get automotiveDetectionPending => _automotiveDetectionPending;

  double get fontScale => _fontScale;
  bool get isAutomotiveDevice => _isAutomotiveDevice;

  double get carDisplayScale => isDesktopFormFactor ? 1.0 : _carDisplayScale;

  double get carMarginTop => isDesktopFormFactor ? 0 : _carMarginTop;

  double get carMarginBottom => isDesktopFormFactor ? 0 : _carMarginBottom;

  bool get hasCustomCarDisplay =>
      carDisplayScale != 1.0 || carMarginTop != 0 || carMarginBottom != 0;

  bool get hasCustomSeedColor => _seedColor != defaultSeedColor;

  Future<void> detectAutomotive(DeviceInfoService deviceInfo) async {
    _deviceInfo = deviceInfo;
    final result = await deviceInfo.isAutomotive();
    _applyAutomotiveResult(result);
  }

  void _applyAutomotiveResult(bool? result) {
    if (result == null) {
      _automotiveDetectionPending = true;
      return;
    }
    _automotiveDetectionPending = false;
    _isAutomotiveDevice = result;

    if (_carModeExplicit == null) {
      _carModeAutoResolved = result;
    }
  }

  Future<void> recheckAutomotiveIfPending({
    int attempts = 6,
    Duration delay = const Duration(milliseconds: 400),
    List<Duration>? delays,
  }) async {
    if (!_automotiveDetectionPending || _recheckInFlight) return;
    final info = _deviceInfo;
    if (info == null) return;

    final schedule =
        delays ??
        <Duration>[
          Duration.zero,
          for (var i = 1; i < attempts; i++) delay * (1 << (i - 1)),
        ];
    _recheckInFlight = true;
    try {
      for (var i = 0; i < schedule.length; i++) {
        if (!_automotiveDetectionPending) return;
        if (schedule[i] > Duration.zero) {
          await Future<void>.delayed(schedule[i]);
          if (!_automotiveDetectionPending) return;
        }
        final result = await info.isAutomotive();
        if (result == null) continue;

        final beforeAutomotive = _isAutomotiveDevice;
        final beforeMode = _rawCarModeEnabled;
        _applyAutomotiveResult(result);
        await _persistAutoCarMode(result);
        final changed =
            beforeAutomotive != _isAutomotiveDevice ||
            beforeMode != _rawCarModeEnabled;
        debugPrint(
          '[CAR] 车机检测补判成功: automotive=$result '
          'carMode=$carModeEnabled explicit=$_carModeExplicit changed=$changed',
        );
        if (changed) {
          applyOrientations(AdaptiveLayout.isTabletByPlatform());
          notifyListeners();
        }
        return;
      }
      debugPrint('[CAR] 车机检测补判失败：通道始终未就绪，本次按非车机处理');
    } finally {
      _recheckInFlight = false;
    }
  }

  Future<void> _persistAutoCarMode(bool automotive) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_carModeAutoKey, automotive);
    } catch (_) {}
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final colorValue = prefs.getInt(_seedColorKey);
    if (colorValue != null) {
      final stored = Color(colorValue);
      _seedColor =
          (stored == _legacyDefaultSeedColor || stored == _legacyPresetBlue)
          ? defaultSeedColor
          : stored;
    }
    _backgroundEnabled = prefs.getBool(_bgEnabledKey) ?? false;
    _googlePalette = prefs.getBool(_googlePaletteKey) ?? true;
    final storedBgPath = prefs.getString(_bgImagePathKey);
    if (storedBgPath == null) {
      _backgroundImagePath = null;
    } else if (await File(storedBgPath).exists()) {
      _backgroundImagePath = storedBgPath;
    } else {
      _backgroundImagePath = null;
      _backgroundEnabled = false;
      _backgroundCrop = BackgroundCrop.center;
      try {
        await prefs.remove(_bgImagePathKey);
        await prefs.setBool(_bgEnabledKey, false);
        await prefs.remove(_bgCropKey);
      } catch (_) {}
    }

    try {
      _backgroundCrop = _decodeBackgroundCrop(prefs.getString(_bgCropKey));
    } catch (_) {
      _backgroundCrop = BackgroundCrop.center;
    }
    _landscapeEnabled = prefs.getBool(_landscapeEnabledKey) ?? false;
    try {
      _homeIdentifyIconStyle = HomeIdentifyIconStyle.fromStorageValue(
        prefs.getString(_homeIdentifyIconKey),
      );
    } catch (_) {
      _homeIdentifyIconStyle = HomeIdentifyIconStyle.waveform;
    }

    final loadedUiStyle = UiStyle.fromStorage(prefs.getString(_uiStyleKey));
    final startupFallback = _startupFallbackFor(loadedUiStyle);
    try {
      String? rawStartup = _readStringOrNull(
        prefs,
        _startupPageKeyFor(loadedUiStyle),
      );
      bool explicit;
      if (rawStartup != null) {
        explicit = _readBoolOrFalse(
          prefs,
          _startupPageExplicitKeyFor(loadedUiStyle),
        );
      } else {
        rawStartup = _readStringOrNull(prefs, _startupPageKey);
        explicit = _readBoolOrFalse(prefs, _startupPageExplicitKey);
      }
      _startupPageExplicit = rawStartup == null ? false : explicit;
      _startupPage = rawStartup == null
          ? startupFallback
          : _normalizeStartupPage(
              loadedUiStyle,
              StartupPage.fromStorageValue(
                rawStartup,
                fallback: startupFallback,
              ),
              _startupPageExplicit,
            );

      await _persistStartupPageState(
        prefs,
        loadedUiStyle,
        _startupPage,
        _startupPageExplicit,
      );
    } catch (_) {
      _startupPage = startupFallback;
      _startupPageExplicit = false;
    }

    try {
      _libraryCloudInQuickGrid =
          prefs.getBool(_libraryCloudInQuickGridKey) ?? false;
    } catch (_) {
      _libraryCloudInQuickGrid = false;
    }

    _carModeExplicit = prefs.containsKey(_carModeEnabledKey)
        ? (prefs.getBool(_carModeEnabledKey) ?? false)
        : null;
    _carModeAutoResolved = prefs.getBool(_carModeAutoKey);
    if (!_automotiveDetectionPending) {
      final automotive = _isAutomotiveDevice;
      if (_carModeAutoResolved != automotive) {
        _carModeAutoResolved = automotive;
        try {
          await prefs.setBool(_carModeAutoKey, automotive);
        } catch (_) {}
      }
    }
    final storedFontScale = prefs.getDouble(_fontScaleKey) ?? 1.0;
    _fontScale = fontScaleOptions.contains(storedFontScale)
        ? storedFontScale
        : 1.0;

    final storedCarScale = prefs.getDouble(_carDisplayScaleKey) ?? 1.0;
    _carDisplayScale = carDisplayScaleOptions.contains(storedCarScale)
        ? storedCarScale
        : 1.0;
    _carMarginTop = (prefs.getDouble(_carMarginTopKey) ?? 0.0)
        .clamp(0.0, carMarginMax)
        .toDouble();
    _carMarginBottom = (prefs.getDouble(_carMarginBottomKey) ?? 0.0)
        .clamp(0.0, carMarginMax)
        .toDouble();
    final opacity = prefs.getDouble(_bgOpacityKey);
    if (opacity != null) {
      _backgroundOpacity = opacity.clamp(0.0, 0.8);
    }

    final themeModeValue = prefs.getString(_themeModeKey);
    _themeMode = switch (themeModeValue) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    try {
      _glassEnabled = prefs.getBool(_glassEnabledKey) ?? true;
    } catch (_) {
      _glassEnabled = true;
    }
    try {
      _showHotSearch = prefs.getBool(_showHotSearchKey) ?? false;
    } catch (_) {
      _showHotSearch = false;
    }
    try {
      _legacySettingsGrouping =
          prefs.getBool(_legacySettingsGroupingKey) ?? false;
    } catch (_) {
      _legacySettingsGrouping = false;
    }
    _uiStyle = loadedUiStyle;
    try {
      final storedFont = prefs.getString(_appFontKey);
      if (storedFont != null &&
          appFontOptions.any((option) => option.$1 == storedFont)) {
        _appFont = storedFont;
      } else {
        _appFont = (prefs.getBool(_useSystemFontKey) ?? false)
            ? 'system'
            : 'sourceHan';
      }
    } catch (_) {
      _appFont = 'sourceHan';
    }
    if (_uiStyle == UiStyle.coolQuack) {
      final prevSeed = prefs.getInt(_uiStyleBeforeSeedKey);
      final prevMode = prefs.getString(_uiStyleBeforeModeKey);
      _seedBeforeCoolQuack = prevSeed == null
          ? defaultSeedColor
          : Color(prevSeed);
      _modeBeforeCoolQuack = switch (prevMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      _googleBeforeCoolQuack =
          prefs.getBool(_uiStyleBeforeGoogleKey) ?? _googlePalette;

      _seedColor = defaultSeedColor;
    }
    applyOrientations(AdaptiveLayout.isTabletByPlatform());
    notifyListeners();

    if (_backgroundEnabled && _backgroundImagePath != null) {
      buildBackgroundImageProvider(
        _backgroundImagePath!,
      ).resolve(ImageConfiguration.empty);
    }
  }

  Future<void> setSeedColor(Color color) async {
    if (_uiStyle == UiStyle.coolQuack) return;
    if (_seedColor == color) return;
    _seedColor = color;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_seedColorKey, color.toARGB32());
    notifyListeners();
  }

  Future<void> setUseSystemFont(bool value) async {
    await setAppFont(value ? 'system' : 'sourceHan');
  }

  Future<void> setAppFont(String value) async {
    if (!appFontOptions.any((option) => option.$1 == value)) return;
    if (_appFont == value) return;
    _appFont = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_appFontKey, value);
    await prefs.setBool(_useSystemFontKey, value == 'system');
    notifyListeners();
  }

  Future<void> setUiStyle(UiStyle style) async {
    if (_uiStyle == style) return;
    final prefs = await SharedPreferences.getInstance();

    await _persistStartupPageState(
      prefs,
      _uiStyle,
      _startupPage,
      _startupPageExplicit,
    );
    if (style == UiStyle.coolQuack) {
      _seedBeforeCoolQuack = _seedColor;
      _modeBeforeCoolQuack = _themeMode;
      _googleBeforeCoolQuack = _googlePalette;
      _seedColor = defaultSeedColor;

      _googlePalette = false;
      await prefs.setInt(
        _uiStyleBeforeSeedKey,
        _seedBeforeCoolQuack!.toARGB32(),
      );
      await prefs.setString(_uiStyleBeforeModeKey, _modeBeforeCoolQuack!.name);
      await prefs.setBool(_uiStyleBeforeGoogleKey, _googleBeforeCoolQuack!);
      await prefs.setInt(_seedColorKey, _seedColor.toARGB32());
      await prefs.setString(_themeModeKey, _themeMode.name);
      await prefs.setBool(_googlePaletteKey, false);
    } else {
      _seedColor = _seedBeforeCoolQuack ?? defaultSeedColor;
      _themeMode = _modeBeforeCoolQuack ?? ThemeMode.system;
      _googlePalette = _googleBeforeCoolQuack ?? true;
      _seedBeforeCoolQuack = null;
      _modeBeforeCoolQuack = null;
      _googleBeforeCoolQuack = null;
      await prefs.setInt(_seedColorKey, _seedColor.toARGB32());
      await prefs.setString(_themeModeKey, _themeMode.name);
      await prefs.setBool(_googlePaletteKey, _googlePalette);
      await prefs.remove(_uiStyleBeforeSeedKey);
      await prefs.remove(_uiStyleBeforeModeKey);
      await prefs.remove(_uiStyleBeforeGoogleKey);
    }
    _uiStyle = style;
    await prefs.setString(_uiStyleKey, style.storageValue);

    await _restoreStartupPageForStyle(prefs, style);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeModeKey, mode.name);
    } catch (_) {}
  }

  Future<void> setGlassEnabled(bool enabled) async {
    if (_glassEnabled == enabled) return;
    _glassEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_glassEnabledKey, enabled);
    } catch (_) {}
  }

  Future<void> setShowHotSearch(bool show) async {
    if (_showHotSearch == show) return;
    _showHotSearch = show;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_showHotSearchKey, show);
    } catch (_) {}
  }

  Future<void> setLegacySettingsGrouping(bool value) async {
    if (_legacySettingsGrouping == value) return;
    _legacySettingsGrouping = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_legacySettingsGroupingKey, value);
    } catch (_) {}
  }

  Future<void> setBackgroundEnabled(bool enabled) async {
    if (_backgroundEnabled == enabled) return;
    _backgroundEnabled = enabled;
    await _persistBackgroundEnabled(enabled);
    notifyListeners();
  }

  Future<bool> _persistBackgroundEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool(_bgEnabledKey, enabled);
    } catch (_) {
      return false;
    }
  }

  Future<void> setLandscapeEnabled(bool enabled, bool isTablet) async {
    if (_landscapeEnabled == enabled) return;
    _landscapeEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_landscapeEnabledKey, enabled);
    applyOrientations(isTablet);
    notifyListeners();
  }

  Future<void> setHomeIdentifyIconStyle(HomeIdentifyIconStyle style) async {
    if (_homeIdentifyIconStyle == style) return;
    _homeIdentifyIconStyle = style;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_homeIdentifyIconKey, style.storageValue);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setStartupPage(StartupPage page) async {
    if (_startupPage == page) return;
    _startupPage = page;
    _startupPageExplicit = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await _persistStartupPageState(prefs, _uiStyle, page, true);
    } catch (_) {}
    notifyListeners();
  }

  static StartupPage _startupFallbackFor(UiStyle style) {
    return style == UiStyle.coolQuack
        ? StartupPage.favorite
        : StartupPage.recommended;
  }

  static String _startupPageKeyFor(UiStyle style) {
    return style == UiStyle.coolQuack
        ? _startupPageCoolQuackKey
        : _startupPageMaterialKey;
  }

  static String _startupPageExplicitKeyFor(UiStyle style) {
    return style == UiStyle.coolQuack
        ? _startupPageCoolQuackExplicitKey
        : _startupPageMaterialExplicitKey;
  }

  static StartupPage _normalizeStartupPage(
    UiStyle style,
    StartupPage page,
    bool explicit,
  ) {
    final valid = style == UiStyle.coolQuack
        ? StartupPage.coolOptions.contains(page)
        : StartupPage.md3Options.contains(page);
    if (!valid) return _startupFallbackFor(style);
    if (style == UiStyle.coolQuack &&
        !explicit &&
        page == StartupPage.recommended) {
      return StartupPage.favorite;
    }
    return page;
  }

  static String? _readStringOrNull(SharedPreferences prefs, String key) {
    try {
      return prefs.getString(key);
    } catch (_) {
      return null;
    }
  }

  static bool _readBoolOrFalse(SharedPreferences prefs, String key) {
    try {
      return prefs.getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _persistStartupPageState(
    SharedPreferences prefs,
    UiStyle style,
    StartupPage page,
    bool explicit,
  ) async {
    try {
      await prefs.setString(_startupPageKeyFor(style), page.storageValue);
    } catch (_) {}
    try {
      await prefs.setBool(_startupPageExplicitKeyFor(style), explicit);
    } catch (_) {}
    try {
      await prefs.setString(_startupPageKey, page.storageValue);
    } catch (_) {}
    try {
      await prefs.setBool(_startupPageExplicitKey, explicit);
    } catch (_) {}
  }

  Future<void> _restoreStartupPageForStyle(
    SharedPreferences prefs,
    UiStyle style,
  ) async {
    final fallback = _startupFallbackFor(style);
    final raw = _readStringOrNull(prefs, _startupPageKeyFor(style));
    final explicit = raw == null
        ? false
        : _readBoolOrFalse(prefs, _startupPageExplicitKeyFor(style));
    _startupPageExplicit = explicit;
    _startupPage = raw == null
        ? fallback
        : _normalizeStartupPage(
            style,
            StartupPage.fromStorageValue(raw, fallback: fallback),
            explicit,
          );
    await _persistStartupPageState(
      prefs,
      style,
      _startupPage,
      _startupPageExplicit,
    );
  }

  Future<void> setLibraryCloudInQuickGrid(bool enabled) async {
    if (_libraryCloudInQuickGrid == enabled) return;
    _libraryCloudInQuickGrid = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_libraryCloudInQuickGridKey, enabled);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setFontScale(double scale) async {
    final clamped = fontScaleOptions.contains(scale) ? scale : 1.0;
    if (_fontScale == clamped) return;
    _fontScale = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_fontScaleKey, clamped);
    notifyListeners();
  }

  Future<void> setCarDisplayScale(double scale) async {
    final clamped = carDisplayScaleOptions.contains(scale) ? scale : 1.0;
    if (_carDisplayScale == clamped) return;
    _carDisplayScale = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_carDisplayScaleKey, clamped);
    notifyListeners();
  }

  Future<void> setCarMarginTop(double margin) async {
    final clamped = margin.clamp(0.0, carMarginMax).toDouble();
    if (_carMarginTop == clamped) return;
    _carMarginTop = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_carMarginTopKey, clamped);
    notifyListeners();
  }

  Future<void> setCarMarginBottom(double margin) async {
    final clamped = margin.clamp(0.0, carMarginMax).toDouble();
    if (_carMarginBottom == clamped) return;
    _carMarginBottom = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_carMarginBottomKey, clamped);
    notifyListeners();
  }

  Future<void> resetCarDisplay() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_carDisplayScaleKey);
    await prefs.remove(_carMarginTopKey);
    await prefs.remove(_carMarginBottomKey);
    if (_carDisplayScale == 1.0 &&
        _carMarginTop == 0.0 &&
        _carMarginBottom == 0.0) {
      return;
    }
    _carDisplayScale = 1.0;
    _carMarginTop = 0;
    _carMarginBottom = 0;
    notifyListeners();
  }

  Future<bool> setCarModeEnabled(bool enabled) async {
    final beforeMode = _rawCarModeEnabled;
    _carModeExplicit = enabled;
    var persisted = await _persistBool(_carModeEnabledKey, enabled);
    if (!persisted) {
      persisted = await _persistBool(_carModeEnabledKey, enabled);
    }
    if (!persisted) {
      debugPrint('[CAR] 车机模式写盘失败: enabled=$enabled（本次会话生效，重启后可能回退）');
    }
    if (beforeMode != _rawCarModeEnabled) {
      applyOrientations(AdaptiveLayout.isTabletByPlatform());
      notifyListeners();
    }
    return persisted;
  }

  Future<bool> _persistBool(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool(key, value);
    } catch (_) {
      return false;
    }
  }

  void applyOrientations(bool isTablet) {
    if (_lastAppliedIsTablet == isTablet &&
        _lastAppliedLandscapeEnabled == _landscapeEnabled &&
        _lastAppliedCarModeEnabled == _rawCarModeEnabled) {
      return;
    }
    _lastAppliedIsTablet = isTablet;
    _lastAppliedLandscapeEnabled = _landscapeEnabled;
    _lastAppliedCarModeEnabled = _rawCarModeEnabled;

    if (isTablet || _landscapeEnabled || _rawCarModeEnabled) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  Future<bool> setBackgroundImagePath(String? path) async {
    final previous = _backgroundImagePath;
    _backgroundImagePath = path;
    final persisted = await _persistBackgroundImagePath(path);
    if (!persisted) {
      _backgroundImagePath = previous;
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  Future<bool> _persistBackgroundImagePath(String? path) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return path != null
          ? await prefs.setString(_bgImagePathKey, path)
          : await prefs.remove(_bgImagePathKey);
    } catch (_) {
      return false;
    }
  }

  Future<bool> setBackgroundCrop(BackgroundCrop crop) async {
    final normalized = crop.normalized();

    if (normalized == _backgroundCrop) return true;
    final previous = _backgroundCrop;
    _backgroundCrop = normalized;
    final persisted = await _persistBackgroundCrop(normalized);
    if (!persisted) {
      _backgroundCrop = previous;
      notifyListeners();
      return false;
    }
    notifyListeners();
    return true;
  }

  Future<bool> _persistBackgroundCrop(BackgroundCrop crop) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(_bgCropKey, _encodeBackgroundCrop(crop));
    } catch (_) {
      return false;
    }
  }

  static String _encodeBackgroundCrop(BackgroundCrop crop) {
    final normalized = crop.normalized();
    return jsonEncode(<String, double>{
      'fx': normalized.focusX,
      'fy': normalized.focusY,
      'z': normalized.zoom,
    });
  }

  static BackgroundCrop _decodeBackgroundCrop(String? raw) {
    if (raw == null) return BackgroundCrop.center;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return BackgroundCrop.center;
      final fx = decoded['fx'];
      final fy = decoded['fy'];
      final zoom = decoded['z'];
      if (fx is! num || fy is! num || zoom is! num) {
        return BackgroundCrop.center;
      }
      return BackgroundCrop(
        focusX: fx.toDouble(),
        focusY: fy.toDouble(),
        zoom: zoom.toDouble(),
      ).normalized();
    } catch (_) {
      return BackgroundCrop.center;
    }
  }

  Future<void> setBackgroundOpacity(double opacity) async {
    _backgroundOpacity = opacity.clamp(0.0, 0.8);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_bgOpacityKey, _backgroundOpacity);
    notifyListeners();
  }

  Future<File?> pickBackgroundSourceFile() async {
    final ImagePicker picker = ImagePicker();
    final xFile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
    );
    if (xFile == null) return null;

    final sourceFile = File(xFile.path);

    if (!await sourceFile.exists()) return null;

    return sourceFile;
  }

  Future<bool> pickAndSetBackgroundImage() async {
    final sourceFile = await pickBackgroundSourceFile();
    if (sourceFile == null) return false;

    return installBackgroundImage(sourceFile);
  }

  Future<bool> installBackgroundImage(
    File source, {
    Directory? targetDir,
    BackgroundCrop crop = BackgroundCrop.center,
  }) async {
    final docsDir = targetDir ?? await getApplicationDocumentsDirectory();
    final permanentPath = await saveBackgroundImageCopy(source, docsDir);
    final previousPath = _backgroundImagePath;
    final previousCrop = _backgroundCrop;
    final normalizedCrop = crop.normalized();

    try {
      await _probeDecodable(permanentPath);
    } catch (_) {
      await deleteBackgroundImageFile(permanentPath);
      throw BackgroundImageException('这张图片无法解码，请换一张');
    }

    if (!await _persistBackgroundCrop(normalizedCrop)) {
      await deleteBackgroundImageFile(permanentPath);
      throw BackgroundImageException('背景图保存失败，请重试');
    }
    if (!await _persistBackgroundImagePath(permanentPath)) {
      if (!await _persistBackgroundCrop(previousCrop)) {
        debugPrint('[KGGM][背景] 构图回滚失败，重启后旧图可能沿用新构图');
      }
      await deleteBackgroundImageFile(permanentPath);
      throw BackgroundImageException('背景图保存失败，请重试');
    }

    _backgroundImagePath = permanentPath;
    _backgroundCrop = normalizedCrop;
    if (!_backgroundEnabled) {
      _backgroundEnabled = true;

      await _persistBackgroundEnabled(true);
    }
    notifyListeners();

    if (previousPath != null && previousPath != permanentPath) {
      await deleteBackgroundImageFile(previousPath);
    }
    return true;
  }

  static Future<void> _probeDecodable(String path) async {
    final stream = buildBackgroundImageProvider(
      path,
    ).resolve(ImageConfiguration.empty);
    final completer = Completer<void>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        info.dispose();
        if (!completer.isCompleted) completer.complete();
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    stream.addListener(listener);
    try {
      await completer.future.timeout(const Duration(seconds: 8));
    } finally {
      stream.removeListener(listener);
    }
  }

  @visibleForTesting
  static Future<String> saveBackgroundImageCopy(
    File source,
    Directory dir,
  ) async {
    final ext = _backgroundImageExtension(source.path);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final target = File(
      '${dir.path}/bg_custom_${stamp}_${_bgImageNameSeq++}$ext',
    );
    await source.copy(target.path);
    return target.path;
  }

  @visibleForTesting
  static Future<void> deleteBackgroundImageFile(String? path) async {
    if (path == null) return;
    final file = File(path);
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
    for (final cap in <int>{
      backgroundImageDecodeCapDesktop,
      backgroundImageDecodeCapMobile,
      backgroundPreviewDecodeCap,
    }) {
      await buildBackgroundImageProvider(path, cap: cap).evict();
    }
    await FileImage(file).evict();
  }

  static int _bgImageNameSeq = 0;

  static final RegExp _safeImageExtPattern = RegExp(r'^\.[A-Za-z0-9]{1,5}$');

  static String _backgroundImageExtension(String sourcePath) {
    final dot = sourcePath.lastIndexOf('.');
    if (dot <= 0 || dot == sourcePath.length - 1) return '.jpg';
    final ext = sourcePath.substring(dot);
    return _safeImageExtPattern.hasMatch(ext) ? ext.toLowerCase() : '.jpg';
  }

  Future<bool> clearBackgroundImage() async {
    final path = _backgroundImagePath;

    final cleared = await setBackgroundImagePath(null);

    if (!cleared) return false;

    await setBackgroundEnabled(false);

    await deleteBackgroundImageFile(path);

    if (_backgroundCrop != BackgroundCrop.center) {
      _backgroundCrop = BackgroundCrop.center;
      notifyListeners();
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_bgCropKey);
    } catch (_) {}
    return true;
  }
}

class _PresetColor {
  const _PresetColor({required this.name, required this.color});

  final String name;
  final Color color;
}
