import 'package:flutter/material.dart';

double calculateMarqueeOffset({
  required double textWidth,
  required double availableWidth,
  required double progress,
}) {
  return LyricsKaraokeLine.calculateMarqueeOffset(
    textWidth: textWidth,
    availableWidth: availableWidth,
    progress: progress,
  );
}

class ProgressClipper extends CustomClipper<Rect> {
  const ProgressClipper({required this.progress, required this.textWidth});

  final double progress;
  final double textWidth;

  @override
  Rect getClip(Size size) {
    final clipWidth = (textWidth * progress.clamp(0.0, 1.0)).clamp(
      0.0,
      double.infinity,
    );
    return Rect.fromLTWH(0, -20.0, clipWidth, size.height + 40.0);
  }

  @override
  bool shouldReclip(covariant ProgressClipper oldClipper) {
    return oldClipper.progress != progress || oldClipper.textWidth != textWidth;
  }
}

typedef _ProgressClipper = ProgressClipper;

class LyricsKaraokeLine extends StatefulWidget {
  const LyricsKaraokeLine({
    super.key,
    required this.text,
    required this.fontSize,
    required this.playedColor,
    required this.unplayedColor,
    required this.progress,
    required this.availableWidth,
    this.alignment = TextAlign.center,
    this.textOpacity = 1.0,
    this.fontWeight = FontWeight.bold,
  });

  final String text;
  final double fontSize;
  final Color playedColor;
  final Color unplayedColor;
  final double progress;
  final double availableWidth;
  final TextAlign alignment;
  final double textOpacity;
  final FontWeight fontWeight;

  static double calculateMarqueeOffset({
    required double textWidth,
    required double availableWidth,
    required double progress,
  }) {
    if (textWidth <= availableWidth) {
      return 0.0;
    }
    final maxScroll = textWidth - availableWidth + 32.0;
    final clampedProgress = progress.clamp(0.0, 1.0);
    return -maxScroll * clampedProgress;
  }

  @override
  State<LyricsKaraokeLine> createState() => _LyricsKaraokeLineState();
}

class _LyricsKaraokeLineState extends State<LyricsKaraokeLine> {
  late TextPainter _textPainter;
  double _textWidth = 0.0;

  TextScaler _textScaler = TextScaler.noScaling;

  @override
  void initState() {
    super.initState();
    _initTextPainter();
  }

  void _initTextPainter() {
    _textPainter = TextPainter(
      text: TextSpan(
        text: widget.text,
        style: TextStyle(
          decoration: TextDecoration.none,
          fontSize: widget.fontSize,
          fontWeight: widget.fontWeight,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: _textScaler,
      maxLines: 1,
    )..layout();
    _textWidth = _textPainter.width;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scaler = MediaQuery.textScalerOf(context);
    if (scaler != _textScaler) {
      _textScaler = scaler;
      _textPainter.dispose();
      _initTextPainter();
    }
  }

  @override
  void didUpdateWidget(covariant LyricsKaraokeLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text ||
        widget.fontSize != oldWidget.fontSize ||
        widget.fontWeight != oldWidget.fontWeight) {
      _textPainter.dispose();
      _initTextPainter();
    }
  }

  @override
  void dispose() {
    _textPainter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final safeOpacity = widget.textOpacity.clamp(0.0, 1.0);

    final textWidth = _textWidth;
    final isOverflow = textWidth > widget.availableWidth;

    final baseShadow = Shadow(
      color: Colors.black.withValues(alpha: 0.30 * safeOpacity),
      blurRadius: 4,
      offset: const Offset(0, 1.5),
    );

    final strokeWidth = (widget.fontSize * 0.075).clamp(1.4, 3.2);

    Paint outlinePaintFor(Color color) {
      final hsl = HSLColor.fromColor(color);

      final outline = hsl
          .withLightness((hsl.lightness * 0.42).clamp(0.0, 1.0))
          .toColor()
          .withValues(alpha: color.a);
      return Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeJoin = StrokeJoin.round
        ..color = outline;
    }

    Widget lyricLayer(Color color) {
      final baseStyle = TextStyle(
        decoration: TextDecoration.none,
        fontSize: widget.fontSize,
        fontWeight: widget.fontWeight,
      );
      return Stack(
        fit: StackFit.passthrough,
        children: [
          Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: baseStyle.copyWith(
              foreground: outlinePaintFor(color),
              shadows: [baseShadow],
            ),
          ),

          Text(
            widget.text,
            maxLines: 1,
            softWrap: false,
            style: baseStyle.copyWith(color: color),
          ),
        ],
      );
    }

    final karaokeStack = Stack(
      fit: StackFit.loose,
      children: [
        lyricLayer(
          widget.unplayedColor.withValues(
            alpha: widget.unplayedColor.a * safeOpacity,
          ),
        ),

        ClipRect(
          clipper: _ProgressClipper(
            progress: widget.progress.clamp(0.0, 1.0),
            textWidth: textWidth,
          ),
          child: lyricLayer(
            widget.playedColor.withValues(
              alpha: widget.playedColor.a * safeOpacity,
            ),
          ),
        ),
      ],
    );

    if (isOverflow) {
      final scrollOffset = LyricsKaraokeLine.calculateMarqueeOffset(
        textWidth: textWidth,
        availableWidth: widget.availableWidth,
        progress: widget.progress,
      );

      return SizedBox(
        width: widget.availableWidth,
        height: _textPainter.height,
        child: ClipRect(
          child: Transform.translate(
            offset: Offset(scrollOffset, 0),
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              child: karaokeStack,
            ),
          ),
        ),
      );
    } else {
      final Alignment childAlignment = switch (widget.alignment) {
        TextAlign.left || TextAlign.start => Alignment.centerLeft,
        TextAlign.right || TextAlign.end => Alignment.centerRight,
        TextAlign.center || TextAlign.justify => Alignment.center,
      };

      return SizedBox(
        width: widget.availableWidth,
        child: Align(alignment: childAlignment, child: karaokeStack),
      );
    }
  }
}
