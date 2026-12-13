import 'package:flutter/material.dart';

/// 单行文字走马灯（无缝循环）。
///
/// 实现要点：
/// - 用**两份完全相同的文本并排**组成一条轨道，轨道总宽 = 2w（w 为单份文本宽）；
/// - 动画从 0 平移到 -w（即轨道的 -50%），此时第二份正好补到第一份的位置；
/// - 到达 -w 后**瞬间回到 0**——因为两份内容一致，回跳时视觉完全无缝；
/// - 文本未溢出容器时不滚动，静态显示。
///
/// 这样既没有「滚完露出一段空白」，也没有来回摆动。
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

        // 未溢出：静态显示，不滚动。
        if (textWidth <= available || textWidth <= 0) {
          _controller.stop();
          return Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: style,
          );
        }

        // 时长按固定速度算：走完一份文本宽度所需时间。
        final duration = Duration(
          milliseconds: (textWidth / widget.velocity * 1000)
              .round()
              .clamp(3000, 20000),
        );
        if (_controller.duration != duration) {
          _controller.duration = duration;
        }
        if (!_controller.isAnimating) {
          _controller.repeat();
        }

        final piece = SizedBox(
          width: textWidth,
          child: Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: style,
          ),
        );

        return ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Transform.translate(
              // 0 → -w：走到第二份就位时立刻回到 0（内容相同，无缝）。
              offset: Offset(-textWidth * _controller.value, 0),
              child: SizedBox(
                width: textWidth * 2,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [piece, piece],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
