import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../form_factor.dart';
import '../pages/player_page.dart';

class PlayerPageRoute<T> extends PageRouteBuilder<T> {
  PlayerPageRoute({
    required WidgetBuilder builder,
    super.settings,
    this.morph,
    this.coolMorph = false,
    this.routeDrivenMorph = false,
  }) : super(
         opaque: false, // 关键：使底层页面保持渲染可见
         barrierColor: (coolMorph || routeDrivenMorph)
             ? Colors.transparent
             : Colors.black45,
         barrierDismissible: false,
         pageBuilder: (context, animation, secondaryAnimation) =>
             builder(context),
         transitionDuration: (coolMorph || routeDrivenMorph)
             ? const Duration(milliseconds: 220)
             : const Duration(milliseconds: 440),
         reverseTransitionDuration: (coolMorph || routeDrivenMorph)
             ? const Duration(milliseconds: 220)
             : const Duration(milliseconds: 340),
       );

  /// CQ 迷你播放器展开进度：0 = 胶囊，1 = 全屏播放页。
  final ValueNotifier<double>? morph;

  /// 由壳层胶囊亲手驱动展开时，路由只做轻量淡入，避免叠加第二种位移。
  final bool coolMorph;

  /// MD3 移动端：由路由入场动画驱动 [morph]，替代原来的上下滑入。
  /// 退场由 PlayerPage 自己的下拉/关闭弹簧驱动，路由反向不改写进度。
  final bool routeDrivenMorph;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (routeDrivenMorph) {
      final morph = this.morph;
      if (morph == null) return child;
      return _RouteDrivenMorph(
        animation: animation,
        morph: morph,
        child: child,
      );
    }
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return child;
    }
    if (coolMorph) {
      // 胶囊 morph 已驱动封面与控件位移，路由不再叠加淡入，避免虚空淡入。
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutQuint,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      key: const ValueKey('player-route-slide'),
      position: Tween<Offset>(
        begin: const Offset(0, .18),
        end: Offset.zero,
      ).animate(curved),
      child: ScaleTransition(
        scale: Tween<double>(begin: .94, end: 1).animate(curved),
        child: FadeTransition(
          opacity: Tween<double>(begin: .35, end: 1).animate(curved),
          child: child,
        ),
      ),
    );
  }

  /// 跨平台自适应打开播放页：PC 桌面端或车机横屏双拼模式走普通 MaterialPageRoute，移动端竖屏走 PlayerPageRoute
  static Future<T?> open<T>(
    BuildContext context, {
    required PlayerController player,
    required AuthController auth,
    ValueNotifier<double>? morph,
    bool coolMorph = false,
    VoidCallback? onMorphInterrupt,
  }) {
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final isCarMode = ThemeController.instance.carModeEnabled;
    // CQ 的普通页面处在壳层嵌套 Navigator 里，播放页必须推在根导航上，
    // 这样侧栏/底栏留在下层，退出播放页时能完整回到原位置。
    final navigator = ThemeController.instance.isCoolQuack
        ? Navigator.of(context, rootNavigator: true)
        : Navigator.of(context);

    if (isDesktopFormFactor || (landscape && isCarMode)) {
      return navigator.push<T>(
        DesktopPlayerPageRoute<T>(
          builder: (_) => PlayerPage(player: player, auth: auth),
        ),
      );
    }

    // MD3 移动端没有壳层胶囊进度可共享：给路由自己一份 morph，用同一套
    // 整页淡入/下拉收起动画，替代原先的上下滑入滑出。
    final useRouteDrivenMorph =
        morph == null &&
        !coolMorph &&
        !ThemeController.instance.isCoolQuack;
    ValueNotifier<double>? routeMorph;
    if (useRouteDrivenMorph) {
      routeMorph = ValueNotifier<double>(0.0);
    }
    final effectiveMorph = morph ?? routeMorph;
    final future = navigator.push<T>(
      PlayerPageRoute<T>(
        morph: effectiveMorph,
        coolMorph: coolMorph,
        routeDrivenMorph: useRouteDrivenMorph,
        builder: (_) => PlayerPage(
          player: player,
          auth: auth,
          morph: effectiveMorph,
          onMorphInterrupt: onMorphInterrupt,
        ),
      ),
    );
    if (routeMorph == null) return future;
    return future.whenComplete(routeMorph.dispose);
  }
}

/// 用路由自身入场动画推进播放页的 morph 进度；只在 push 时写入，
/// 避免 pop 方向把已经收起的页面重新淡回来。
class _RouteDrivenMorph extends StatefulWidget {
  const _RouteDrivenMorph({
    required this.animation,
    required this.morph,
    required this.child,
  });

  final Animation<double> animation;
  final ValueNotifier<double> morph;
  final Widget child;

  @override
  State<_RouteDrivenMorph> createState() => _RouteDrivenMorphState();
}

class _RouteDrivenMorphState extends State<_RouteDrivenMorph> {
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addListener(_onTick);
    _onTick();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _onTick();
  }

  @override
  void didUpdateWidget(covariant _RouteDrivenMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeListener(_onTick);
      widget.animation.addListener(_onTick);
    }
  }

  @override
  void dispose() {
    widget.animation.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    if (!mounted) return;
    if (_disableAnimations) {
      if (widget.morph.value != 1.0) widget.morph.value = 1.0;
      return;
    }
    final animation = widget.animation;
    if (animation.status == AnimationStatus.forward ||
        animation.status == AnimationStatus.completed) {
      widget.morph.value = Curves.easeOutCubic.transform(
        animation.value.clamp(0.0, 1.0),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// PC 桌面端/车机横屏的整屏播放页路由。
///
/// 与 [MaterialPageRoute] 渲染行为完全一致，仅增加可类型识别：桌面 Shell
/// 需要判断"根导航顶层是否是播放页"（如桌面歌词「更多设置」要先退出
/// 播放页，设置页才不会被整屏播放页盖住）。
class DesktopPlayerPageRoute<T> extends MaterialPageRoute<T> {
  DesktopPlayerPageRoute({required super.builder});
}

/// 根导航顶层若为播放页路由则将其退出。
///
/// 返回是否发生了退出。供"要推入内容区导航的整屏设置页"入口使用：
/// 播放页是根导航整屏路由，会盖住内层内容导航里的页面，先退出才能
/// 让设置页可见（桌面歌词悬浮窗/托盘的「更多设置」即此场景）。
bool popPlayerRouteIfTop(BuildContext context) {
  final rootNav = Navigator.of(context, rootNavigator: true);
  var topIsPlayer = false;
  // 仅访问栈顶路由做类型判断：谓词恒真 → 不触发任何真正 pop。
  rootNav.popUntil((route) {
    topIsPlayer = route is PlayerPageRoute || route is DesktopPlayerPageRoute;
    return true;
  });
  if (topIsPlayer) {
    rootNav.pop();
  }
  return topIsPlayer;
}
