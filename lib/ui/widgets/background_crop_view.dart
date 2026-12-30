import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../background_crop.dart';

class BackgroundCropView extends StatefulWidget {
  const BackgroundCropView({
    super.key,
    required this.image,
    this.crop = BackgroundCrop.center,
    this.errorBuilder,
    this.placeholder,
    this.onImageSizeChanged,
  });

  final ImageProvider image;
  final BackgroundCrop crop;

  final WidgetBuilder? errorBuilder;

  final WidgetBuilder? placeholder;

  final ValueChanged<Size>? onImageSizeChanged;

  @override
  State<BackgroundCropView> createState() => _BackgroundCropViewState();
}

class _BackgroundCropViewState extends State<BackgroundCropView> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _imageInfo;
  bool _failed = false;
  Size? _reportedSize;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _ensureResolved();
  }

  @override
  void didUpdateWidget(covariant BackgroundCropView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) {
      _failed = false;
      _reportedSize = null;
      _detach();

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureResolved();
      });
    }
  }

  @override
  void dispose() {
    _detach();
    _imageInfo?.dispose();
    _imageInfo = null;
    super.dispose();
  }

  void _detach() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
  }

  void _ensureResolved() {
    if (_stream != null) return;
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        if (!mounted || _stream != stream) {
          info.dispose();
          return;
        }
        _replaceImage(info);
      },
      onError: (Object error, StackTrace? stackTrace) {
        if (!mounted || _stream != stream) return;
        _fail();
      },
    );
    _listener = listener;
    _stream = stream;
    stream.addListener(listener);
  }

  void _replaceImage(ImageInfo info) {
    final previous = _imageInfo;
    setState(() {
      _imageInfo = info;
      _failed = false;
    });
    previous?.dispose();
    _notifyImageSize(info.image);
  }

  void _fail() {
    final previous = _imageInfo;
    setState(() {
      _imageInfo = null;
      _failed = true;
    });
    previous?.dispose();
    _reportedSize = null;
  }

  void _notifyImageSize(ui.Image image) {
    final size = Size(image.width.toDouble(), image.height.toDouble());
    if (size == _reportedSize) return;
    _reportedSize = size;
    final callback = widget.onImageSizeChanged;
    if (callback == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = _imageInfo;
      if (current == null) return;
      callback(
        Size(current.image.width.toDouble(), current.image.height.toDouble()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final info = _imageInfo;
    if (info == null) {
      if (_failed) {
        return widget.errorBuilder?.call(context) ?? const SizedBox.shrink();
      }
      return widget.placeholder?.call(context) ?? const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
          return const SizedBox.shrink();
        }
        return RepaintBoundary(
          child: CustomPaint(
            size: Size(width, height),
            painter: _BackgroundCropPainter(
              image: info.image,
              crop: widget.crop,
            ),
          ),
        );
      },
    );
  }
}

class _BackgroundCropPainter extends CustomPainter {
  const _BackgroundCropPainter({required this.image, required this.crop});

  final ui.Image image;
  final BackgroundCrop crop;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final source = backgroundSourceRect(
      imageSize: imageSize,
      boxSize: size,
      crop: crop,
    );
    if (source.isEmpty) return;
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..isAntiAlias = true;
    canvas.drawImageRect(image, source, Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant _BackgroundCropPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.crop != crop;
}
