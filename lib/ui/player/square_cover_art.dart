import 'package:flutter/material.dart';

import '../widgets/artwork.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class SquareCoverArt extends StatelessWidget {
  const SquareCoverArt({
    super.key,
    required this.coverUrl,
    required this.side,
    this.shadowAlpha = .34,
  });

  final String? coverUrl;
  final double side;

  final double shadowAlpha;

  static double radiusFor(double side) => side * .032;

  @override
  Widget build(BuildContext context) {
    final radius = radiusFor(side);
    return DecoratedBox(
      decoration: CqSquircleDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: shadowAlpha),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Artwork(
        url: coverUrl,
        size: side,
        borderRadius: radius,

        highRes: true,
      ),
    );
  }
}
