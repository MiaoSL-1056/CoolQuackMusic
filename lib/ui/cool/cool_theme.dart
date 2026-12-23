import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// CoolQuack 全新配色：暖纸底 + 墨色文字 + 琥珀强调色。
/// 与默认主题（Material 蓝灰）完全不同，也不复用旧 CoolQuack 的 M3 色板。
abstract final class CoolPalette {
  static const lightBg = Color(0xFFF5F5F7);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightInk = Color(0xFF1C1C1E);
  static const lightSub = Color(0xFF6E6E73);
  static const lightAccent = Color(0xFF0066CC);

  static const darkBg = Color(0xFF000000);
  static const darkSurface = Color(0xFF1C1C1E);
  static const darkInk = Color(0xFFF2F2F7);
  static const darkSub = Color(0xFF98989F);
  static const darkAccent = Color(0xFF0A84FF);
}

/// CQ 玻璃全局主题：去掉白色边缘高光 / 灰色暗边，保留高饱和折射与
/// 一点磨砂。交互控件（GlassIconButton 等）也统一走这套参数。
GlassThemeData coolGlassThemeData() {
  GlassThemeSettings tune(GlassThemeSettings base, {required bool dark}) {
    return base.copyWith(
      // 不放白色高光与暗色描边：高光只来自下方场景的折射色彩。
      rimLight: 0,
      rimShade: 0,
      rimShadeEnds: 0,
      lightIntensity: 0,
      ambientStrength: 0,
      fresnelStrength: 0,
      // 高饱和折射 + 少量磨砂。
      saturation: 2.35,
      chromaticAberration: .012,
      frost: 5,
      frostOpacity: dark ? .54 : .38,
      frostClamp: dark ? -.4 : .36,
      edgeAbsorption: 0,
      bodyShade: 0,
      glassColor: base.glassColor,
    );
  }

  return GlassThemeData(
    style: GlassStyle.ios27,
    light: GlassThemeVariant(
      settings: tune(GlassThemeSettings.ios27Light, dark: false),
    ),
    dark: GlassThemeVariant(
      settings: tune(GlassThemeSettings.ios27Dark, dark: true),
    ),
  );
}

/// 构建 CoolQuack 的整套 ThemeData（从零定义，不套用旧 cartoon/卡通主题）。
ThemeData coolThemeData({
  required Brightness brightness,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? CoolPalette.darkBg : CoolPalette.lightBg;
  final surface = dark ? CoolPalette.darkSurface : CoolPalette.lightSurface;
  final ink = dark ? CoolPalette.darkInk : CoolPalette.lightInk;
  final sub = dark ? CoolPalette.darkSub : CoolPalette.lightSub;
  final accent = dark ? CoolPalette.darkAccent : CoolPalette.lightAccent;

  final base = ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
  final scheme = base.copyWith(
    primary: accent,
    onPrimary: Colors.white,
    primaryContainer: accent.withValues(alpha: .16),
    onPrimaryContainer: ink,
    secondaryContainer: accent.withValues(alpha: .12),
    onSecondaryContainer: ink,
    surface: surface,
    onSurface: ink,
    onSurfaceVariant: sub,
    outline: sub.withValues(alpha: .28),
    outlineVariant: sub.withValues(alpha: .14),
    surfaceTint: Colors.transparent,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    // CQ 页面背景统一由 MaterialApp 层的 CQ 底色提供，页面透明后在
    // 玻璃卡片下才能看到折射背景。
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: ink.withValues(alpha: .04),
    dividerTheme: DividerThemeData(
      color: sub.withValues(alpha: .16),
      thickness: .8,
      space: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      contentTextStyle: TextStyle(color: surface, fontSize: 14),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}
