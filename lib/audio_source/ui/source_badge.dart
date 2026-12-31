import 'package:flutter/material.dart';

import '../models.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.sourceId, required this.label});

  final String sourceId;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = switch (sourceId) {
      SourceId.bilibili => const Color(0xFFFB7299),
      SourceId.primary => const Color(0xFF1478FF),
      _ => const Color(0xFF8B5CF6),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: CqSquircleDecoration(
        color: color.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
