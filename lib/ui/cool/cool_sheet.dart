import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import '../theme/squircle.dart';
import 'cool_theme.dart';
import 'cool_widgets.dart';

/// CQ 弹窗统一圆角：与 iOS 玻璃弹窗（在线导入）面板一致。
///
/// 弹窗内按钮距面板边缘 [cqDialogActionInset]，因此按钮圆角取
/// `面板圆角 - 内边距`，两者同心，按钮边线才会与面板边线平行。
const double cqDialogCornerRadius = 34;
const double cqDialogActionInset = 16;
const double cqDialogActionRadius =
    cqDialogCornerRadius - cqDialogActionInset;

/// CQ 统一的底部弹层入口：MD3 原样调用 `showModalBottomSheet`，CQ 则换成
/// 悬浮圆角玻璃片（内容自带 SafeArea 与滚动）。调用方原有的背景/圆角在 CQ
/// 下被忽略，其余参数（是否滚动控制、拖拽、约束等）照常生效。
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
  // 底部弹层统一抬高最大高度：默认 9/16 在内容多/字体大时很憋屈。
  // 仍保留约 12dp 顶部余量，避免贴到状态栏；调用方显式传 constraints
  // 时尊重调用方。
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
      shape: shape,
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
    constraints: effectiveConstraints,
    anchorPoint: anchorPoint,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    builder: (sheetContext) =>
        CoolGlassSheet(child: Builder(builder: builder)),
  );
}

/// CQ 统一弹窗：圆角与底部玻璃弹层一致（28），内部选项统一为大按钮。
Future<T?> showCoolDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  if (!ThemeController.instance.isCoolQuack) {
    return showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      builder: (dialogContext) =>
          Dialog(child: Builder(builder: (ctx) => builder(ctx))),
    );
  }
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: .26),
    transitionDuration: const Duration(milliseconds: 220),
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: builder(dialogContext),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: .94, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// CQ 弹窗内容底板：与玻璃弹层同圆角、统一大按钮。
class CoolDialogPanel extends StatelessWidget {
  const CoolDialogPanel({
    super.key,
    required this.title,
    required this.children,
    this.maxWidth = 420,
  });

  final String title;
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 14),
        ...children,
      ],
    );
    // CQ 弹窗与「在线导入」共用同一套液态玻璃：透明、可折射背后页面，
    // 不再是 MD3 白底卡片。
    if (ThemeController.instance.isCoolQuack) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: CoolGlassPanel(
          radius: cqDialogCornerRadius,
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: content,
        ),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: dark ? CoolPalette.darkSurface : CoolPalette.lightSurface,
          shape: squircle(cqDialogCornerRadius),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .26),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: squircle(cqDialogCornerRadius)),
          child: Material(
            color: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// 弹窗/设置大按钮：统一 [cqDialogActionRadius] 圆角，与 CQ 弹窗同心。
class CoolDialogButton extends StatelessWidget {
  const CoolDialogButton({
    super.key,
    required this.label,
    this.subtitle,
    this.onPressed,
    this.primary = false,
    this.destructive = false,
    this.icon,
  });

  final String label;

  /// 可选的第二行说明（例如下载音质各档差异），不传时按钮保持单行 50 高。
  final String? subtitle;
  final VoidCallback? onPressed;
  final bool primary;
  final bool destructive;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final background = primary
        ? scheme.primary
        : (dark ? Colors.white.withValues(alpha: .08) : scheme.surface);
    final foreground = primary
        ? scheme.onPrimary
        : destructive
        ? scheme.error
        : scheme.onSurface;
    return Material(
      color: background,
      shape: squircle(cqDialogActionRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: subtitle == null ? 0 : 10,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: foreground),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: foreground.withValues(alpha: .68),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
