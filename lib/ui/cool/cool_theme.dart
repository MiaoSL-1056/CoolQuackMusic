import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../config/app_config.dart';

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

/// CQ 大面积玻璃使用实时 BackdropFilter（minimal）：库内标准/折射着色器
/// 需要捕获背景，文字会发灰、边缘出现锯齿。小按钮在 Impeller 上仍可走
/// premium 折射；大面积面板一律走无捕获路径。
const GlassQuality coolGlassQuality = GlassQuality.minimal;

/// 小型交互玻璃（图标按钮/定位按钮）：Impeller 上保留折射，Skia 上用
/// 轻量档，避免大字/密集文字区域出现灰边和锯齿。
GlassQuality get coolGlassButtonQuality =>
    AppConfig.renderer == 'skia' ? GlassQuality.minimal : GlassQuality.premium;

/// CQ 玻璃全局主题：去掉白色边缘高光 / 灰色暗边，保留高饱和折射与
/// 一点磨砂。交互控件（GlassIconButton 等）也统一走这套参数。
GlassThemeData coolGlassThemeData() {
  final minimal = coolGlassQuality == GlassQuality.minimal;
  GlassThemeSettings tune(GlassThemeSettings base, {required bool dark}) {
    return base.copyWith(
      blur: minimal ? 5 : .6,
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
      shadowElevation: 0,
      shadow: const [],
      glassColor: base.glassColor,
    );
  }

  return GlassThemeData(
    style: GlassStyle.ios27,
    light: GlassThemeVariant(
      settings: tune(GlassThemeSettings.ios27Light, dark: false),
      quality: coolGlassQuality,
    ),
    dark: GlassThemeVariant(
      settings: tune(GlassThemeSettings.ios27Dark, dark: true),
      quality: coolGlassQuality,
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
    appBarTheme: AppBarTheme(
      // CQ 二级页面标题栏保持可读的实色表面；浮层标题栏仍由壳层的
      // 液态玻璃胶囊承担。透明标题栏在滚动时会与下方内容重叠。
      backgroundColor: scheme.surface,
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
    // CQ 页面转场：不画 FadeForwards 的不透明过渡底色（否则切页会
    // 黑底闪灰、玻璃短暂失去背景），改为透明淡入 + 轻微上浮。
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: _CqPageTransitionsBuilder(),
        TargetPlatform.linux: _CqPageTransitionsBuilder(),
        TargetPlatform.windows: _CqPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
}


/// CQ 透明页面转场：只做淡入/轻微上浮，不铺不透明过渡背景。
class _CqPageTransitionsBuilder extends PageTransitionsBuilder {
  const _CqPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .025),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
