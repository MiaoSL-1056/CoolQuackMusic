import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show immutable;

@immutable
class BackgroundCrop {
  const BackgroundCrop({this.focusX = 0.5, this.focusY = 0.5, this.zoom = 1});

  static const BackgroundCrop center = BackgroundCrop();

  static const double minZoom = 1;
  static const double maxZoom = 3;

  final double focusX;
  final double focusY;

  final double zoom;

  bool get isDefault =>
      focusX == center.focusX && focusY == center.focusY && zoom == center.zoom;

  BackgroundCrop copyWith({double? focusX, double? focusY, double? zoom}) {
    return BackgroundCrop(
      focusX: focusX ?? this.focusX,
      focusY: focusY ?? this.focusY,
      zoom: zoom ?? this.zoom,
    );
  }

  BackgroundCrop normalized() {
    final clampedZoom = _clampFinite(zoom, minZoom, maxZoom, center.zoom);
    return BackgroundCrop(
      focusX: _clampFinite(focusX, 0, 1, center.focusX),
      focusY: _clampFinite(focusY, 0, 1, center.focusY),
      zoom: (clampedZoom - minZoom).abs() < 1e-9 ? minZoom : clampedZoom,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BackgroundCrop &&
      other.focusX == focusX &&
      other.focusY == focusY &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(focusX, focusY, zoom);

  @override
  String toString() => 'BackgroundCrop(focus: $focusX, $focusY, zoom: $zoom)';
}

double _clampFinite(double value, double min, double max, double fallback) {
  if (!value.isFinite) return fallback;
  return value.clamp(min, max).toDouble();
}

Size visibleImageFraction({
  required Size imageSize,
  required Size boxSize,
  required BackgroundCrop crop,
}) {
  final normalized = crop.normalized();
  if (!_isUsable(imageSize) || !_isUsable(boxSize)) {
    return const Size(1, 1);
  }
  final coverScale = math.max(
    boxSize.width / imageSize.width,
    boxSize.height / imageSize.height,
  );
  final scale = coverScale * normalized.zoom;
  if (!scale.isFinite || scale <= 0) return const Size(1, 1);
  return Size(
    (boxSize.width / (scale * imageSize.width)).clamp(0.0, 1.0).toDouble(),
    (boxSize.height / (scale * imageSize.height)).clamp(0.0, 1.0).toDouble(),
  );
}

Rect backgroundSourceRect({
  required Size imageSize,
  required Size boxSize,
  required BackgroundCrop crop,
}) {
  if (!_isUsable(imageSize) || !_isUsable(boxSize)) return Rect.zero;
  final normalized = crop.normalized();
  final visible = visibleImageFraction(
    imageSize: imageSize,
    boxSize: boxSize,
    crop: normalized,
  );
  final width = math.min(visible.width * imageSize.width, imageSize.width);
  final height = math.min(visible.height * imageSize.height, imageSize.height);
  if (width <= 0 || height <= 0) return Rect.zero;

  final maxLeft = math.max(0.0, imageSize.width - width);
  final maxTop = math.max(0.0, imageSize.height - height);
  final left = (normalized.focusX * imageSize.width - width / 2)
      .clamp(0.0, maxLeft)
      .toDouble();
  final top = (normalized.focusY * imageSize.height - height / 2)
      .clamp(0.0, maxTop)
      .toDouble();
  return Rect.fromLTWH(left, top, width, height);
}

BackgroundCrop panBackgroundCrop({
  required BackgroundCrop crop,
  required Offset delta,
  required Size imageSize,
  required Size boxSize,
}) {
  final normalized = crop.normalized();
  if (!_isUsable(imageSize) || !_isUsable(boxSize)) return normalized;
  if (!delta.dx.isFinite || !delta.dy.isFinite) return normalized;
  final visible = visibleImageFraction(
    imageSize: imageSize,
    boxSize: boxSize,
    crop: normalized,
  );
  final offsetX = delta.dx / boxSize.width * visible.width;
  final offsetY = delta.dy / boxSize.height * visible.height;
  return BackgroundCrop(
    focusX: _clampFocus(normalized.focusX - offsetX, visible.width),
    focusY: _clampFocus(normalized.focusY - offsetY, visible.height),
    zoom: normalized.zoom,
  );
}

BackgroundCrop zoomBackgroundCrop({
  required BackgroundCrop crop,
  required double scaleFactor,
  required Size imageSize,
  required Size boxSize,
  Offset focal = const Offset(0.5, 0.5),
}) {
  final normalized = crop.normalized();
  if (!_isUsable(imageSize) || !_isUsable(boxSize)) return normalized;
  if (!scaleFactor.isFinite || scaleFactor <= 0) return normalized;
  if (!focal.dx.isFinite || !focal.dy.isFinite) return normalized;

  final newZoom = _clampFinite(
    normalized.zoom * scaleFactor,
    BackgroundCrop.minZoom,
    BackgroundCrop.maxZoom,
    normalized.zoom,
  );
  if (newZoom == normalized.zoom) return normalized;

  final before = visibleImageFraction(
    imageSize: imageSize,
    boxSize: boxSize,
    crop: normalized,
  );
  final after = visibleImageFraction(
    imageSize: imageSize,
    boxSize: boxSize,
    crop: normalized.copyWith(zoom: newZoom),
  );

  final anchorX = normalized.focusX + (focal.dx - 0.5) * before.width;
  final anchorY = normalized.focusY + (focal.dy - 0.5) * before.height;
  return BackgroundCrop(
    focusX: _clampFocus(anchorX - (focal.dx - 0.5) * after.width, after.width),
    focusY: _clampFocus(
      anchorY - (focal.dy - 0.5) * after.height,
      after.height,
    ),
    zoom: newZoom,
  );
}

bool _isUsable(Size size) =>
    size.width.isFinite &&
    size.height.isFinite &&
    size.width > 0 &&
    size.height > 0;

double _clampFocus(double focus, double visibleFraction) {
  if (!visibleFraction.isFinite || visibleFraction >= 1) return 0.5;
  final half = visibleFraction / 2;
  return focus.clamp(half, 1 - half).toDouble();
}
