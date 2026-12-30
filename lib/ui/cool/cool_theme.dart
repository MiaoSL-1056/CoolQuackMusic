import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'cool_backdrop.dart';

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

const GlassQuality coolGlassQuality = GlassQuality.premium;

const GlassQuality coolGlassButtonQuality = GlassQuality.premium;

GlassThemeData coolGlassThemeData() {
  GlassThemeSettings tune(GlassThemeSettings base, {required bool dark}) {
    return base.copyWith(
      blur: .6,

      rimLight: 0,
      rimShade: 0,
      rimShadeEnds: 0,
      lightIntensity: 0,
      ambientStrength: 0,
      fresnelStrength: 0,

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

    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: bg,
    appBarTheme: AppBarTheme(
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
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final enter = Curves.easeOutCubic.transform(t);
        final transitioning =
            animation.status == AnimationStatus.forward ||
            animation.status == AnimationStatus.reverse ||
            secondaryAnimation.status == AnimationStatus.forward ||
            secondaryAnimation.status == AnimationStatus.reverse;

        return FractionalTranslation(
          translation: Offset(1 - enter, 0),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Offstage(
                offstage: !transitioning,
                child: const CoolBackdrop(child: SizedBox.expand()),
              ),
              child!,
            ],
          ),
        );
      },
    );
  }
}
