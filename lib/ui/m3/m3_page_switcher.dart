import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 首页 ↔ 我的 的左右平移切换（两页首尾相接）。
///
/// 要求与实现：
/// - **左右平移**：不再是淡入，整页水平滑动。首页在左（index 0）、我在右
///   （index 1）；切到「我的」时容器整体左移一屏，于是「首页的右侧」与
///   「我的的左侧」在时间上首尾相接，像两张连续的纸。
/// - **非线性运动**：`easeInOutCubicEmphasized`（起步慢、中段快、收尾缓），
///   比线性更有重量感。
/// - **不影响标题与设置按钮**：页面内容自带页头，但本组件只负责内容区；
///   页头由各页面内部固定，平移时不会跟着跑（见 AppShell 的用法注释）。
/// - **反转方向同样生效**：从「我的」回「首页」时整体右移，方向相反。
class M3PageSwitcher extends StatefulWidget {
  const M3PageSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.progress,
  });

  final int index;
  final List<Widget> children;

  /// 可选：外部（AppShell 手势）驱动的实时进度 0..1。
  /// 非 null 时以它为准，实现「页面跟手」。
  final ValueListenable<double>? progress;

  @override
  State<M3PageSwitcher> createState() => _M3PageSwitcherState();
}

class _M3PageSwitcherState extends State<M3PageSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  );

  late final Animation<double> _pos = CurvedAnimation(
    parent: _controller,
    // M3 的 emphasized 曲线：起步缓、中段加速、收尾缓。
    curve: const Cubic(0.2, 0.0, 0.0, 1.0),
  );

  @override
  Widget build(BuildContext context) {
    // 用 Stack + AnimatedSlide：每页各自平移 ±1 屏宽。
    // 不用 Transform+OverflowBox（命中测试易错位，曾导致「我的」页点不动）。
    final external = widget.progress;
    if (external == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            IgnorePointer(
              ignoring: i != widget.index,
              child: AnimatedSlide(
                offset: widget.index == i
                    ? Offset.zero
                    : Offset(i < widget.index ? -1 : 1, 0),
                duration: const Duration(milliseconds: 380),
                curve: const Cubic(0.2, 0.0, 0.0, 1.0),
                child: widget.children[i],
              ),
            ),
        ],
      );
    }
    // 跟手模式：每页按 progress 实时平移。
    return ValueListenableBuilder<double>(
      valueListenable: external,
      builder: (context, p, _) => Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < widget.children.length; i++)
            // 完全离屏（|i-p| >= 1）时不绘制，省掉一页的整棵子树重绘。
            if ((i - p).abs() < 0.999)
              IgnorePointer(
                ignoring: i != widget.index,
                child: FractionalTranslation(
                  translation: Offset(i - p, 0),
                  child: RepaintBoundary(child: widget.children[i]),
                ),
              ),
        ],
      ),
    );
  }
}
