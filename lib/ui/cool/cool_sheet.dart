import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../controllers/theme_controller.dart';
import '../../services/screen_corner_service.dart';
import 'cool_widgets.dart';

Future<T?> showCoolBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = true,
  bool isScrollControlled = false,
  Color? backgroundColor,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = false,
  bool isDismissible = true,
  bool enableDrag = true,
  BoxConstraints? constraints,
  Offset? anchorPoint,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
}) {
  final screenHeight = MediaQuery.sizeOf(context).height;
  final effectiveConstraints =
      constraints ??
      BoxConstraints(maxHeight: math.max(240.0, screenHeight * .88));
  if (!ThemeController.instance.isCoolQuack) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      showDragHandle: showDragHandle,
      isScrollControlled: true,
      backgroundColor: backgroundColor,
      elevation: elevation,
      shape:
          shape ??
          RoundedSuperellipseBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(
                ScreenCornerService.instance.sheetRadius.value,
              ),
            ),
          ),
      clipBehavior: clipBehavior,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      constraints: effectiveConstraints,
      anchorPoint: anchorPoint,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      transitionAnimationController: transitionAnimationController,
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: false,
    isScrollControlled: true,
    elevation: 0,
    barrierColor: barrierColor ?? Colors.black.withValues(alpha: .22),
    barrierLabel: barrierLabel,
    backgroundColor: Colors.transparent,
    shape: const RoundedRectangleBorder(),
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    constraints: constraints,
    anchorPoint: anchorPoint,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    builder: (sheetContext) => CoolGlassSheet(child: Builder(builder: builder)),
  );
}

class CoolChoiceOption<T> {
  const CoolChoiceOption({
    required this.value,
    required this.label,
    this.subtitle,
  });

  final T value;
  final String label;
  final String? subtitle;
}

Future<T?> showCoolChoiceSheet<T>({
  required BuildContext context,
  required String title,
  required List<CoolChoiceOption<T>> options,
  T Function()? selectedOf,
  String? footer,
}) {
  final current = selectedOf?.call();
  return showCoolBottomSheet<T>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final scheme = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Text(
                  title,
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              for (final option in options)
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.of(sheetContext).pop(option.value),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          current == option.value
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 22,
                          color: current == option.value
                              ? scheme.primary
                              : scheme.outline,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                option.label,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (option.subtitle != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    option.subtitle!,
                                    style: Theme.of(sheetContext)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                          fontSize: 12.5,
                                        ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                  child: Text(
                    footer,
                    style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

class CoolAppleDialogPanel extends StatelessWidget {
  const CoolAppleDialogPanel({
    super.key,
    required this.title,
    required this.child,
    this.radius = 34,
    this.titleWidget,
  });

  final String title;
  final Widget? titleWidget;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return GlassContainer(
      useOwnLayer: true,
      allowElevation: false,
      glowIntensity: 0,

      quality: GlassQuality.minimal,
      settings: LiquidGlassSettings(
        thickness: 0,
        blur: 2.2,
        frost: 2.0,
        frostOpacity: dark ? .55 : .42,
        frostClamp: 0,
        glassColor: scheme.surface.withValues(alpha: dark ? .80 : .88),
        refractiveIndex: 1.0,
        saturation: 1.15,
        chromaticAberration: 0,
        fresnelStrength: 0,
        lightIntensity: 0,
        rimLight: 0,
        rimShade: 0,
        edgeAbsorption: 0,
        glowIntensity: 0,
        shadowElevation: 0,
        shadow: const [],
      ),
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 14),
        child: Material(
          color: Colors.transparent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              titleWidget ??
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
              const SizedBox(height: 16),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class CoolAppleDialogButton extends StatelessWidget {
  const CoolAppleDialogButton({
    super.key,
    required this.label,
    this.onPressed,
    this.primary = false,
    this.destructive = false,
    this.radius = 34,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;
  final double radius;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final background = primary
        ? scheme.primary
        : (dark
              ? Colors.white.withValues(alpha: .14)
              : Colors.white.withValues(alpha: .92));
    final foreground = primary
        ? scheme.onPrimary
        : destructive
        ? scheme.error
        : scheme.onSurface;
    return Material(
      color: background,

      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: 50,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 20, color: foreground),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CoolDialogActionSpec<T> {
  const CoolDialogActionSpec({
    required this.label,
    required this.value,
    this.primary = false,
    this.destructive = false,
    this.icon,
  });

  final String label;
  final T? value;
  final bool primary;
  final bool destructive;
  final IconData? icon;
}

Future<T?> showCoolRoundedDialog<T>({
  required BuildContext context,
  required String title,
  required Widget child,
  required List<CoolDialogActionSpec<T>> actions,
  double radius = 34,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'dialog',
    barrierColor: Colors.black.withValues(alpha: .45),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, _, __) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.viewInsetsOf(dialogContext).bottom + 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: CoolAppleDialogPanel(
              title: title,
              radius: radius,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  child,
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(
                          child: CoolAppleDialogButton(
                            label: actions[i].label,
                            icon: actions[i].icon,
                            primary: actions[i].primary,
                            destructive: actions[i].destructive,
                            radius: radius,
                            onPressed: () => Navigator.of(
                              dialogContext,
                            ).pop(actions[i].value),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: .96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}
