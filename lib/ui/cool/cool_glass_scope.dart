import 'package:flutter/widgets.dart';

import '../../controllers/theme_controller.dart';

class CqGlassScope extends InheritedNotifier<ThemeController> {
  const CqGlassScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static bool glassEnabledOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<CqGlassScope>();
    return scope?.notifier?.glassEnabled ??
        ThemeController.instance.glassEnabled;
  }
}
