import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../form_factor.dart';
import '../pages/player_page.dart';

class PlayerPageRoute<T> extends PageRouteBuilder<T> {
  PlayerPageRoute({
    required WidgetBuilder builder,
    this.origin,
    super.settings,
  }) : super(
          opaque: false, // 关键：使底层页面保持渲染可见
          barrierColor: Colors.black45, // 类似 QQ 音乐轻微压暗
          barrierDismissible: false,
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionDuration: const Duration(milliseconds: 300),
          reverseTransitionDuration: const Duration(milliseconds: 300),
        );

  /// CQ 下胶囊所在屏幕矩形；打开/关闭时整页从这个矩形展开/收回。
  final Rect? origin;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    // 转场期间整页包 RepaintBoundary：口播/歌词/进度等高频重建不连带整页。
    final boundary = RepaintBoundary(child: child);
    final slide = SlideTransition(
      key: const ValueKey('player-route-slide'),
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(curved),
      child: boundary,
    );
    if (!ThemeController.instance.isCoolQuack) return slide;

    // CQ 展开：底栏整框「展开」成播放页。不缩放整页内容（避免压缩/变形），
    // 而是让可视窗口（圆角框）从底部胶囊矩形连续长大到全屏，页面内容按
    // 全尺寸从底部逐渐露出；同时用透明度让底栏与新页面交叉过渡，封面再由
    // Hero 穿插飞到播放页封面。
    final screen = MediaQuery.sizeOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final from =
        origin ??
        Rect.fromLTWH(
          12,
          screen.height - bottomInset - 12 - 64,
          screen.width - 24,
          64,
        );
    final to = Offset.zero & screen;
    return AnimatedBuilder(
      animation: curved,
      child: boundary,
      builder: (context, child) {
        // CQ 收起：直接照搬 MD3 的整页下滑（同一个 SlideTransition /
        // Tween / 曲线 / 时长），不再走 FractionalTranslation 或 ClipPath。
        if (animation.status == AnimationStatus.reverse) {
          return slide;
        }
        final t = curved.value.clamp(0.0, 1.0);
        final rect = Rect.lerp(from, to, t)!;
        final opacity = Curves.easeInOut.transform(t);
        return Opacity(
          opacity: opacity,
          child: ClipPath(
            clipper: _CqCapsuleRevealClipper(
              rect: rect,
              radius: 32 * (1 - t),
            ),
            child: child,
          ),
        );
      },
    );
  }

  /// 手势下拉关闭时把当前拖动比例写入路由动画，让反向收起来接续拖动
  /// 位置：动画值 1 = 页面在原位、0 = 完全滑出屏幕。
  ///
  /// 不接续的话，往下拖了半屏松手时页面会先瞬移回原位再重新滑出（视觉
  /// 上就是「收起时抽搐一下」）。拖拽关闭路径在 [_PlayerBodyState]。
  void primeDismissFromDrag(double progress) {
    final c = controller;
    if (c == null) return;
    final value = 1.0 - progress.clamp(0.0, 1.0);
    // 不能直接写 0：动画会瞬间结束，没有任何收尾过渡。
    c.value = value <= 0.0 ? 0.001 : value;
  }

  /// 跨平台自适应打开播放页：PC 桌面端或车机横屏双拼模式走普通 MaterialPageRoute，移动端竖屏走 PlayerPageRoute
  static Future<T?> open<T>(
    BuildContext context, {
    required PlayerController player,
    required AuthController auth,
    Rect? origin,
  }) {
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final isCarMode = ThemeController.instance.carModeEnabled;
    // CQ 的普通页面处在壳层嵌套 Navigator 里，播放页必须推在根导航上：
    // 这样侧栏/底栏留在下层，播放页切换时底栏还能作为展开动画的起点。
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
    return navigator.push<T>(
      PlayerPageRoute(
        origin: origin,
        builder: (_) => PlayerPage(player: player, auth: auth),
      ),
    );
  }
}

class _CqCapsuleRevealClipper extends CustomClipper<Path> {
  const _CqCapsuleRevealClipper({required this.rect, required this.radius});

  final Rect rect;
  final double radius;

  @override
  Path getClip(Size size) {
    final rounded = rect.shift(Offset.zero);
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          rounded,
          Radius.circular(radius.clamp(0.0, 32.0)),
        ),
      );
  }

  @override
  bool shouldReclip(_CqCapsuleRevealClipper oldClipper) =>
      oldClipper.rect != rect || oldClipper.radius != radius;
}

/// PC 桌面端/车机横屏的整屏播放页路由。
///
/// 与 [MaterialPageRoute] 渲染行为完全一致，仅增加可类型识别：桌面 Shell
/// 需要判断"根导航顶层是否是播放页"（如桌面歌词「更多设置」要先退出
/// 播放页，设置页才不会被整屏播放页盖住）。
class DesktopPlayerPageRoute<T> extends MaterialPageRoute<T> {
  DesktopPlayerPageRoute({required super.builder});

  /// 手势下拉关闭时把拖动比例写入路由动画（含义同 [PlayerPageRoute.primeDismissFromDrag]）。
  void primeDismissFromDrag(double progress) {
    final c = controller;
    if (c == null) return;
    final value = 1.0 - progress.clamp(0.0, 1.0);
    c.value = value <= 0.0 ? 0.001 : value;
  }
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
