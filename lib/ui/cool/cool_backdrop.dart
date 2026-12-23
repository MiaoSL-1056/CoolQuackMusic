import 'package:flutter/material.dart';

/// CoolQuack 全局底色与柔和光斑。
///
/// 页面路由会各自包一层 [CoolBackdrop]，这样透明页面在推入/推出时也有
/// 自己的不透明底，不会把上一层页面透出来造成“两个界面重合”。背景层
/// 不随玻璃开关变化：关闭折射后仍然需要彩色底来显示磨砂玻璃。
class CoolBackdrop extends StatelessWidget {
  const CoolBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? Colors.black : const Color(0xFFF4F6FB),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -120,
            right: -90,
            child: _CoolBlob(
              size: 300,
              color: scheme.primary.withValues(alpha: dark ? .42 : .30),
            ),
          ),
          Positioned(
            top: 260,
            left: -140,
            child: _CoolBlob(
              size: 340,
              color: scheme.tertiary.withValues(alpha: dark ? .34 : .26),
            ),
          ),
          Positioned(
            bottom: -160,
            right: -120,
            child: _CoolBlob(
              size: 380,
              color: scheme.secondary.withValues(alpha: dark ? .30 : .22),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _CoolBlob extends StatelessWidget {
  const _CoolBlob({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
        child: SizedBox.square(dimension: size),
      ),
    );
  }
}
