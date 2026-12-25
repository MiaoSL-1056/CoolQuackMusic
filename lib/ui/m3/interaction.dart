import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// 全仓库交互反馈的统一入口（M3 state layer / ripple / 焦点规则）。
///
/// 目标（对应验收项「蓝色框闪烁修复」）：
/// 1. **取消一切「非键盘」的焦点高亮**：触摸/鼠标点击后组件不保留焦点
///    （`canRequestFocus` 仍为 true，键盘 Tab 照常可达），从而不会出现
///    「点一下冒出一圈方框」的现象；
/// 2. **只在键盘/读屏路径显示焦点环**：通过 [InputModeScope] 判断当前
///    输入方式，只在 [InputMode.keyboard] 时绘制焦点圆角描边；
/// 3. ripple 统一用 M3 `InkSparkle`（Android 的 M3 默认水波纹），
///    state layer 透明度使用 M3 规范值（hover 8% / focus 10% /
    ///    pressed 10% / dragged 16%），不再各处手写 `.08/.10/.12`；
/// 4. `splashColor`/`highlightColor` 一律走 color role，禁止写死颜色；
/// 5. `highlight`（点击瞬间整圈底色闪一下）统一关掉——它就是「点了闪一下」
///    的来源，改由 ripple 承担按压反馈。
///
/// 关于「蓝色框」的两类来源：
/// - Web/桌面宿主：浏览器默认 `:focus-visible` outline（本仓库是 Flutter
///   原生渲染，无 HTML，不在 Android 上出现）；
/// - Android 原生：Flutter 的 `Focus` 默认 `highlightStrategy =
///   automaticallyInvertColors`，以及各组件默认 `focusColor`，在点击时
///   也可能画出焦点色高亮（Material 默认焦点色在部分主题下偏蓝）。
///   本文件与 [M3Theme] 一起把两类来源都收口。
enum InputMode { touch, keyboard, mouse }

/// 记录最近一次输入方式，供焦点环只在键盘路径显示。
///
/// 实现方式：在最外层包一层 `Focus(onKeyEvent)` 监听按键 → 切到 keyboard；
/// `Listener(onPointerDown)` 按 `kind` 区分触摸/鼠标 → 切回对应模式。
/// 不用 `FocusManager` 的私有回调，避免依赖未公开 API。
class InputModeController extends ChangeNotifier {
  InputMode _mode = InputMode.touch;
  InputMode get mode => _mode;

  void update(InputMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
  }
}

/// 把 [InputModeController] 放到 widget 树里。
class InputModeScope extends InheritedNotifier<InputModeController> {
  const InputModeScope({
    super.key,
    required InputModeController super.notifier,
    required super.child,
  });

  static InputModeController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InputModeScope>()?.notifier;

  /// 当前是否键盘路径（无 scope 时返回 false → 不画焦点环，最保守）。
  static bool isKeyboard(BuildContext context) =>
      maybeOf(context)?.mode == InputMode.keyboard;
}

/// 挂在应用根部：收集输入方式 + 拦截触摸点击后「焦点不留在被点组件上」。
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
      // 触摸点按后不让组件长期保留「焦点态」：焦点保留是蓝色框/焦点色
      // 在点击后持续显示的直接原因。键盘用户不经过这条路径，不受影响。
      // 延迟到本轮手势结束（ripple 仍在播放），下一帧再清，避免打断
      // 正在进行的 InkWell 高亮。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final primary = FocusManager.instance.primaryFocus;
        if (primary == null) return;
        // 绝不能吞掉输入框的焦点：TextField 的 tap 在 pointer down 之后
        // 才请求焦点，如果这里无差别 unfocus，第一次点击会被立刻清掉，
        // 用户必须再点一次（登录框/搜索框的「两下才弹出键盘」根因）。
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

/// 焦点环：只在键盘路径显示（放在 `Material` 之上，避免被 clip 掉）。
///
/// [radius] 必须与所在组件的 M3 形状一致（shape scale 见 [M3Shape]），
/// 这样焦点环与圆角贴合，不会出现「方框套圆角」的廉价感。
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
