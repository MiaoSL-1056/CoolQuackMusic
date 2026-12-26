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

/// CQ 玻璃统一走完整折射档位（Impeller 下为真实折射；Skia 会自动回退到
/// 轻量着色器）。此前为了消除灰边把大面积改成 minimal，导致折射完全消失；
/// 现在保留折射，通过降低 frost 云团厚度来消除文字灰边。
const GlassQuality coolGlassQuality = GlassQuality.premium;

/// 小型交互玻璃（图标按钮/定位按钮）同样保留折射。
const GlassQuality coolGlassButtonQuality = GlassQuality.premium;

/// CQ 玻璃全局主题：去掉白色边缘高光 / 灰色暗边，保留高饱和折射与
/// 一点磨砂。交互控件（GlassIconButton 等）也统一走这套参数。
GlassThemeData coolGlassThemeData() {
  GlassThemeSettings tune(GlassThemeSettings base, {required bool dark}) {
    return base.copyWith(
      blur: .6,
      // 不放白色高光与暗色描边：高光只来自下方场景的折射色彩。
      rimLight: 0,
      rimShade: 0,
      rimShadeEnds: 0,
      lightIntensity: 0,
      ambientStrength: 0,
      fresnelStrength: 0,
      // 高饱和折射 + 极少量磨砂。frost 是覆盖在折射层上的高斯云团，
      // 数值过大会把下方文字变成带灰边的大块光晕；这里只用很薄一层。
      saturation: 2.35,
      chromaticAberration: 0,
      frost: 1.2,
      frostOpacity: dark ? .30 : .22,
      frostClamp: 0,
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
    // CQ 组件统一层：设置页/二级页/弹窗里直接使用的 Material 控件也收成
    // CQ 的圆角、强调色与平面质感，而不是保留 MD3 的默认外观。
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : (dark
                  ? Colors.white.withValues(alpha: .14)
                  : Colors.black.withValues(alpha: .10)),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? sub.withValues(alpha: .6)
            : Colors.white,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: ink.withValues(alpha: .12),
      thumbColor: Colors.white,
      overlayColor: accent.withValues(alpha: .12),
      trackHeight: 5,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? accent.withValues(alpha: dark ? .32 : .16)
              : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : ink,
        ),
        side: WidgetStatePropertyAll(
          BorderSide(color: ink.withValues(alpha: .08)),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: false,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: ink.withValues(alpha: .14)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: ink.withValues(alpha: .14)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: scheme.error),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(0, 46),
        side: BorderSide(color: ink.withValues(alpha: .12)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: accent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: surface,
        foregroundColor: ink,
        elevation: 0,
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: BorderSide(color: ink.withValues(alpha: .25)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? accent
            : ink.withValues(alpha: .25),
      ),
    ),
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
        TargetPlatform.iOS: _CqPageTransitionsBuilder(),
        TargetPlatform.macOS: _CqPageTransitionsBuilder(),
      },
    ),
  );
}

/// CQ 页面转场：根视口背景保持固定，新旧页面沿同一水平轴反向滑动。
class _CqPageTransitionsBuilder extends PageTransitionsBuilder {
  const _CqPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return child;
    }
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, child) {
        final enter = Curves.easeOutCubic.transform(
          animation.value.clamp(0.0, 1.0),
        );
        final covered = Curves.easeInOutCubic.transform(
          secondaryAnimation.value.clamp(0.0, 1.0),
        );
        return FractionalTranslation(
          translation: Offset((1 - enter) - covered, 0),
          child: child,
        );
      },
    );
  }
}
