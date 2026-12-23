import 'package:flutter/widgets.dart';

import '../../controllers/theme_controller.dart';

/// 把液态玻璃开关的状态作为 InheritedNotifier 下发给所有路由页面。
///
/// 只依赖 MaterialApp 的 ThemeData 重建是不够的：已经压栈的路由不会因为
/// 主题数据相等而重新 build，导致开关切换后某些页面仍显示旧玻璃。这里
/// 让组件依赖这个 scope，切换开关时所有正在显示的玻璃同步刷新。
class CqGlassScope extends InheritedNotifier<ThemeController> {
  const CqGlassScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static bool glassEnabledOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<CqGlassScope>();
    return scope?.notifier?.glassEnabled ??
        ThemeController.instance.glassEnabled;
  }
}
