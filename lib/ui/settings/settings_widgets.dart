import 'package:flutter/material.dart';

import '../form_factor.dart';
import '../theme/coolquack_ui.dart';
import '../../controllers/theme_controller.dart';
import '../../core/utils/app_haptics.dart';
import '../theme/squircle.dart';

/// 字号档位对应的中文文案。
///
/// 设置页（字体大小弹窗留在 settings_page）与个性化分节共用。
String fontScaleLabel(double scale) {
  if (scale >= 1.3) return '超大';
  if (scale >= 1.2) return '特大';
  if (scale >= 1.1) return '大';
  return '标准';
}

/// 设置页共用小组件：分节标题、卡片容器、瓦片与分隔线。
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Text(
        title,
        // M3 设置分区标题：`labelLarge` 档 + secondary 色（不再是主色 w900
        // 的「主色滥用」写法；字号与字重也回归 type scale）。
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.secondary,
        ),
      ),
    );
  }
}

class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cool = ThemeController.instance.isCoolQuack;
    if (cool) {
      // CQ：设置分类回到圆角卡片容器；行内不显示前置图标与说明副标题。
      final scheme = Theme.of(context).colorScheme;
      return Container(
        decoration: ShapeDecoration(
          color: scheme.surface,
          shape: squircle(
            28,
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: .16),
            ),
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? .22 : .05),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          shape: squircle(28),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      );
    }
    final card = Container(
      decoration: ShapeDecoration(
        shape: squircle(
          28,
          side: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: .10)
                : Colors.white.withValues(alpha: .92),
            width: 1.1,
          ),
        ),
        color: isDark ? Colors.white.withValues(alpha: .06) : Colors.white,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .18 : .06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: squircle(28),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
    return card;
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.iconColor,
    this.titleColor,
    this.subtitle,
    this.loading = false,
    this.onTap,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final Color? titleColor;
  final String? subtitle;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveColor = iconColor ?? colorScheme.primary;

    if (ThemeController.instance.isCoolQuack) {
      final status = subtitle?.trim();
      final showStatus =
          status != null && status.isNotEmpty && status.length <= 14;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: isDesktopFormFactor
              ? (onTap != null
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic)
              : null,
          onTap: onTap == null
              ? null
              : () {
                  AppHaptics.lightImpact(HapticCategory.control);
                  onTap!.call();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: titleColor ?? colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (loading)
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.0,
                      color: effectiveColor,
                    ),
                  )
                else if (showStatus)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Text(
                      status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                if (onTap != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 19,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: isDesktopFormFactor
            ? (onTap != null
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic)
            : null,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              if (ThemeController.instance.isCoolQuack)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: loading
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.0,
                              color: _coolIconColor(icon),
                            ),
                          )
                        : _cqIconOr(
                            icon,
                            size: 23,
                            color: _coolIconColor(icon),
                          ),
                  ),
                )
              else
                Container(
                  width: 36,
                  height: 36,
                  decoration: ShapeDecoration(
                    color: effectiveColor.withValues(alpha: isDark ? .22 : .10),
                    shape: squircle(10),
                  ),
                  child: Center(
                    child: loading
                        ? SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.0,
                              color: effectiveColor,
                            ),
                          )
                        : _cqIconOr(icon, size: 22, color: effectiveColor),
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: titleColor ?? colorScheme.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (subtitle != null &&
                        !ThemeController.instance.isCoolQuack) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsSwitchTile extends StatelessWidget {
  const SettingsSwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.iconColor,
    this.subtitle,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final bool value;

  /// 为 null 时开关禁用（例如依赖前置条件未满足的选项）。
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveColor = iconColor ?? colorScheme.primary;

    if (ThemeController.instance.isCoolQuack) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: isDesktopFormFactor
              ? (onChanged != null
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic)
              : null,
          onTap: onChanged == null
              ? null
              : () {
                  AppHaptics.lightImpact(HapticCategory.control);
                  onChanged!(!value);
                },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
                // 缩小开关：默认 M3 Switch 带 48dp 触摸靶，整行显得又大又高；
                // shrinkWrap 把行高压到 32dp，再缩放 0.86 更紧凑。
                Transform.scale(
                  scale: .86,
                  child: Switch(
                    value: value,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: onChanged == null
                        ? null
                        : (next) {
                            AppHaptics.lightImpact(HapticCategory.control);
                            onChanged!(next);
                          },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: isDesktopFormFactor
            ? (onChanged != null
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic)
            : null,
        onTap: onChanged == null
              ? null
              : () {
                  AppHaptics.lightImpact(HapticCategory.control);
                  onChanged!(!value);
                },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              if (ThemeController.instance.isCoolQuack)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: _cqIconOr(
                      icon,
                      size: 23,
                      color: _coolIconColor(icon),
                    ),
                  ),
                )
              else
                Container(
                  width: 36,
                  height: 36,
                  decoration: ShapeDecoration(
                    color: effectiveColor.withValues(alpha: isDark ? .22 : .10),
                    shape: squircle(10),
                  ),
                  child: Center(
                    child: _cqIconOr(icon, size: 22, color: effectiveColor),
                  ),
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (subtitle != null &&
                        !ThemeController.instance.isCoolQuack) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Transform.scale(
                scale: .86,
                child: Switch(
                  value: value,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: onChanged,
                  activeTrackColor: colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SettingsDivider extends StatelessWidget {
  const SettingsDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: ThemeController.instance.isCoolQuack ? 16 : 64,
      color: Theme.of(
        context,
      ).colorScheme.outlineVariant.withValues(alpha: .24),
    );
  }
}


/// 图标 → CoolQuack 素材或原 Material 图标的统一入口（设置页全部 tile 复用）。
Widget _cqIconOr(IconData icon, {double size = 22, Color? color}) {
  final kind = cqKindForIcon(icon);
  if (kind == null) return Icon(icon, size: size, color: color);
  return CqIcon(kind, icon: icon, size: size, color: color);
}

/// CoolQuack 设置项图标：彩色、圆滑，无圆角矩形底框。
const _coolIconPalette = <Color>[
  Color(0xFFFF9500),
  Color(0xFF34C759),
  Color(0xFF007AFF),
  Color(0xFFAF52DE),
  Color(0xFFFF2D55),
  Color(0xFF5AC8FA),
  Color(0xFF5856D6),
];

Color _coolIconColor(IconData icon) =>
    _coolIconPalette[icon.codePoint % _coolIconPalette.length];
