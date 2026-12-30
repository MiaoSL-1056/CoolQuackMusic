import 'package:flutter/material.dart';

class M3MarqueeText extends StatefulWidget {
  const M3MarqueeText({
    super.key,
    required this.text,
    this.style,
    this.velocity = 24,
  });

  final String text;
  final TextStyle? style;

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

        if (textWidth <= available || textWidth <= 0) {
          _controller.stop();
          return Text(widget.text, maxLines: 1, softWrap: false, style: style);
        }

        final duration = Duration(
          milliseconds: (textWidth / widget.velocity * 1000).round().clamp(
            3000,
            20000,
          ),
        );
        if (_controller.duration != duration) {
          _controller.duration = duration;
        }
        if (!_controller.isAnimating) {
          _controller.repeat();
        }

        final piece = SizedBox(
          width: textWidth,
          child: Text(widget.text, maxLines: 1, softWrap: false, style: style),
        );

        return ClipRect(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => Transform.translate(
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
