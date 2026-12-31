import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

enum InputMode { touch, keyboard, mouse }

class InputModeController extends ChangeNotifier {
  InputMode _mode = InputMode.touch;
  InputMode get mode => _mode;

  void update(InputMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
  }
}

class InputModeScope extends InheritedNotifier<InputModeController> {
  const InputModeScope({
    super.key,
    required InputModeController super.notifier,
    required super.child,
  });

  static InputModeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InputModeScope>()?.notifier;

  static bool isKeyboard(BuildContext context) =>
      maybeOf(context)?.mode == InputMode.keyboard;
}

class InputModeTracker extends StatefulWidget {
  const InputModeTracker({
    super.key,
    required this.controller,
    required this.child,
  });

  final InputModeController controller;
  final Widget child;

  @override
  State<InputModeTracker> createState() => _InputModeTrackerState();
}

class _InputModeTrackerState extends State<InputModeTracker> {
  void _handleKey(KeyEvent event) {
    if (event is KeyDownEvent) widget.controller.update(InputMode.keyboard);
  }

  void _handleDown(PointerDownEvent event) {
    final mode = event.kind == PointerDeviceKind.mouse
        ? InputMode.mouse
        : InputMode.touch;
    widget.controller.update(mode);
    if (mode == InputMode.touch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final primary = FocusManager.instance.primaryFocus;
        if (primary == null) return;

        if (primary.context?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
          return;
        }
        primary.unfocus(disposition: UnfocusDisposition.scope);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        _handleKey(event);
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _handleDown,
        child: widget.child,
      ),
    );
  }
}

class KeyboardFocusRing extends StatelessWidget {
  const KeyboardFocusRing({
    super.key,
    required this.focusNode,
    required this.child,
    this.radius = 12,
    this.inset = -2,
  });

  final FocusNode focusNode;
  final Widget child;
  final double radius;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final show = InputModeScope.isKeyboard(context);
    return AnimatedBuilder(
      animation: focusNode,
      builder: (context, child) {
        final hasFocus = focusNode.hasFocus && show;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            child!,
            if (hasFocus)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    margin: EdgeInsets.all(inset),
                    decoration: CqSquircleDecoration(
                      borderRadius: BorderRadius.circular(radius + 2),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      child: child,
    );
  }
}
