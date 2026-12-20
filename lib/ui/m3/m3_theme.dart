import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../theme/salt_tokens.dart';

import 'm3_tokens.dart';

/// 仓库统一 M3 主题构造入口。
///
/// 与旧 `AppTheme` 的区别（也是「不能只换主题色」的部分）：
/// - 颜色不再手写 surface 十六进制：6 级 surface container 全部由
///   种子色的 tonal palette 生成（见 [MonetColor]），亮/暗两套自动一致；
/// - 形状全部来自 [M3Shape] 比例尺，组件不允许各自写圆角；
/// - 状态层（hover/focus/pressed）与 ripple 统一由 [M3Interaction] 接管；
/// - 组件主题按 M3 spec 的默认值显式声明，避免框架/宿主差异导致「看起来
///   不像 M3」。
abstract final class M3Theme {
  const M3Theme._();

  /// 构造一套 M3 ThemeData。
  ///
  /// [scheme] 由 Monet 取色的种子色生成（亮/暗各自一份）；
  /// [desktop] 为真时追加桌面形态的鼠标指针语义（与旧版行为对齐）。
  static ThemeData build(
    ColorScheme scheme, {
    required bool desktop,
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    final textTheme = _textTheme();
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
      textTheme: textTheme,
      primaryTextTheme: textTheme.apply(bodyColor: scheme.onPrimary),
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      splashFactory: InkSparkle.constantTurbulenceSeedSplashFactory,
      // Material 3 中「点击后整片底色闪一下」的 highlight 关掉：
      // 点击反馈全部交给 ripple + pressed state layer。
      highlightColor: Colors.transparent,
      hoverColor: scheme.onSurface.withValues(alpha: M3State.hover),
      focusColor: scheme.onSurface.withValues(alpha: M3State.focus),
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: M3Surface.elevationRaised,
        centerTitle: false,
        backgroundColor: scheme.surface,
        surfaceTintColor: scheme.surfaceTint,
        foregroundColor: scheme.onSurface,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: M3Surface.elevationNone,
        margin: EdgeInsets.zero,
        color: M3Surface.container(scheme),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: M3Shape.card),
        clipBehavior: Clip.antiAlias,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 40),
          shape: M3Shape.stadium,
        ).copyWith(overlayColor: _overlay(scheme)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(64, 40),
          elevation: M3Surface.elevationRaised,
          shadowColor: scheme.shadow,
          shape: M3Shape.stadium,
        ).copyWith(overlayColor: _overlay(scheme)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 40),
          shape: M3Shape.stadium,
          side: BorderSide(color: scheme.outline),
        ).copyWith(overlayColor: _overlay(scheme)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          shape: M3Shape.stadium,
        ).copyWith(overlayColor: _overlay(scheme)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll<OutlinedBorder>(M3Shape.stadium),
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: states.contains(WidgetState.selected)
                  ? Colors.transparent
                  : scheme.outline,
            ),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: M3Shape.stadium,
        ).copyWith(overlayColor: _overlay(scheme)),
      ),
      chipTheme: ChipThemeData(
        shape: M3Shape.stadium,
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: M3Surface.container(scheme),
        selectedColor: scheme.secondaryContainer,
        labelStyle: textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
        secondaryLabelStyle: textTheme.labelLarge?.copyWith(color: scheme.onSecondaryContainer),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: M3Surface.elevated(scheme),
        // M3 搜索栏量级：输入框用 full 档（胶囊）。
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: M3Surface.elevated(scheme),
        surfaceTintColor: Colors.transparent,
        elevation: M3Surface.elevationOverlay,
        shape: const RoundedRectangleBorder(borderRadius: M3Shape.dialog),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: M3Surface.container(scheme),
        surfaceTintColor: Colors.transparent,
        elevation: M3Surface.elevationFloating,
        modalBackgroundColor: M3Surface.container(scheme),
        shape: const RoundedRectangleBorder(borderRadius: M3Shape.sheet),
        showDragHandle: true,
        dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: .4),
        clipBehavior: Clip.antiAlias,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 80,
        elevation: 0,
        backgroundColor: M3Surface.raised(scheme),
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: M3Shape.stadium,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: M3Shape.stadium,
        useIndicator: true,
        labelType: NavigationRailLabelType.all,
        selectedIconTheme: IconThemeData(color: scheme.onSecondaryContainer),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: textTheme.labelMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        backgroundColor: M3Surface.container(scheme),
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: M3Shape.stadium,
        elevation: M3Surface.elevationNone,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.labelLarge?.copyWith(
            color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
      ),
      listTileTheme: ListTileThemeData(
        shape: const RoundedRectangleBorder(borderRadius: M3Shape.card),
        titleTextStyle: textTheme.bodyLarge?.copyWith(color: scheme.onSurface),
        subtitleTextStyle: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        iconColor: scheme.onSurfaceVariant,
        minVerticalPadding: 10,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: M3Surface.elevated(scheme),
        linearMinHeight: 4,
        circularTrackColor: M3Surface.elevated(scheme),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.primary.withValues(alpha: .24),
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: M3State.pressed),
        trackHeight: 4,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.onPrimary;
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurface.withValues(alpha: M3State.disabledContent);
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return scheme.primary;
          if (states.contains(WidgetState.disabled)) {
            return scheme.surfaceContainerHighest.withValues(alpha: .5);
          }
          return M3Surface.elevated(scheme);
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return scheme.outline;
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: M3Shape.cardSmall),
        elevation: M3Surface.elevationOverlay,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(M3Shape.extraSmall),
        ),
        textStyle: textTheme.bodySmall?.copyWith(color: scheme.onInverseSurface),
        waitDuration: const Duration(milliseconds: 500),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll<double>(4),
        radius: const Radius.circular(M3Shape.extraSmall),
        thumbColor: WidgetStatePropertyAll(
          scheme.onSurface.withValues(alpha: .35),
        ),
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
          if (desktop) ...{
            TargetPlatform.windows: const FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.macOS: const FadeForwardsPageTransitionsBuilder(),
            TargetPlatform.linux: const FadeForwardsPageTransitionsBuilder(),
          },
        },
      ),
      extensions: <ThemeExtension<dynamic>>[
        M3Tint(isDark: isDark),
      ],
    );
  }

  /// M3 state layer：按压/悬停/聚焦都用 onSurface 的低透明度叠加，
  /// 不再让组件自带「点击整片闪一下」的 highlight。
  static WidgetStateProperty<Color?> _overlay(ColorScheme scheme) {
    return WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return scheme.onSurface.withValues(alpha: M3State.pressed);
      }
      if (states.contains(WidgetState.hovered)) {
        return scheme.onSurface.withValues(alpha: M3State.hover);
      }
      if (states.contains(WidgetState.focused)) {
        return scheme.onSurface.withValues(alpha: M3State.focus);
      }
      if (states.contains(WidgetState.dragged)) {
        return scheme.onSurface.withValues(alpha: M3State.dragged);
      }
      return null;
    });
  }

  /// M3 type scale（display/headline/title/body/label 各 3 档，单位 sp）。
  ///
  /// 旧代码到处手写 fontSize（503 处），这里给出唯一来源：
  /// displayLarge 57 / displayMedium 45 / displaySmall 36 /
  /// headlineLarge 32 / headlineMedium 28 / headlineSmall 24 /
  /// titleLarge 22 / titleMedium 16 / titleSmall 14 /
  /// CoolQuack 主题：与 Google M3 区分开的液态玻璃风格。
  ///
  /// - 大圆角、无黑框、无硬描边：层级靠半透明色阶与柔和阴影；
  /// - 半透明表面（卡片/弹窗/底部面板/输入框），配合背景与各处的模糊；
  /// - 按钮、分段、筛选、开关等统一胶囊/圆形，选中用主题色实底。
  static ThemeData cartoon(ThemeData base) {
    final scheme = base.colorScheme;
    final primary = scheme.primary;
    final isDark = scheme.brightness == Brightness.dark;
    // SaltUI: subBackground 0x80FFFFFF / 0x18FFFFFF, glass tint 0x4DFFFFFF / 0x3D666666.
    final glass = scheme.surfaceContainerLow;
    final glassStrong = scheme.surfaceContainerHigh;
    final soft = Color.alphaBlend(primary.withValues(alpha: .10), scheme.surface);
    final line = primary.withValues(alpha: .18);
    final white = Colors.white;
    final rMedium = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
    );
    final btnText = const TextStyle(fontWeight: FontWeight.w600);

    ButtonStyle btn({Color? bg, Color? fg}) => ButtonStyle(
      backgroundColor: bg == null ? null : WidgetStatePropertyAll(bg),
      foregroundColor: fg == null ? null : WidgetStatePropertyAll(fg),
      shape: WidgetStatePropertyAll(rMedium),
      side: const WidgetStatePropertyAll(BorderSide.none),
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      ),
      textStyle: WidgetStatePropertyAll(btnText),
    );

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      // SaltUI 文字体系：正文 16/12、正文行高 1.5、标题 w600、正文 w400。
      textTheme: _saltTextTheme(base.textTheme),
      cardTheme: base.cardTheme.copyWith(
        color: glass,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: btn(bg: primary, fg: white),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: btn(bg: glassStrong, fg: primary),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: btn(bg: glassStrong, fg: primary),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(primary),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
            ),
          ),
          side: const WidgetStatePropertyAll(BorderSide.none),
          minimumSize: const WidgetStatePropertyAll(Size(48, 42)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          ),
          textStyle: WidgetStatePropertyAll(btnText),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          // Salt Player 风格：图标按钮默认就是一枚液态玻璃圆钮。
          shape: const WidgetStatePropertyAll(CircleBorder()),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.pressed)
                ? primary.withValues(alpha: .18)
                : (isDark
                      ? SaltTokens.glassDarkTint
                      : SaltTokens.glassLightTint),
          ),
          foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(rMedium),
          side: const WidgetStatePropertyAll(BorderSide.none),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? primary
                : glassStrong,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? white
                : primary,
          ),
          textStyle: WidgetStatePropertyAll(btnText),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SaltTokens.cornerSmall)),
        side: BorderSide.none,
        backgroundColor: glass,
        selectedColor: primary,
        labelStyle: TextStyle(fontWeight: FontWeight.w500, color: primary),
        secondaryLabelStyle: const TextStyle(
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: glassStrong,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
          borderSide: BorderSide(color: primary, width: 1.2),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SaltTokens.cornerLarge)),
        backgroundColor: isDark ? SaltTokens.darkPopup : SaltTokens.lightPopup,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      bottomSheetTheme: base.bottomSheetTheme.copyWith(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(SaltTokens.cornerLarge)),
        ),
        backgroundColor: isDark ? SaltTokens.darkPopup : SaltTokens.lightPopup,
        modalBackgroundColor:
            isDark ? SaltTokens.darkPopup : SaltTokens.lightPopup,
        surfaceTintColor: Colors.transparent,
      ),
      popupMenuTheme: base.popupMenuTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SaltTokens.cornerMedium)),
        color: isDark ? SaltTokens.darkPopup : SaltTokens.lightPopup,
        surfaceTintColor: Colors.transparent,
      ),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        backgroundColor: primary,
        foregroundColor: white,
        shape: const CircleBorder(),
        elevation: 2,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? white : primary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : scheme.outline,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : Colors.transparent,
        ),
        side: BorderSide(color: primary.withValues(alpha: .45), width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 6,
        activeTrackColor: primary,
        inactiveTrackColor: soft,
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: .12),
      ),
      tabBarTheme: base.tabBarTheme.copyWith(
        indicatorSize: TabBarIndicatorSize.label,
        indicator: BoxDecoration(
          color: primary,
          borderRadius: BorderRadius.circular(SaltTokens.cornerMedium),
        ),
        labelColor: white,
        unselectedLabelColor: primary,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
        dividerColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: line, thickness: .8, space: 1),
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(SaltTokens.cornerMedium)),
        elevation: 0,
      ),
      tooltipTheme: base.tooltipTheme.copyWith(
        decoration: BoxDecoration(
          color: scheme.inverseSurface.withValues(alpha: .94),
          borderRadius: BorderRadius.circular(SaltTokens.cornerSmall),
        ),
      ),
      splashFactory: NoSplash.splashFactory,
      // Salt Player 风格转场：淡入 + 轻微上浮 + 缩放，而不是 M3 默认的横向滑入。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _CoolPageTransitionsBuilder(),
          TargetPlatform.linux: _CoolPageTransitionsBuilder(),
          TargetPlatform.windows: _CoolPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// CoolQuack 文字体系：降低标题/标签字重，正文行高改 1.5，避免 MiSans 显粗团在一起。
  static TextTheme _saltTextTheme(TextTheme t) {
    return t.copyWith(
      displayLarge: t.displayLarge?.copyWith(fontWeight: FontWeight.w500),
      displayMedium: t.displayMedium?.copyWith(fontWeight: FontWeight.w500),
      displaySmall: t.displaySmall?.copyWith(fontWeight: FontWeight.w500),
      headlineLarge: t.headlineLarge?.copyWith(
        fontWeight: FontWeight.w600,
        height: 40 / 32,
      ),
      headlineMedium: t.headlineMedium?.copyWith(
        fontWeight: FontWeight.w600,
        height: 36 / 28,
      ),
      headlineSmall: t.headlineSmall?.copyWith(
        fontWeight: FontWeight.w600,
        height: 32 / 24,
      ),
      titleLarge: t.titleLarge?.copyWith(
        fontWeight: FontWeight.w500,
        height: 28 / 22,
      ),
      titleMedium: t.titleMedium?.copyWith(
        fontWeight: FontWeight.w500,
        height: 24 / 16,
      ),
      titleSmall: t.titleSmall?.copyWith(
        fontWeight: FontWeight.w500,
        height: 20 / 14,
      ),
      bodyLarge: t.bodyLarge?.copyWith(
        fontWeight: FontWeight.w400,
        height: 1.5,
      ),
      bodyMedium: t.bodyMedium?.copyWith(
        fontWeight: FontWeight.w400,
        height: 1.5,
      ),
      bodySmall: t.bodySmall?.copyWith(
        fontWeight: FontWeight.w400,
        height: 1.5,
      ),
      labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w500),
      labelMedium: t.labelMedium?.copyWith(fontWeight: FontWeight.w500),
      labelSmall: t.labelSmall?.copyWith(fontWeight: FontWeight.w500),
    );
  }

  /// bodyLarge 16 / bodyMedium 14 / bodySmall 12 /
  /// labelLarge 14 / labelMedium 12 / labelSmall 11。
  static TextTheme _textTheme() {
    const w400 = FontWeight.w400;
    const w500 = FontWeight.w500;
    return const TextTheme(
      displayLarge: TextStyle(fontSize: 57, height: 64 / 57, fontWeight: w400, letterSpacing: -.25),
      displayMedium: TextStyle(fontSize: 45, height: 52 / 45, fontWeight: w400),
      displaySmall: TextStyle(fontSize: 36, height: 44 / 36, fontWeight: w400),
      headlineLarge: TextStyle(fontSize: 32, height: 40 / 32, fontWeight: w400),
      headlineMedium: TextStyle(fontSize: 28, height: 36 / 28, fontWeight: w400),
      headlineSmall: TextStyle(fontSize: 24, height: 32 / 24, fontWeight: w400),
      titleLarge: TextStyle(fontSize: 22, height: 28 / 22, fontWeight: w400),
      titleMedium: TextStyle(fontSize: 16, height: 24 / 16, fontWeight: w500, letterSpacing: .15),
      titleSmall: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: w500, letterSpacing: .1),
      bodyLarge: TextStyle(fontSize: 16, height: 24 / 16, fontWeight: w400, letterSpacing: .5),
      bodyMedium: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: w400, letterSpacing: .25),
      bodySmall: TextStyle(fontSize: 12, height: 16 / 12, fontWeight: w400, letterSpacing: .4),
      labelLarge: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: w500, letterSpacing: .1),
      labelMedium: TextStyle(fontSize: 12, height: 16 / 12, fontWeight: w500, letterSpacing: .5),
      labelSmall: TextStyle(fontSize: 11, height: 16 / 11, fontWeight: w500, letterSpacing: .5),
    );
  }
}

/// 主题扩展：当前亮度是否需要「色调分级」辅助计算（如封面低对比文字）。
class M3Tint extends ThemeExtension<M3Tint> {
  const M3Tint({required this.isDark});

  final bool isDark;

  @override
  M3Tint copyWith({bool? isDark}) => M3Tint(isDark: isDark ?? this.isDark);

  @override
  M3Tint lerp(ThemeExtension<M3Tint>? other, double t) {
    if (other is! M3Tint) return this;
    return t < .5 ? this : other;
  }
}

/// CoolQuack 页面转场：淡入 + 轻微上浮 + 缩放。
class _CoolPageTransitionsBuilder extends PageTransitionsBuilder {
  const _CoolPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .035),
          end: Offset.zero,
        ).animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: .985, end: 1).animate(curved),
          child: child,
        ),
      ),
    );
  }
}
