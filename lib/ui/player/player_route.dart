import 'dart:math' as math;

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
          reverseTransitionDuration: const Duration(milliseconds: 220),
        );

  /// CQ 下胶囊所在屏幕矩形；打开时整页从这个矩形展开。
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
    final isCq = ThemeController.instance.isCoolQuack;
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
    final position = PlayerSlidePosition(
      animation,
      // CQ 展开走裁剪揭示（不位移）；收起与 MD3 双向都走整页位移。
      revealOnForward: isCq,
    );

    // 固定层级 ClipPath → SlideTransition → RepaintBoundary → 页面。
    // 旧实现在「展开(ClipPath/Opacity)」与「收起(SlideTransition)」之间
    // 切换 widget 类型：切换帧整棵子树被卸载重建（State 丢失 + 首帧重绘），
    // 观感就是收起时闪好几次。现在无论哪个阶段都只改参数、不换结构。
    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final reveal =
            isCq && animation.status != AnimationStatus.reverse && t < 0.999;
        CustomClipper<Path>? clipper;
        if (reveal) {
          final eased = Curves.easeOutCubic.transform(t);
          final rect = Rect.lerp(from, to, eased)!;
          clipper = _CqCapsuleRevealClipper(
            rect: rect,
            radius: 32 * (1 - eased),
          );
        }
        return ClipPath(
          clipper: clipper,
          child: SlideTransition(
            key: const ValueKey('player-route-slide'),
            position: position,
            child: child,
          ),
        );
      },
    );
  }

  /// 手势下拉关闭时把当前拖动比例写入路由动画，让反向收起来接续拖动
  /// 位置：动画值 1 = 页面在原位、0 = 完全滑出屏幕（位移按收起曲线反解）。
  ///
  /// 不接续的话，往下拖了半屏松手时页面会先瞬移回原位再重新滑出（视觉
  /// 上就是「收起时抽搐一下」）。拖拽关闭路径在 [_PlayerBodyState]。
  void primeDismissFromDrag(double progress) {
    final c = controller;
    if (c == null) return;
    final value = PlayerSlidePosition.valueForDismissProgress(progress);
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

/// 播放页转场位移：按方向使用不同曲线。
///
/// - 展开（MD3）：`1 - easeOutCubic(t)`（减速落位，滑入感自然）；
/// - CQ 展开：不位移（外层用裁剪窗口从胶囊矩形揭示整页）；
/// - 收起：`easeOutCubic(1 - t)`，即位移进度一开始就快速推进、末端收住。
///   此前收起用 `1 - easeOutCubic(t)`（easeOut 反放）：前 90% 时间只走
///   27%、最后一瞬才滑走，看起来就是「拖沓 → 突然闪走」。
class PlayerSlidePosition extends Animation<Offset>
    with AnimationWithParentMixin<double> {
  PlayerSlidePosition(this.parent, {this.revealOnForward = false});

  @override
  final Animation<double> parent;

  /// CQ：正向（展开）阶段不位移，由外层 ClipPath 做胶囊揭示。
  final bool revealOnForward;

  /// 收起位移（t 从 1 → 0 时 dy 从 0 → 1）：二次 easeOut。
  ///
  /// 用 `1 - t²`（easeOutQuad）而不是 easeOutCubic：两者观感都是「快速离开、
  /// 平滑收住」，但二次曲线有解析反函数，拖拽松手接续时能把位移比例精确
  /// 换算回动画值（零跳变）。贝塞尔型曲线只能数值反解，端点附近还受浮点
  /// 精度影响。
  static double dismissOffsetForValue(double t) {
    final clamped = t.clamp(0.0, 1.0);
    return 1.0 - clamped * clamped;
  }

  /// 收起位移的反函数：给定位移比例求对应路由动画值（供拖拽松手接续）。
  static double valueForDismissProgress(double progress) {
    final target = progress.clamp(0.0, 1.0);
    // 1 - t² = target → t = sqrt(1 - target)
    return math.sqrt((1.0 - target).clamp(0.0, 1.0));
  }

  @override
  Offset get value {
    final t = parent.value.clamp(0.0, 1.0);
    final reverse = parent.status == AnimationStatus.reverse;
    if (revealOnForward && !reverse) return Offset.zero;
    final dy = reverse
        ? dismissOffsetForValue(t)
        : 1.0 - Curves.easeOutCubic.transform(t);
    return Offset(0, dy);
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
