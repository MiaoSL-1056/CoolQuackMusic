import 'package:flutter/material.dart';

/// 单行文字走马灯：文本超出可用宽度时循环滚动，未超出时静止。
class M3MarqueeText extends StatefulWidget {
  const M3MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.velocity = 24,
  });

  final String text;
  final TextStyle? style;

  /// 滚动速度（逻辑像素/秒）。
  final double velocity;

  @override
  State<M3MarqueeText> createState() => _M3MarqueeTextState();
}

class _M3MarqueeTextState extends State<M3MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final style = widget.style ?? DefaultTextStyle.of(context).style;
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
        )..layout();
        final textWidth = painter.width;
        final available = constraints.maxWidth;
        final overflow = textWidth > available;
        if (!overflow) {
          _controller.stop();
          return Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: style,
          );
        }
        final distance = textWidth - available + 24;
        final duration = Duration(
          milliseconds: (distance / widget.velocity * 1000).round().clamp(2000, 12000),
        );
        if (_controller.duration != duration) {
          _controller.duration = duration;
        }
        if (!_controller.isAnimating) {
          // 单向循环：滚到尾部后停顿一下再从头部开始。
          _controller.repeat();
        }
        return ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => Transform.translate(
              offset: Offset(-distance * _controller.value, 0),
              child: child,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.text,
                maxLines: 1,
                softWrap: false,
                style: style,
              ),
            ),
          ),
        );
      },
    );
  }
}
