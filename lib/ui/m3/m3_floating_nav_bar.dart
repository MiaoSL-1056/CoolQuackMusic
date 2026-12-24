import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../theme/squircle.dart';
import 'm3_home_bottom_search.dart';

/// 悬浮底栏（按设计稿 v9）。
///
/// 结构：白色胶囊（描边 + 选中胶囊）+ 右侧唱片。
/// - 选中胶囊由 [pageProgress] **逐帧驱动**（与页面滑动同一 notifier）：
///   点击、底栏拖动、整页拖动都实时跟随，不再等 `selectedIndex` 改变；
///   移动过程中胶囊横向弹性拉长，两端收回半宽；
/// - 松手后的回弹由上层（AppShell）的 `easeOutBack` 页面动画驱动，
///   这里只读进度，不维护第二套动画时间线；
/// - 无点击波纹（全用 GestureDetector，不用 InkWell）；
/// - 图标颜色、文字显隐/尺寸都按 pageProgress 插值，不再按
///   `selectedIndex` 硬切；
/// - 描边宽度与唱片进度环一致。
class M3FloatingNavBar extends StatefulWidget {
  const M3FloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.player,
    required this.onOpenPlayer,
    this.onDragStateChanged,
    this.onPageProgress,
    this.pageProgress,
    this.pageDragging = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final PlayerController player;
  final VoidCallback onOpenPlayer;

  /// 拖动开始/结束回调（用于联动隐藏其它浮层/停掉上层的页面动画）。
  final ValueChanged<bool>? onDragStateChanged;

  /// 拖动时把实时进度回调给上层，让整页跟着手指平移。
  final ValueChanged<double>? onPageProgress;

  /// 整页滑动时的实时进度（0=首页，1=我的）：底栏胶囊与文字据此同步。
  final ValueListenable<double>? pageProgress;

  /// 整页是否正在被拖动（保留给上层联动；胶囊始终跟随 pageProgress）。
  final bool pageDragging;

  static const double height = 64;
  static const double containerRadius = 32;

  /// 外框与唱片环同粗。
  static const double borderWidth = 3;
  static const double innerPadding = 4;
  static const double horizontalInset = 24;

  @override
  State<M3FloatingNavBar> createState() => _M3FloatingNavBarState();
}

class _M3FloatingNavBarState extends State<M3FloatingNavBar> {
  /// 底栏自身拖动状态。胶囊位置不存这里：一切以 pageProgress 为准。
  bool _dragging = false;

  /// 拖动起点对应的页面进度（0..1），用于计算位移阈值与目标页。
  double _dragStartProgress = 0;

  /// 拖动中的当前进度（pageProgress 为空时的兜底）。
  double _dragProgress = 0;

  double _startX = 0;
  double _half = 1;

  double get _selectedProgress => widget.selectedIndex.toDouble();

  double _fallbackProgress() {
    if (widget.pageProgress != null) return widget.pageProgress!.value;
    if (_dragging) return _dragProgress;
    return _selectedProgress;
  }

  void _onDragStart(DragStartDetails d) {
    _startX = d.localPosition.dx;
    // 以当前真实进度为起点：即使上一次切页动画还没结束，也不会跳回起点。
    final start = (widget.pageProgress?.value ?? _selectedProgress)
        .clamp(0.0, 1.0)
        .toDouble();
    setState(() {
      _dragging = true;
      _dragStartProgress = start;
      _dragProgress = start;
    });
    widget.onDragStateChanged?.call(true);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final dx = d.localPosition.dx - _startX;
    // 手指左滑（dx<0）→ 进度减小 → 首页；右滑 → 我的。
    final p = (_dragStartProgress + dx / _half).clamp(0.0, 1.0).toDouble();
    setState(() => _dragProgress = p);
    widget.onPageProgress?.call(p);
  }

  void _onDragEnd() {
    if (!_dragging) return;
    final p = _dragProgress;
    final moved = (p - _dragStartProgress).abs();
    // 位移超过 12% 屏宽即切页，否则弹回当前页。
    // 注意起点是「拖动开始时的真实进度」而不是 selectedIndex：动画中途
    // 抓住底栏也不会误切。
    final target = moved > .12 ? (p >= .5 ? 1 : 0) : _selectedProgress.round();
    setState(() => _dragging = false);
    widget.onDragStateChanged?.call(false);
    // 不在这里直接回写 pageProgress=target：上层会从当前位置弹性动画到
    // 目标页（包括同页松手的回弹），直接回写会把动画瞬移掉。
    widget.onSelected(target);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        M3FloatingNavBar.horizontalInset,
        0,
        M3FloatingNavBar.horizontalInset,
        26 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _half = constraints.maxWidth / 2;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: (_) => _onDragEnd(),
                  onHorizontalDragCancel: _onDragEnd,
                  onTapUp: (d) {
                    // 点按切换（无波纹）。点当前项也要回调：
                    // 上层用它实现「双击当前项 = 回顶刷新」。
                    final i = d.localPosition.dx < _half ? 0 : 1;
                    widget.onSelected(i);
                  },
                  child: _NavBarSurface(
                    scheme: scheme,
                    child: _buildTrack(scheme),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 16),
          // 唱片：与首页同款 64px（M3DiscWithProgress 与 MiniPlayer 共用
          // NowPlayingDisc，尺寸/玻璃盘/进度环完全一致）。
          M3DiscWithProgress(
            player: widget.player,
            onTap: widget.onOpenPlayer,
            size: M3FloatingNavBar.height,
          ),
        ],
      ),
    );
  }

  Widget _buildTrack(ColorScheme scheme) {
    final listener = widget.pageProgress;
    if (listener != null) {
      // 每一帧进度变化只重建胶囊 + 两个导航项，不动右侧唱片。
      return ValueListenableBuilder<double>(
        valueListenable: listener,
        builder: (context, progress, _) => _buildTrackContent(scheme, progress),
      );
    }
    return _buildTrackContent(scheme, _fallbackProgress());
  }

  Widget _buildTrackContent(ColorScheme scheme, double progress) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: _SelectedPill(
              progress: progress,
              dragging: _dragging || widget.pageDragging,
              color: scheme.primary,
              radius:
                  M3FloatingNavBar.containerRadius -
                  M3FloatingNavBar.borderWidth -
                  M3FloatingNavBar.innerPadding,
            ),
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < 2; i++)
              Expanded(
                child: _NavItem(
                  label: i == 0 ? '首页' : '我的',
                  icon: ThemeController.instance.isCoolQuack
                      ? (i == 0 ? LucideIcons.home : LucideIcons.user)
                      : (i == 0 ? Icons.home_outlined : Icons.person_outline),
                  // 0=首页（左），1=我的（右）。
                  weight: i == 0
                      ? (1 - progress).clamp(0.0, 1.0).toDouble()
                      : progress.clamp(0.0, 1.0).toDouble(),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 底栏容器：CoolQuack 主题下是半透明液态玻璃（模糊背景 + 白玻璃 + 无硬描边），
/// 默认主题保持原来的实色胶囊 + 描边。
class _NavBarSurface extends StatelessWidget {
  const _NavBarSurface({required this.scheme, required this.child});

  final ColorScheme scheme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cool = ThemeController.instance.isCoolQuack;
    final isDark = scheme.brightness == Brightness.dark;
    final innerRadius = BorderRadius.circular(
      M3FloatingNavBar.containerRadius -
          M3FloatingNavBar.borderWidth -
          M3FloatingNavBar.innerPadding,
    );
    // Salt/Liquid Glass 导航层：用真实液态玻璃组件（折射/模糊/高光/阴影）。
    if (cool) {
      return GlassContainer(
        useOwnLayer: true,
        allowElevation: true,
        glowIntensity: .35,
        height: M3FloatingNavBar.height,
        padding: EdgeInsets.zero,
        shape: const LiquidRoundedSuperellipse(
          borderRadius: M3FloatingNavBar.containerRadius,
        ),
        color: isDark
            ? Colors.white.withValues(alpha: .10)
            : Colors.white.withValues(alpha: .14),
        settings: const LiquidGlassSettings(
          thickness: 24,
          blur: 10,
          saturation: 1.6,
          chromaticAberration: .01,
          lightIntensity: .5,
          shadowElevation: 1.0,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(M3FloatingNavBar.innerPadding),
          // 选中块被裁在外框内连续曲率圆角里，满足同心圆角规则。
          child: ClipPath(
            clipper: ShapeBorderClipper(
              shape: RoundedSuperellipseBorder(borderRadius: innerRadius),
            ),
            child: child,
          ),
        ),
      );
    }
    return Container(
      height: M3FloatingNavBar.height,
      padding: const EdgeInsets.all(M3FloatingNavBar.innerPadding),
      decoration: ShapeDecoration(
        color: scheme.surface,
        shape: squircle(
          M3FloatingNavBar.containerRadius,
          side: BorderSide(
            color: scheme.outlineVariant,
            width: M3FloatingNavBar.borderWidth,
          ),
        ),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(
          shape: squircle(
            M3FloatingNavBar.containerRadius -
                M3FloatingNavBar.borderWidth -
                M3FloatingNavBar.innerPadding,
          ),
        ),
        child: child,
      ),
    );
  }
}

/// 选中胶囊：占半条宽，位置按 [progress] 实时插值（0=首页，1=我的）。
///
/// 移动过程中横向拉长（中段最多 +22%，两端收回半宽），形成橡皮筋观感；
/// 位置使用未 clamp 的 progress，上层 `easeOutBack` 的过冲会在这里表现为
/// 轻微的弹性回弹（被外框 ClipRRect 裁掉溢出部分）。
class _SelectedPill extends StatelessWidget {
  const _SelectedPill({
    required this.progress,
    required this.dragging,
    required this.color,
    required this.radius,
  });

  /// 0=首页（左），1=我的（右）；动画中允许略超出 [0,1]。
  final double progress;

  /// 是否由手指拖动（拖动时拉伸略收敛，避免贴手时过于夸张）。
  final bool dragging;

  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final half = c.maxWidth / 2;
        final t = progress.clamp(0.0, 1.0).toDouble();
        // 拱形拉伸：t=0/1 时为 0，t=0.5 时最大。
        final stretch = (dragging ? .18 : .22) * math.sin(math.pi * t);
        final width = half * (1 + stretch);
        final center = (progress + .5) * half;
        final left = center - width / 2;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: 0,
              width: width,
              height: c.maxHeight,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: color,
                  shape: squircle(radius),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 单个导航项：图标 + 文字，按权重（0..1）插值。
///
/// - 图标颜色在未选中的 `primary` 与选中的 `onPrimary` 之间渐变；
/// - 文字宽度/字号/透明度随权重平滑展开与收起，不再等 selectedIndex 硬切；
/// - 权重为 0 时不构建文字（保持「未选中只显示图标」的视觉与语义，也
///   避免 TalkBack/测试命中不可见的未选中文字）。
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.weight,
  });

  final String label;
  final IconData icon;

  /// 选中权重：1=完全选中，0=完全未选中。
  final double weight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final w = weight.clamp(0.0, 1.0).toDouble();
    final fg = Color.lerp(scheme.primary, scheme.onPrimary, w)!;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24 + 2 * w, color: fg),
          if (w > 0.001)
            // 文字裁切边缘用 ShaderMask 渐隐，避免半截文字生硬切断。
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.white,
                  Colors.white,
                  w >= 0.999 ? Colors.white : Colors.transparent,
                ],
                stops: [0.0, w >= 0.999 ? 1.0 : 0.82, 1.0],
              ).createShader(bounds),
              child: ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: w,
                  child: Opacity(
                    opacity: w,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: textTheme.titleMedium?.copyWith(
                          fontSize: 18 + 2 * w,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
