import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import 'm3_home_bottom_search.dart';

/// 悬浮底栏（按设计稿 v9）。
///
/// 结构：白色胶囊（描边 + 选中胶囊）+ 右侧唱片。
/// - 选中胶囊在两项之间**跟手滑动**：手指拖动条栏时，胶囊随位移实时移动，
///   松手按弹簧曲线落定，并切换页面；
/// - 无点击波纹（全用 GestureDetector，不用 InkWell）；
/// - 图标与文字在各自半区内居中，未选中只显示图标；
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

  /// 拖动开始/结束回调（用于联动隐藏其它浮层）。
  final ValueChanged<bool>? onDragStateChanged;

  /// 拖动时把实时进度回调给上层，让整页跟着手指平移。
  final ValueChanged<double>? onPageProgress;

  /// 整页滑动时的实时进度（0=首页，1=我的）：底栏胶囊据此同步移动。
  final ValueListenable<double>? pageProgress;

  /// 整页是否正在被拖动：为 true 时胶囊也跟手（不做动画），
  /// 否则会出现「页面已经滑过去了，胶囊过一会儿才跟上来」。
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
  /// 手指拖动产生的额外进度（-1..1）。
  double _drag = 0;
  bool _dragging = false;
  double _startX = 0;
  double _half = 1;

  bool get _busy => _dragging;
  double get _effectiveProgress => _drag;

  void _onDragStart(DragStartDetails d) {
    _startX = d.localPosition.dx;
    setState(() {
      _dragging = true;
      _dragTarget = widget.selectedIndex.toDouble();
      _dragPx = 0;
    });
    widget.onDragStateChanged?.call(true);
  }

  /// 拖动中的实时「页面进度」0..1（0=首页，1=我的）。
  double _dragTarget = 0;

  /// 拖动中胶囊的像素位移（跟手）。
  double _dragPx = 0;

  @override
  void initState() {
    super.initState();
    widget.pageProgress?.addListener(_onExternalProgress);
  }

  @override
  void didUpdateWidget(M3FloatingNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageProgress != widget.pageProgress) {
      oldWidget.pageProgress?.removeListener(_onExternalProgress);
      widget.pageProgress?.addListener(_onExternalProgress);
    }
  }

  @override
  void dispose() {
    widget.pageProgress?.removeListener(_onExternalProgress);
    super.dispose();
  }

  void _onExternalProgress() {
    if (mounted) setState(() {});
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final dx = d.localPosition.dx - _startX;
    setState(() {
      // 胶囊直接跟手位移（与手指同向，允许超出外框，不再 clamp）。
      // 胶囊直接跟手（与手指同向）。
      _dragPx = dx;
      // 手指左滑（dx<0）→ 选中块向左 → 落到「首页」；右滑 → 「我的」。
      // 即：进度 = 起点 + dx/半宽（与胶囊位移同向）。
      _dragTarget =
          (widget.selectedIndex + dx / _half).clamp(0.0, 1.0);
    });
    widget.onPageProgress?.call(_dragTarget);
  }

  void _onDragEnd() {
    if (!_dragging) return;
    final p = _dragTarget;
    final start = widget.selectedIndex.toDouble();
    setState(() {
      _dragging = false;
      _dragPx = 0;
    });
    widget.onDragStateChanged?.call(false);
    // 位移超过 1/4 屏宽即切页，否则弹回原位（由上层动画负责回弹）。
    final target = (p - start).abs() > .12 ? (p >= .5 ? 1 : 0) : start.toInt();
    widget.onSelected(target);
    widget.onPageProgress?.call(target.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        M3FloatingNavBar.horizontalInset,
        0,
        M3FloatingNavBar.horizontalInset,
        26,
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
                  child: Container(
                    height: M3FloatingNavBar.height,
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(
                        M3FloatingNavBar.containerRadius,
                      ),
                      // 与右侧唱片进度环同粗同色。
                      border: Border.all(
                        color: scheme.outlineVariant,
                        width: M3FloatingNavBar.borderWidth,
                      ),
                    ),
                    padding: const EdgeInsets.all(
                      M3FloatingNavBar.innerPadding,
                    ),
                    // 选中块被裁在外框内圆角里：边界以外框为准，
                    // 拖到端点时也不会出现竖直的直角边。
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        M3FloatingNavBar.containerRadius -
                            M3FloatingNavBar.borderWidth -
                            M3FloatingNavBar.innerPadding,
                      ),
                      child: Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: _SelectedPill(
                              progress: widget.pageProgress != null
                                  ? (widget.pageProgress!.value)
                                  : widget.selectedIndex.toDouble(),
                              dragPx: _busy ? _dragPx : 0,
                              animating: !_busy && !widget.pageDragging,
                              color: scheme.primary,
                              radius: M3FloatingNavBar.containerRadius -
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
                                  icon: i == 0
                                      ? Icons.home_outlined
                                      : Icons.person_outline,
                                  selected: widget.selectedIndex == i,
                                ),
                              ),
                          ],
                        ),
                      ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 16),
          // 唱片：恢复原始样式（不额外加框）。
          M3DiscWithProgress(
            player: widget.player,
            onTap: widget.onOpenPlayer,
            size: M3FloatingNavBar.height,
          ),
        ],
      ),
    );
  }
}

/// 选中胶囊：占半条宽，位置在 0（首页）与 1（我的）之间插值。
///
/// 拖动时用 [Duration.zero] 跟手；松手后由 [animating] 打开弹簧过渡。
class _SelectedPill extends StatelessWidget {
  const _SelectedPill({
    required this.progress,
    required this.dragPx,
    required this.animating,
    required this.color,
    required this.radius,
  });

  /// 0=首页（左），1=我的（右）。
  final double progress;

  /// 拖动中额外的手指位移（像素，跟手）。
  final double dragPx;
  final bool animating;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final half = c.maxWidth / 2;
        final t = progress.clamp(0.0, 1.0);
        final shift = dragPx;
        return Stack(
          children: [
            AnimatedPositioned(
              duration: animating
                  ? const Duration(milliseconds: 320)
                  : Duration.zero,
              curve: const Cubic(0.18, 0.89, 0.32, 1.18),
              left: t * half + shift,
              top: 0,
              width: half,
              height: c.maxHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 单个导航项：图标 + （选中时）文字，整体在半区内居中。
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.selected,
  });

  final String label;
  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final fg = selected ? scheme.onPrimary : scheme.primary;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: fg),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: selected
                ? Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: textTheme.titleMedium?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
