import 'package:flutter/material.dart';

bool isFocusInsideInteractiveControl() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return isContextInsideInteractiveControl(context);
}

bool isContextInsideInteractiveControl(BuildContext context) {
  var interactive = false;
  context.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is EditableText ||
        widget is SelectableText ||
        widget is ButtonStyleButton ||
        widget is IconButton ||
        widget is RawMaterialButton ||
        widget is InkWell) {
      interactive = true;
      return false;
    }
    return true;
  });
  return interactive;
}

bool isFocusInsideScrollableRegion() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return isContextInsideScrollableRegion(context);
}

bool isContextInsideScrollableRegion(BuildContext context) {
  if (isContextInsideInteractiveControl(context)) return false;
  return Scrollable.maybeOf(context) != null;
}

bool scrollFocusedRegionByPage({required bool forward}) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  if (isContextInsideInteractiveControl(context)) return false;
  final scrollable = Scrollable.maybeOf(context);
  if (scrollable == null) return false;
  final position = scrollable.position;
  if (!position.hasContentDimensions || !position.hasViewportDimension) {
    return false;
  }
  final delta = position.viewportDimension * (forward ? 1 : -1);
  final target = (position.pixels + delta).clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if (target == position.pixels) return false;
  position.moveTo(
    target,
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOutCubic,
  );
  return true;
}

bool isImeComposingActive(TextEditingValue value) {
  final composing = value.composing;

  return composing.isValid && !composing.isCollapsed;
}

class GuardedCallbackAction<T extends Intent> extends Action<T> {
  GuardedCallbackAction({
    required this.desktop,
    required this.guard,
    required this.onInvoke,
  });

  final bool desktop;

  final bool Function(T intent) guard;

  final Object? Function(T intent) onInvoke;

  static const Object _yielded = 'yielded';

  @override
  Object? invoke(covariant T intent) {
    if (guard(intent)) return _yielded;
    return onInvoke(intent);
  }

  @override
  KeyEventResult toKeyEventResult(
    covariant T intent,
    covariant Object? invokeResult,
  ) {
    if (desktop && identical(invokeResult, _yielded)) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }
}
