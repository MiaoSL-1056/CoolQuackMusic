import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class AudioQualityBadge extends StatelessWidget {
  const AudioQualityBadge({super.key, required this.quality});

  final AudioQuality quality;

  Color _badgeColor(ColorScheme colorScheme, bool isDark) {
    switch (quality) {
      case AudioQuality.standard:
        return colorScheme.onSurfaceVariant;
      case AudioQuality.high:
        return isDark ? const Color(0xFF64B5F6) : const Color(0xFF1E88E5);
      case AudioQuality.lossless:
        return isDark ? const Color(0xFFFFB74D) : const Color(0xFFEF6C00);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = _badgeColor(colorScheme, isDark);

    final fillAlpha = isDark ? 0.16 : 0.08;

    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: CqSquircleDecoration(
          color: color.withValues(alpha: fillAlpha),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: color.withValues(alpha: 0.75), width: 1),
        ),
        child: Text(
          quality.badge,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: color,

            height: 1.1,
          ),
        ),
      ),
    );
  }
}
