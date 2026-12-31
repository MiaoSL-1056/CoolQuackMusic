import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';

import '../../controllers/player_controller.dart';
import '../../services/desktop_lyrics_service.dart';
import '../desktop/lyrics_karaoke_line.dart';
import '../form_factor.dart';
import '../widgets/toast.dart';
import 'desktop_lyrics_color_picker.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class DesktopLyricsSettingsPage extends StatefulWidget {
  const DesktopLyricsSettingsPage({super.key, required this.player});

  final PlayerController player;

  @override
  State<DesktopLyricsSettingsPage> createState() =>
      _DesktopLyricsSettingsPageState();
}

class _DesktopLyricsSettingsPageState extends State<DesktopLyricsSettingsPage> {
  late DesktopLyricsSettings _settings;

  @override
  void initState() {
    super.initState();
    _settings = widget.player.desktopLyricsSettings;

    widget.player.addListener(_syncFromPlayer);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.player.setDesktopLyricsPreviewVisible(true);
      }
    });
  }

  @override
  void dispose() {
    widget.player.removeListener(_syncFromPlayer);
    widget.player.setDesktopLyricsPreviewVisible(false);
    super.dispose();
  }

  void _syncFromPlayer() {
    final next = widget.player.desktopLyricsSettings;
    if (next == _settings) return;
    setState(() => _settings = next);
  }

  void _update(DesktopLyricsSettings Function(DesktopLyricsSettings s) fn) {
    setState(() => _settings = fn(_settings));
    widget.player.updateDesktopLyricsSettings(_settings);
  }

  String get _displayAlignment {
    if (!isDesktopFormFactor) {
      return DesktopLyricsAlignment.forMobile(_settings.alignment);
    }
    return (_settings.singleLine &&
            _settings.alignment == DesktopLyricsAlignment.split)
        ? DesktopLyricsAlignment.center
        : _settings.alignment;
  }

  void _resetToDefaults() {
    _update(
      (s) => s.withPlatformDefaultAppearance(isDesktop: isDesktopFormFactor),
    );

    Toast.show('已恢复默认外观（锁定状态不变）', type: ToastType.success);
  }

  Future<void> _pickColor({
    required String title,
    required Color initial,
    required List<Color> presets,
    required ValueChanged<Color> onChanged,
  }) async {
    final color = await showLyricsColorPicker(
      context,
      title: title,
      initial: initial,
      presets: presets,
    );
    if (color != null) onChanged(color);
  }

  Widget _buildAppearanceSection(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '外观'),
        const SizedBox(height: 8),
        _SettingsCard(
          children: [
            _SegmentTile<bool>(
              icon: Icons.table_rows_rounded,
              iconColor: colorScheme.primary,
              title: '显示行数',
              selected: _settings.singleLine,
              segments: const [
                ButtonSegment(value: true, label: Text('单行显示')),
                ButtonSegment(value: false, label: Text('双行显示')),
              ],
              onChanged: (v) => _update((s) {
                final alignment =
                    (isDesktopFormFactor &&
                        v &&
                        s.alignment == DesktopLyricsAlignment.split)
                    ? DesktopLyricsAlignment.center
                    : s.alignment;
                return s.copyWith(singleLine: v, alignment: alignment);
              }),
            ),

            if (!isDesktopFormFactor) ...[
              _SettingsDivider(),
              _SwitchTile(
                key: const Key('switch_show_translation'),
                icon: Icons.translate_rounded,
                iconColor: colorScheme.primary,
                title: '显示翻译',
                subtitle: '在当前句下方显示歌词翻译（歌曲需带有翻译）',
                value: _settings.showTranslation,
                onChanged: (v) =>
                    _update((s) => s.copyWith(showTranslation: v)),
              ),
            ],
            _SettingsDivider(),

            _SegmentTile<String>(
              icon: Icons.format_align_center_rounded,
              iconColor: colorScheme.primary,
              title: '对齐方式',
              selected: _displayAlignment,
              segments: [
                const ButtonSegment(
                  value: DesktopLyricsAlignment.center,
                  label: Text('居中'),
                ),
                const ButtonSegment(
                  value: DesktopLyricsAlignment.left,
                  label: Text('左对齐'),
                ),
                const ButtonSegment(
                  value: DesktopLyricsAlignment.right,
                  label: Text('右对齐'),
                ),

                if (isDesktopFormFactor && !_settings.singleLine)
                  const ButtonSegment(
                    value: DesktopLyricsAlignment.split,
                    label: Text('左右分离'),
                  ),
              ],
              onChanged: (v) => _update((s) => s.copyWith(alignment: v)),
            ),
            _SettingsDivider(),
            _SliderTile(
              key: const Key('slider_font_size'),
              icon: Icons.format_size_rounded,
              iconColor: colorScheme.primary,
              title: '字体大小',
              value: _settings.fontSize,
              min: DesktopLyricsSettings.fontSizeMin,
              max: DesktopLyricsSettings.fontSizeMax,
              label: '${_settings.fontSize.round()}sp',
              onChanged: (v) => _update((s) => s.copyWith(fontSize: v)),
            ),
            _SettingsDivider(),
            _SliderTile(
              key: const Key('slider_text_opacity'),
              icon: Icons.format_paint_rounded,
              iconColor: colorScheme.primary,
              title: '文字透明度',
              value: _settings.textOpacity,
              min: 0.2,
              max: 1.0,
              label: '${(_settings.textOpacity * 100).round()}%',
              onChanged: (v) => _update((s) => s.copyWith(textOpacity: v)),
            ),
            _SettingsDivider(),
            _SliderTile(
              key: const Key('slider_bg_opacity'),
              icon: Icons.opacity_rounded,
              iconColor: colorScheme.primary,
              title: '背景透明度',
              value: _settings.opacity,
              min: 0.0,
              max: 1.0,
              label: '${(_settings.opacity * 100).round()}%',
              onChanged: (v) => _update((s) => s.copyWith(opacity: v)),
            ),
            _SettingsDivider(),

            _ColorFieldRow(
              icon: Icons.wallpaper_rounded,
              iconColor: colorScheme.primary,
              title: '背景颜色',
              currentColor: Color(_settings.backgroundColor),
              onTap: () => _pickColor(
                title: '背景颜色',
                initial: Color(_settings.backgroundColor),
                presets: const [
                  Color(0xFF1A1A2E),
                  Color(0xFF000000),
                  Color(0xFF222222),
                  Color(0xFF3B1E1E),
                  Color(0xFF1B3B1E),
                  Color(0xFF2A1E3B),
                  Color(0xFF1E353B),
                ],
                onChanged: (c) =>
                    _update((s) => s.copyWith(backgroundColor: c.toARGB32())),
              ),
            ),
            _SettingsDivider(),

            _SchemeChipsRow(
              settings: _settings,
              onChanged: (scheme) => _update(
                (s) => s.copyWith(
                  unplayedTextColor: scheme.unplayedTextColor,
                  textColor: scheme.unplayedTextColor,
                  playedTextColor: scheme.playedTextColor,
                ),
              ),
            ),
            _SettingsDivider(),

            _TextSwatchSubRow(
              fields: [
                _ColorField(
                  label: '歌词颜色',
                  color: Color(_settings.unplayedTextColor),
                  onTap: () => _pickColor(
                    title: '歌词颜色',
                    initial: Color(_settings.unplayedTextColor),
                    presets: const [
                      Colors.white,
                      Color(0xFFFFD700),
                      Color(0xFFFF69B4),
                      Color(0xFF00BFFF),
                      Color(0xFF00FF7F),
                      Color(0xFFFF6347),
                      Color(0xFF000000),
                    ],
                    onChanged: (c) => _update(
                      (s) => s.copyWith(
                        unplayedTextColor: c.toARGB32(),
                        textColor: c.toARGB32(),
                      ),
                    ),
                  ),
                ),
                _ColorField(
                  label: '高亮颜色',
                  color: Color(_settings.playedTextColor),
                  onTap: () => _pickColor(
                    title: '高亮颜色',
                    initial: Color(_settings.playedTextColor),
                    presets: const [
                      Color(0xFFFFD700),
                      Color(0xFFFFEE58),
                      Color(0xFFFF6347),
                      Color(0xFF00BFFF),
                      Color(0xFF00FF7F),
                      Color(0xFFFFFFFF),
                    ],
                    onChanged: (c) => _update(
                      (s) => s.copyWith(playedTextColor: c.toARGB32()),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBehaviorSection(BuildContext context, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '行为'),
        const SizedBox(height: 8),
        _SettingsCard(
          children: [
            _SwitchTile(
              icon: Icons.lock_rounded,
              iconColor: colorScheme.primary,
              title: isDesktopFormFactor ? '锁定桌面歌词' : '锁定位置',
              subtitle: isDesktopFormFactor
                  ? '锁定后只显示歌词、不显示操作按钮，可在托盘或此处解锁'
                  : '锁定后隐藏操作按钮且无法拖动，点击悬浮窗锁图标可解锁',
              value: _settings.locked,

              onChanged:
                  !isDesktopFormFactor || widget.player.desktopLyricsEnabled
                  ? (v) => _update((s) => s.copyWith(locked: v))
                  : null,
            ),
            _SettingsDivider(),

            _SwitchTile(
              icon: Icons.pause_circle_outline_rounded,
              iconColor: colorScheme.primary,
              title: '暂停时隐藏',
              subtitle: '暂停播放后收起歌词悬浮窗，继续播放时自动恢复',
              value: _settings.hideOnPause,
              onChanged: (v) => _update((s) => s.copyWith(hideOnPause: v)),
            ),

            if (!isDesktopFormFactor) ...[
              _SettingsDivider(),
              _SwitchTile(
                icon: Icons.touch_app_rounded,
                iconColor: colorScheme.primary,
                title: '触摸穿透',
                subtitle: '启用后点击事件会穿透到下层应用',
                value: _settings.passthrough,
                onChanged: (v) => _update((s) => s.copyWith(passthrough: v)),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildTipCard(BuildContext context, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isDesktopFormFactor
                  ? '桌面歌词窗口支持自由拖拽缩放与锁定穿透，悬浮工具栏可快捷调节播放并进入设置。'
                        '双行显示时高亮会在上下两行交替：正在唱的那句始终留在原地，'
                        '另一行换成下一句；对齐可选两行同侧（居中/左/右）或左右分离（上行居左、下行居右）。'
                        '调乱了可点右上角「恢复默认」一键还原外观。'
                  : '歌词悬浮窗支持拖动与右下角手柄缩放。单行只显示当前句，'
                        '双行会同时显示下一句；开启「显示翻译」后，当前句下方会多一行歌词翻译；'
                        '对齐方式可选居中/左/右，'
                        '长句超出窗口时自动跑马灯滚动。'
                        '锁定后无法拖动，点击悬浮窗锁图标可解锁。'
                        '调乱了可点右上角「恢复默认」一键还原外观。',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('桌面歌词设置'),
        actions: [
          TextButton.icon(
            onPressed: _resetToDefaults,
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: const Text('恢复默认'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 720;
          final Widget content;
          if (isWide) {
            content = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      12,
                      ThemeController.instance.isCoolQuack ? 140 : 24,
                    ),
                    children: [
                      _buildAppearanceSection(context, colorScheme),
                      const SizedBox(height: 16),
                      _buildBehaviorSection(context, colorScheme),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 4,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(4, 12, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _SectionHeader(title: '效果预览'),
                        const SizedBox(height: 8),
                        _LyricsPreviewCard(settings: _settings),
                        const SizedBox(height: 12),
                        _buildTipCard(context, colorScheme),
                      ],
                    ),
                  ),
                ),
              ],
            );
          } else {
            content = ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                10,
                16,
                ThemeController.instance.isCoolQuack ? 140 : 24,
              ),
              children: [
                const _SectionHeader(title: '效果预览'),
                const SizedBox(height: 8),
                _LyricsPreviewCard(settings: _settings),
                const SizedBox(height: 16),
                _buildAppearanceSection(context, colorScheme),
                const SizedBox(height: 16),
                _buildBehaviorSection(context, colorScheme),
              ],
            );
          }

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: isWide ? 960 : 640),
              child: content,
            ),
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: CqClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(children: children),
      ),
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: 48,
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .4),
    );
  }
}

class _SliderTile extends StatelessWidget {
  const _SliderTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.label,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final double value;
  final double min;
  final double max;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            Icon(icon, size: 20, color: iconColor),
            const SizedBox(width: 12),
            Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 13,
                  ),
                ),
                child: Slider(
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  label,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 32, child: Icon(icon, size: 20, color: iconColor)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _ColorFieldRow extends StatelessWidget {
  const _ColorFieldRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.currentColor,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final Color currentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 12),
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          _ColorSwatchButton(
            fieldKey: 'color_field_$title',
            color: currentColor,
            onTap: onTap,
          ),
        ],
      ),
    );
  }
}

class _TextSwatchSubRow extends StatelessWidget {
  const _TextSwatchSubRow({required this.fields});

  final List<_ColorField> fields;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Spacer(),
          for (final field in fields) ...[
            Text(
              field.label,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            _ColorSwatchButton(
              fieldKey: 'color_field_${field.label}',
              color: field.color,
              onTap: field.onTap,
            ),
            if (field != fields.last) const SizedBox(width: 20),
          ],
        ],
      ),
    );
  }
}

class _ColorField {
  const _ColorField({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;
}

class _ColorSwatchButton extends StatelessWidget {
  const _ColorSwatchButton({
    required this.fieldKey,
    required this.color,
    required this.onTap,
  });

  final String fieldKey;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: Key(fieldKey),
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 24,
        height: 24,
        decoration: CqSquircleDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
      ),
    );
  }
}

class _SchemeChipsRow extends StatelessWidget {
  const _SchemeChipsRow({required this.settings, required this.onChanged});

  final DesktopLyricsSettings settings;
  final ValueChanged<DesktopLyricsColorScheme> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(
            Icons.palette_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Text(
            '歌词配色',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final scheme in DesktopLyricsColorScheme.presets) ...[
                _SchemeChip(
                  scheme: scheme,
                  selected:
                      settings.unplayedTextColor == scheme.unplayedTextColor &&
                      settings.playedTextColor == scheme.playedTextColor,
                  onTap: () => onChanged(scheme),
                ),
                if (scheme != DesktopLyricsColorScheme.presets.last)
                  const SizedBox(width: 8),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SchemeChip extends StatelessWidget {
  const _SchemeChip({
    required this.scheme,
    required this.selected,
    required this.onTap,
  });

  final DesktopLyricsColorScheme scheme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: scheme.name,
      child: InkWell(
        key: ValueKey('scheme_${scheme.name}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 20,
          height: 20,
          decoration: CqSquircleDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                Color(scheme.unplayedTextColor),
                Color(scheme.playedTextColor),
              ],
              stops: const [0.5, 0.5],
            ),
            shape: BoxShape.circle,
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outlineVariant,
              width: selected ? 2.5 : 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentTile<T> extends StatelessWidget {
  const _SegmentTile({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.selected,
    required this.segments,
    required this.onChanged,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final T selected;
  final List<ButtonSegment<T>> segments;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final titleRow = Row(
      children: [
        Icon(icon, size: 20, color: iconColor),
        const SizedBox(width: 12),
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
    );
    final segmentButton = SegmentedButton<T>(
      showSelectedIcon: false,
      segments: segments,
      selected: {selected},
      onSelectionChanged: (newSet) {
        if (newSet.isNotEmpty) {
          onChanged(newSet.first);
        }
      },
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: WidgetStatePropertyAll(Size(0, 32)),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
        textStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 460) {
            return Row(children: [titleRow, const Spacer(), segmentButton]);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleRow,
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: segmentButton),
            ],
          );
        },
      ),
    );
  }
}

class _LyricsPreviewCard extends StatelessWidget {
  const _LyricsPreviewCard({required this.settings});

  final DesktopLyricsSettings settings;

  @override
  Widget build(BuildContext context) {
    final playedColor = Color(settings.playedTextColor);
    final unplayedColor = Color(settings.unplayedTextColor);

    final effectiveAlignment = isDesktopFormFactor
        ? settings.alignment
        : DesktopLyricsAlignment.forMobile(settings.alignment);
    final isSplit = DesktopLyricsAlignment.isSplit(effectiveAlignment);
    final textAlign = switch (effectiveAlignment) {
      DesktopLyricsAlignment.left => TextAlign.left,
      DesktopLyricsAlignment.right => TextAlign.right,
      _ => TextAlign.center,
    };
    final lineAlignment = switch (effectiveAlignment) {
      DesktopLyricsAlignment.left => Alignment.centerLeft,
      DesktopLyricsAlignment.right => Alignment.centerRight,
      _ => Alignment.center,
    };

    return Container(
      height: 110,
      width: double.infinity,
      decoration: CqSquircleDecoration(
        color: const Color(0xFF161622),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Container(
        color: Color(
          settings.backgroundColor,
        ).withValues(alpha: settings.opacity),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = constraints.maxWidth;

            final showTranslation =
                settings.showTranslation && !isDesktopFormFactor;

            Widget previewTranslation({
              required double width,
              required Alignment align,
              required TextAlign textAlign,
            }) {
              return Align(
                alignment: align,
                child: LyricsKaraokeLine(
                  text: 'Listen to what I want to hear',

                  fontSize: settings.fontSize * 0.62,
                  playedColor: playedColor,

                  unplayedColor: unplayedColor,
                  progress: 0.0,
                  availableWidth: width,
                  alignment: textAlign,
                  textOpacity: settings.textOpacity * 0.65,
                  fontWeight: FontWeight.bold,
                ),
              );
            }

            final Widget body;
            if (settings.singleLine) {
              final currentLine = Align(
                alignment: lineAlignment,
                child: LyricsKaraokeLine(
                  text: 'CoolQuack 听我想听',
                  fontSize: settings.fontSize,
                  playedColor: playedColor,
                  unplayedColor: unplayedColor,
                  progress: 0.45,
                  availableWidth: availableWidth,
                  alignment: textAlign,
                  textOpacity: settings.textOpacity,
                  fontWeight: FontWeight.bold,
                ),
              );
              body = !showTranslation
                  ? currentLine
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        currentLine,
                        const SizedBox(height: 2),
                        previewTranslation(
                          width: availableWidth,
                          align: lineAlignment,
                          textAlign: textAlign,
                        ),
                      ],
                    );
            } else {
              final dualLineWidth = availableWidth - 40.0;
              final effectiveDualWidth = dualLineWidth > 0
                  ? dualLineWidth
                  : availableWidth;
              final dualFontSize = settings.fontSize * 0.82;

              Widget previewLine({
                required String text,
                required bool active,
                required Alignment align,
                required TextAlign align2,
              }) {
                return Align(
                  alignment: align,
                  child: LyricsKaraokeLine(
                    text: text,
                    fontSize: dualFontSize,

                    playedColor: playedColor,
                    unplayedColor: unplayedColor,
                    progress: active ? 0.45 : 0.0,
                    availableWidth: effectiveDualWidth,
                    alignment: align2,
                    textOpacity: active
                        ? settings.textOpacity
                        : settings.textOpacity * 0.65,
                    fontWeight: FontWeight.bold,
                  ),
                );
              }

              body = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  previewLine(
                    text: 'CoolQuack 听我想听',
                    active: true,
                    align: isSplit ? Alignment.centerLeft : lineAlignment,
                    align2: isSplit ? TextAlign.left : textAlign,
                  ),

                  if (showTranslation) ...[
                    const SizedBox(height: 2),
                    previewTranslation(
                      width: effectiveDualWidth,
                      align: isSplit ? Alignment.centerLeft : lineAlignment,
                      textAlign: isSplit ? TextAlign.left : textAlign,
                    ),
                  ],
                  const SizedBox(height: 6),
                  previewLine(
                    text: '让音乐更自由',
                    active: false,
                    align: isSplit ? Alignment.centerRight : lineAlignment,
                    align2: isSplit ? TextAlign.right : textAlign,
                  ),
                ],
              );
            }

            return FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(width: availableWidth, child: body),
            );
          },
        ),
      ),
    );
  }
}
