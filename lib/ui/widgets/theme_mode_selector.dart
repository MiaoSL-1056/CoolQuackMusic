import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../form_factor.dart';

class ThemeModeOption {
  const ThemeModeOption({
    required this.mode,
    required this.label,
    required this.subtitle,
    required this.icon,
  });

  final ThemeMode mode;

  final String label;

  final String subtitle;

  final IconData icon;
}

const themeModeOptions = <ThemeModeOption>[
  ThemeModeOption(
    mode: ThemeMode.system,
    label: '跟随系统',
    subtitle: '自动匹配系统深浅色设置',
    icon: Icons.brightness_auto_rounded,
  ),
  ThemeModeOption(
    mode: ThemeMode.light,
    label: '浅色模式',
    subtitle: '强制保持浅色外观',
    icon: Icons.light_mode_rounded,
  ),
  ThemeModeOption(
    mode: ThemeMode.dark,
    label: '深色模式',
    subtitle: '强制保持夜间深色外观',
    icon: Icons.dark_mode_rounded,
  ),
];

class ThemeModeSelector extends StatelessWidget {
  const ThemeModeSelector({
    super.key,
    required this.currentMode,
    required this.onChanged,
  });

  final ThemeMode currentMode;

  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          for (final option in themeModeOptions) ...[
            if (option != themeModeOptions.first) const SizedBox(width: 12),
            Expanded(
              child: _ThemeModeCard(
                option: option,
                selected: option.mode == currentMode,
                onTap: () => onChanged(option.mode),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ThemeModeCard extends StatelessWidget {
  const _ThemeModeCard({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ThemeModeOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;

    return Material(
      color: selected
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerHighest.withValues(alpha: .5),
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: isDesktopFormFactor ? SystemMouseCursors.click : null,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(option.icon, size: 26, color: foreground),
              const SizedBox(height: 8),
              Text(
                option.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: foreground,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
