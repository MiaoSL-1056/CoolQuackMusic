import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import 'cool_widgets.dart';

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
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
}) {
  if (!ThemeController.instance.isCoolQuack) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      showDragHandle: showDragHandle,
      isScrollControlled: isScrollControlled,
      backgroundColor: backgroundColor,
      elevation: elevation,
      shape: shape,
      clipBehavior: clipBehavior,
      barrierColor: barrierColor,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      constraints: constraints,
      anchorPoint: anchorPoint,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      transitionAnimationController: transitionAnimationController,
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: false,
    isScrollControlled: isScrollControlled,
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
    builder: (sheetContext) =>
        CoolGlassSheet(child: Builder(builder: builder)),
  );
}
