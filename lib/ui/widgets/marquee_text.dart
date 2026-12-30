import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.textSpan,
    this.style,
    this.velocity = 30.0,
    this.pauseDuration = Duration.zero,
    this.curve = Curves.linear,
  });

  factory MarqueeText.text(
    String text, {
    Key? key,
    TextStyle? style,
    double velocity = 30.0,
    Duration pauseDuration = Duration.zero,
    Curve curve = Curves.linear,
  }) {
    return MarqueeText(
      key: key,
      textSpan: TextSpan(text: text),
      style: style,
      velocity: velocity,
      pauseDuration: pauseDuration,
      curve: curve,
    );
  }

  final InlineSpan textSpan;

  final TextStyle? style;

  final double velocity;

  final Duration pauseDuration;

  final Curve curve;

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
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
    final textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final textScaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    final defaultStyle = DefaultTextStyle.of(context).style;
    final effectiveStyle = widget.style != null
        ? defaultStyle.merge(widget.style)
        : defaultStyle;

    final InlineSpan measuredSpan;
    if (widget.textSpan is TextSpan) {
      final span = widget.textSpan as TextSpan;
      measuredSpan = TextSpan(
        text: span.text,
        children: span.children,
        style: span.style != null
            ? effectiveStyle.merge(span.style)
            : effectiveStyle,
        recognizer: span.recognizer,
        semanticsLabel: span.semanticsLabel,
      );
    } else {
      measuredSpan = TextSpan(
        style: effectiveStyle,
        children: [widget.textSpan],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;

        final painter = TextPainter(
          text: measuredSpan,
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: 1,
        )..layout();
        final textWidth = painter.width.ceilToDouble();
        painter.dispose();

        if (availableWidth.isInfinite ||
            textWidth <= availableWidth ||
            textWidth <= 0) {
          if (_controller.isAnimating) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _controller.isAnimating) _controller.stop();
            });
          }
          return Text.rich(
            widget.textSpan,
            style: widget.style,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
          );
        }

        const gap = 56.0;
        final cycle = textWidth + gap;

        final velocity = widget.velocity > 0 ? widget.velocity : 30.0;
        final duration = Duration(
          milliseconds: (cycle / velocity * 1000).round().clamp(2000, 20000),
        );
        if (_controller.duration != duration) {
          _controller.duration = duration;
        }
        if (!_controller.isAnimating) {
          _controller.repeat();
        }

        final piece = SizedBox(
          width: textWidth,
          child: Text.rich(
            widget.textSpan,
            style: widget.style,
            maxLines: 1,
            softWrap: false,
          ),
        );
        const spacer = SizedBox(width: gap);

        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.centerLeft,

            fit: OverflowBoxFit.deferToChild,
            minWidth: cycle * 2,
            maxWidth: cycle * 2,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => Transform.translate(
                offset: Offset(-cycle * _controller.value, 0),
                child: child,
              ),
              child: SizedBox(
                width: cycle * 2,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [piece, spacer, piece, spacer],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
