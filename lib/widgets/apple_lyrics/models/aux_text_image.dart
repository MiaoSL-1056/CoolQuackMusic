import 'dart:ui' as ui;

class AuxTextImage {
  const AuxTextImage({
    required this.image,
    required this.width,
    required this.height,
    this.pad = 0,
  });

  final ui.Image image;

  final double width;

  final double height;

  final double pad;

  void dispose() => image.dispose();
}
