import 'package:flutter/material.dart';

import '../../models/music_models.dart';

double? climaxStartFraction({
  required SongClimax? climax,
  required int durationMs,
}) {
  if (climax == null || !climax.isValid || durationMs <= 0) return null;
  final start = (climax.startTime.inMilliseconds / durationMs).clamp(0.0, 1.0);
  if (start <= 0 || start >= 1.0) return null;
  return start;
}

class ClimaxSliderTrackShape extends RoundedRectSliderTrackShape {
  const ClimaxSliderTrackShape({
    required this.climaxStart,
    required this.markerColor,
  });

  final double? climaxStart;
  final Color markerColor;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    if (sliderTheme.trackHeight == null || sliderTheme.trackHeight! <= 0) {
      return;
    }

    final canvas = context.canvas;
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final trackRadius = Radius.circular(trackRect.height / 2);
    final activePaint = Paint()
      ..color = ColorTween(
        begin: sliderTheme.disabledActiveTrackColor,
        end: sliderTheme.activeTrackColor,
      ).evaluate(enableAnimation)!;
    final inactivePaint = Paint()
      ..color = ColorTween(
        begin: sliderTheme.disabledInactiveTrackColor,
        end: sliderTheme.inactiveTrackColor,
      ).evaluate(enableAnimation)!;

    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, trackRadius),
      inactivePaint,
    );

    final start = climaxStart;
    if (start != null) {
      final markerWidth = (trackRect.height * 1.6).clamp(6.0, 9.0);
      final centerDx = (trackRect.left + start * trackRect.width).clamp(
        trackRect.left + markerWidth / 2,
        trackRect.right - markerWidth / 2,
      );
      final markerRect = Rect.fromCenter(
        center: Offset(centerDx, trackRect.center.dy),
        width: markerWidth,
        height: trackRect.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(markerRect, trackRadius),
        Paint()..color = markerColor,
      );
    }

    if (thumbCenter.dx > trackRect.left) {
      final activeRect = Rect.fromLTRB(
        trackRect.left,
        trackRect.top - additionalActiveTrackHeight / 2,
        thumbCenter.dx,
        trackRect.bottom + additionalActiveTrackHeight / 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          activeRect,
          Radius.circular((trackRect.height + additionalActiveTrackHeight) / 2),
        ),
        activePaint,
      );
    }
  }
}
