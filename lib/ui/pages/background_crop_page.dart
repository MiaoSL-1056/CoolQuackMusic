import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../background_crop.dart';
import '../design_tokens.dart';
import '../widgets/background_crop_view.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class BackgroundCropPage extends StatefulWidget {
  const BackgroundCropPage({
    super.key,
    required this.image,
    required this.initialCrop,
    this.title = '调整背景位置',
  });

  final ImageProvider image;

  final BackgroundCrop initialCrop;

  final String title;

  @override
  State<BackgroundCropPage> createState() => _BackgroundCropPageState();
}

class _BackgroundCropPageState extends State<BackgroundCropPage> {
  static const Color _canvasColor = Color(0xFF06070A);
  static const Color _borderColor = Color(0x38FFFFFF);

  late BackgroundCrop _crop;

  Size? _imageSize;

  Size? _frameSize;

  double _gestureScale = 1;

  bool _failed = false;

  bool _popping = false;

  bool _clampScheduled = false;

  @override
  void initState() {
    super.initState();

    _crop = widget.initialCrop.normalized();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor(context);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: _canvasColor,
          appBar: AppBar(
            backgroundColor: _canvasColor,
            foregroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,

            systemOverlayStyle: SystemUiOverlayStyle.light,
            leading: IconButton(
              tooltip: '取消',
              onPressed: _cancel,
              icon: const Icon(Icons.close_rounded),
            ),
            title: Text(widget.title),
            actions: [
              TextButton(
                onPressed: _imageSize == null ? null : _confirm,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  disabledForegroundColor: Colors.white.withValues(alpha: .28),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('完成'),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                  child: LayoutBuilder(builder: _buildPreview),
                ),
              ),
              _buildControlBar(accent),
            ],
          ),
        ),
      ),
    );
  }

  double _backgroundAspectRatio(BuildContext context) {
    final physical = View.of(context).physicalSize;
    if (physical.width.isFinite &&
        physical.height.isFinite &&
        physical.width > 0 &&
        physical.height > 0) {
      final aspect = physical.width / physical.height;
      if (aspect.isFinite && aspect > 0) return aspect;
    }

    return MediaQuery.sizeOf(context).aspectRatio;
  }

  Widget _buildPreview(BuildContext context, BoxConstraints constraints) {
    final screenAspect = _backgroundAspectRatio(context);
    final maxWidth = constraints.maxWidth;
    final maxHeight = constraints.maxHeight;
    if (!screenAspect.isFinite ||
        screenAspect <= 0 ||
        !maxWidth.isFinite ||
        !maxHeight.isFinite ||
        maxWidth <= 0 ||
        maxHeight <= 0) {
      _frameSize = null;
      return const SizedBox.shrink();
    }

    var width = maxWidth;
    var height = width / screenAspect;
    if (height > maxHeight) {
      height = maxHeight;
      width = height * screenAspect;
    }
    final frameSize = Size(width, height);

    final frameChanged = _frameSize != null && _frameSize != frameSize;
    _frameSize = frameSize;
    if (frameChanged && _imageSize != null) {
      _scheduleCropClamp();
    }

    return Center(
      child: SizedBox.fromSize(
        size: frameSize,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Listener(
            onPointerSignal: _onPointerSignal,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,

              onDoubleTap: _resetCrop,
              child: DecoratedBox(
                decoration: CqSquircleDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: CqClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      BackgroundCropView(
                        image: widget.image,
                        crop: _crop,
                        onImageSizeChanged: _onImageSizeChanged,
                        errorBuilder: _buildError,
                      ),
                      if (_imageSize != null)
                        const IgnorePointer(
                          child: CustomPaint(painter: _ThirdsGridPainter()),
                        ),
                      if (_imageSize == null && !_failed)
                        const Positioned.fill(
                          child: ColoredBox(
                            color: Color(0x59000000),
                            child: Center(
                              child: SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),

                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: CqSquircleDecoration(
                            borderRadius: BorderRadius.all(
                              Radius.circular(AppRadius.md),
                            ),
                            border: Border.fromBorderSide(
                              BorderSide(color: _borderColor),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControlBar(Color accent) {
    final canEdit = _imageSize != null;
    final canZoomOut = canEdit && _crop.zoom > BackgroundCrop.minZoom;
    final canZoomIn = canEdit && _crop.zoom < BackgroundCrop.maxZoom;
    return Container(
      width: double.infinity,
      decoration: CqSquircleDecoration(
        color: Colors.white.withValues(alpha: .04),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: .08)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 2,
              children: [
                TextButton(
                  onPressed: _crop.isDefault ? null : _resetCrop,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white.withValues(
                      alpha: .28,
                    ),
                    textStyle: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  child: const Text('重置'),
                ),
                _ZoomButton(
                  icon: Icons.remove_rounded,
                  tooltip: '缩小背景',
                  onPressed: canZoomOut ? () => _zoomBy(0.8) : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    '${(_crop.zoom * 100).round()}%',
                    style: TextStyle(
                      color: accent,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,

                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                _ZoomButton(
                  icon: Icons.add_rounded,
                  tooltip: '放大背景',
                  onPressed: canZoomIn ? () => _zoomBy(1.25) : null,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '拖动调整位置  双指或滚轮缩放',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: .55),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Color _accentColor(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ThemeData.estimateBrightnessForColor(primary) == Brightness.dark
        ? Colors.white
        : primary;
  }

  void _onImageSizeChanged(Size size) {
    if (!mounted || size == _imageSize || size.isEmpty) return;

    final boxSize = _frameSize;
    final clamped = boxSize == null || boxSize.isEmpty
        ? _crop
        : panBackgroundCrop(
            crop: _crop,
            delta: Offset.zero,
            imageSize: size,
            boxSize: boxSize,
          );
    setState(() {
      _imageSize = size;
      _failed = false;
      _crop = clamped.normalized();
    });
  }

  void _scheduleCropClamp() {
    if (_clampScheduled) return;
    _clampScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _clampScheduled = false;
      if (!mounted) return;
      final imageSize = _imageSize;
      final boxSize = _frameSize;
      if (imageSize == null || boxSize == null || boxSize.isEmpty) return;
      final clamped = panBackgroundCrop(
        crop: _crop,
        delta: Offset.zero,
        imageSize: imageSize,
        boxSize: boxSize,
      ).normalized();
      if (clamped != _crop) setState(() => _crop = clamped);
    });
  }

  Widget _buildError(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _failed) return;
      setState(() => _failed = true);
    });
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_rounded,
              size: 34,
              color: Colors.white.withValues(alpha: .45),
            ),
            const SizedBox(height: 8),
            Text(
              '图片加载失败',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Colors.white.withValues(alpha: .7),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _onScaleStart(ScaleStartDetails details) {
    _gestureScale = 1;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final imageSize = _imageSize;
    final boxSize = _frameSize;
    if (imageSize == null || boxSize == null || boxSize.isEmpty) return;

    var crop = _crop;
    final cumulativeScale = details.scale;
    if (cumulativeScale.isFinite && cumulativeScale > 0 && _gestureScale > 0) {
      crop = zoomBackgroundCrop(
        crop: crop,
        scaleFactor: cumulativeScale / _gestureScale,
        imageSize: imageSize,
        boxSize: boxSize,
        focal: _normalizedFocal(details.localFocalPoint, boxSize),
      );
      _gestureScale = cumulativeScale;
    }

    final delta = details.focalPointDelta;
    if (delta != Offset.zero && delta.dx.isFinite && delta.dy.isFinite) {
      crop = panBackgroundCrop(
        crop: crop,
        delta: delta,
        imageSize: imageSize,
        boxSize: boxSize,
      );
    }

    _applyCrop(crop);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final imageSize = _imageSize;
    final boxSize = _frameSize;
    if (imageSize == null || boxSize == null || boxSize.isEmpty) return;
    final dy = event.scrollDelta.dy;
    if (!dy.isFinite || dy == 0) return;

    final factor = math.pow(1.0015, -dy).toDouble().clamp(0.8, 1.25).toDouble();
    _applyCrop(
      zoomBackgroundCrop(
        crop: _crop,
        scaleFactor: factor,
        imageSize: imageSize,
        boxSize: boxSize,
        focal: _normalizedFocal(event.localPosition, boxSize),
      ),
    );
  }

  void _zoomBy(double factor) {
    final imageSize = _imageSize;
    final boxSize = _frameSize;
    if (imageSize == null || boxSize == null || boxSize.isEmpty) return;
    _applyCrop(
      zoomBackgroundCrop(
        crop: _crop,
        scaleFactor: factor,
        imageSize: imageSize,
        boxSize: boxSize,
      ),
    );
  }

  Offset _normalizedFocal(Offset position, Size boxSize) {
    return Offset(
      (position.dx / boxSize.width).clamp(0.0, 1.0).toDouble(),
      (position.dy / boxSize.height).clamp(0.0, 1.0).toDouble(),
    );
  }

  void _applyCrop(BackgroundCrop next) {
    final normalized = next.normalized();
    if (!mounted || normalized == _crop) return;
    setState(() => _crop = normalized);
  }

  void _resetCrop() {
    _applyCrop(BackgroundCrop.center);
  }

  void _confirm() {
    if (_imageSize == null || _popping) return;
    _popping = true;
    Navigator.of(context).pop<BackgroundCrop>(_crop.normalized());
  }

  void _cancel() {
    if (_popping) return;
    _popping = true;

    Navigator.of(context).maybePop();
  }
}

class _ZoomButton extends StatelessWidget {
  const _ZoomButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon),
      iconSize: 22,
      color: Colors.white,
      disabledColor: Colors.white.withValues(alpha: .25),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _ThirdsGridPainter extends CustomPainter {
  const _ThirdsGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .22)
      ..strokeWidth = 1;
    for (final fraction in const [1 / 3, 2 / 3]) {
      final x = size.width * fraction;
      final y = size.height * fraction;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ThirdsGridPainter oldDelegate) => false;
}
