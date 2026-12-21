import 'package:flutter/material.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// M3 内容分组标题（section header）。
///
/// 规范：标题用 `titleMedium`（type scale，不手写 fontSize），
/// leading 图标放在 `secondaryContainer` 的圆形胶囊里（语义色而非
/// 主色半透明——旧实现用 primary.withValues(.12) 属于「主色滥用」），
/// 尾部可选说明文字用 `labelMedium + onSurfaceVariant`。
class M3SectionHeader extends StatelessWidget {
  const M3SectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.trailingText,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final String? trailingText;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        if (icon != null) ...[
          Container(
            width: 32,
            height: 32,
            decoration: CqSquircleDecoration(
              color: scheme.secondaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: scheme.onSecondaryContainer),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleMedium?.copyWith(color: scheme.onSurface),
          ),
        ),
        if (trailingText != null)
          Text(
            trailingText!,
            style: textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
