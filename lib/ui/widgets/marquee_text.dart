import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

/// 单行文字跑马灯（无缝循环）。
///
/// 实现：把**两份完全相同的文本并排**组成一条轨道，轨道总宽 = 2w
///（w 为单份文本宽）；动画从 0 平移到 -w（轨道的 -50%），此时第二份
/// 正好补到第一份的位置，随后瞬间回到 0——两份内容一致，回跳无接缝，
/// 因此是真正的无缝循环，而不是来回摆动。
///
/// 文本未溢出容器时静态显示，零动画开销。
class MarqueeText extends StatefulWidget {
  const MarqueeText({
    super.key,
    required this.textSpan,
    this.style,
    this.velocity = 30.0,
    this.pauseDuration = Duration.zero,
    this.curve = Curves.linear,
  });

  /// Convenience factory constructor for plain text strings.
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

  /// The text content to display, supporting rich styling.
  final InlineSpan textSpan;

  /// Optional text style merged with default text style.
  final TextStyle? style;

  /// Scroll speed in pixels per second.
  final double velocity;

  /// 保留参数以兼容既有调用；无缝循环不需要停顿。
  final Duration pauseDuration;

  /// 滚动曲线（默认匀速）。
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
    final effectiveStyle =
        widget.style != null ? defaultStyle.merge(widget.style) : defaultStyle;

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

        // 未溢出：静态文本，零动画开销。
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

        // 两份文本之间的空白间隔（约 3~4 个字的宽度）。
        const gap = 56.0;
        final cycle = textWidth + gap;

        // 走完「一份文本 + 间隔」所需时间（固定速度）。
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
            // deferToChild：无界高度场景（播放栏左区）不能取 biggest。
            fit: OverflowBoxFit.deferToChild,
            minWidth: cycle * 2,
            maxWidth: cycle * 2,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => Transform.translate(
                // 0 → -(w+gap)：第二份连同间隔一起就位时回跳，接缝处隔着
                // 一段空白，读起来是「播完一遍、空几格、再播一遍」。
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
