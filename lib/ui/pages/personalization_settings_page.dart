import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../adaptive_layout.dart';
import '../background_crop.dart';
import '../form_factor.dart';
import '../settings/car_display_settings_section.dart';
import '../settings/playback_settings_section.dart';
import '../settings/settings_widgets.dart';
import '../widgets/background_crop_view.dart';
import '../widgets/theme_mode_selector.dart';
import '../widgets/lyric_motion_style_sheet.dart';
import '../widgets/lyric_style_sheet.dart';
import '../widgets/toast.dart';
import 'background_crop_page.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class PersonalizationSettingsPage extends StatefulWidget {
  const PersonalizationSettingsPage({
    super.key,
    required this.themeController,
    this.player,
    this.lockUiStyle = false,
  });

  final ThemeController themeController;

  final PlayerController? player;

  final bool lockUiStyle;

  @override
  State<PersonalizationSettingsPage> createState() =>
      _PersonalizationSettingsPageState();
}

class _PersonalizationSettingsPageState
    extends State<PersonalizationSettingsPage> {
  bool _pickingBackgroundImage = false;

  Future<void> _applyUiStyle(UiStyle style) async {
    final tc = widget.themeController;
    if (tc.uiStyle == style) return;
    await tc.setUiStyle(style);
    if (!mounted) return;
    Toast.show(
      style == UiStyle.coolQuack ? '已切换到 CoolQuack 主题' : '已切换到 MD3 主题',
      type: ToastType.success,
    );
  }

  Future<void> _selectLyricMotionStyle(BuildContext context) async {
    final player = widget.player;
    if (player == null) return;
    final style = await showLyricMotionStyleSheet(
      context: context,
      selected: player.lyricMotionStyle,
    );
    if (style == null) return;
    await player.setLyricMotionStyle(style);
  }

  Future<void> _selectLyricStyle(BuildContext context) async {
    final player = widget.player;
    if (player == null) return;
    final appearance = await showLyricStyleSheet(
      context: context,
      selected: player.lyricAppearance,
    );
    if (appearance == null) return;
    await player.setLyricAppearance(appearance);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('外观与个性化')),
      body: AnimatedBuilder(
        animation: widget.themeController,
        builder: (context, _) {
          final tc = widget.themeController;
          var legacyGrouping = false;
          try {
            legacyGrouping = tc.legacySettingsGrouping;
          } catch (_) {}
          return ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, tc.isCoolQuack ? 140 : 32),
            children: [
              SectionHeader(title: '外观模式'),
              const SizedBox(height: 8),
              SettingsCard(
                children: [
                  ThemeModeSelector(
                    currentMode: tc.themeMode,
                    onChanged: (mode) => tc.setThemeMode(mode),
                  ),
                  if (tc.isCoolQuack) ...[
                    const SettingsDivider(),
                    SettingsSwitchTile(
                      icon: Icons.dark_mode_rounded,
                      title: '深色界面',
                      value: Theme.of(context).brightness == Brightness.dark,
                      onChanged: (v) =>
                          tc.setThemeMode(v ? ThemeMode.dark : ThemeMode.light),
                    ),
                    const SettingsDivider(),
                    SettingsSwitchTile(
                      icon: Icons.blur_on_rounded,
                      title: '液态玻璃',
                      value: tc.glassEnabled,
                      onChanged: (v) => tc.setGlassEnabled(v),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),

              if (!tc.isCoolQuack) ...[
                SectionHeader(title: '配色方案'),
                const SizedBox(height: 8),
                SettingsCard(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: ThemeController.presetColors.map((preset) {
                          final selected = tc.seedColor == preset.color;

                          final shown = tc.googlePalette
                              ? ColorScheme.fromSeed(
                                  seedColor: preset.color,
                                ).primary
                              : preset.color;
                          return _ColorDot(
                            color: shown,
                            label: preset.name,
                            selected: selected,
                            onTap: () {
                              if (tc.isCoolQuack) {
                                Toast.info('CoolQuack 主题固定使用默认主题色');
                                return;
                              }
                              tc.setSeedColor(preset.color);
                            },
                          );
                        }).toList(),
                      ),
                    ),
                    const SettingsDivider(),

                    SettingsSwitchTile(
                      icon: Icons.palette_outlined,
                      title: '谷歌风格配色',
                      subtitle: '关闭为纯色主题，打开用 Material You 动态取色',
                      value: tc.googlePalette,
                      onChanged: (v) => tc.setGooglePalette(v),
                    ),
                    if (tc.hasCustomSeedColor) ...[
                      const SettingsDivider(),
                      SettingsTile(
                        icon: Icons.refresh_rounded,
                        title: '恢复默认配色',
                        onTap: () =>
                            tc.setSeedColor(ThemeController.defaultSeedColor),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 24),

              SectionHeader(title: '全局背景图'),
              const SizedBox(height: 8),
              SettingsCard(
                children: [
                  SettingsSwitchTile(
                    icon: Icons.image_rounded,
                    iconColor: colorScheme.primary,
                    title: '启用自定义背景',
                    subtitle: '在各页面和播放界面持续显示',
                    value: tc.backgroundEnabled,
                    onChanged:
                        tc.backgroundImagePath == null ||
                            _pickingBackgroundImage
                        ? null
                        : (value) => tc.setBackgroundEnabled(value),
                  ),
                  const SettingsDivider(),
                  SettingsTile(
                    icon: Icons.photo_library_rounded,
                    iconColor: colorScheme.primary,
                    title: '选择背景图',
                    subtitle: _pickingBackgroundImage
                        ? '正在处理图片…'
                        : tc.backgroundImagePath == null
                        ? '点击从相册选择图片'
                        : '已选择背景图',
                    onTap: _pickingBackgroundImage ? null : () => _pickImage(),
                  ),
                  if (tc.backgroundImagePath != null) ...[
                    const SettingsDivider(),
                    SettingsTile(
                      icon: Icons.crop_free_rounded,
                      iconColor: colorScheme.primary,
                      title: '调整背景位置',
                      subtitle: '拖动或缩放，决定画面显示哪一部分',
                      onTap: _pickingBackgroundImage
                          ? null
                          : () => _adjustBackgroundCrop(context),
                    ),
                    const SettingsDivider(),
                    SettingsTile(
                      icon: Icons.visibility_rounded,
                      iconColor: colorScheme.primary,
                      title: '背景预览',
                      subtitle: '点击查看当前背景效果',
                      onTap: () =>
                          _showPreview(context, tc.backgroundImagePath!),
                    ),
                    const SettingsDivider(),
                    _BackgroundOpacitySlider(
                      value: tc.backgroundOpacity,
                      onChanged: (v) => tc.setBackgroundOpacity(v),
                    ),
                    const SettingsDivider(),
                    SettingsTile(
                      icon: Icons.delete_outline_rounded,
                      title: '移除背景图',
                      titleColor: colorScheme.error,
                      onTap: _pickingBackgroundImage
                          ? null
                          : () => _confirmRemove(context),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),
              if (!widget.lockUiStyle) ...[
                SectionHeader(title: '界面主题'),
                const SizedBox(height: 8),
                SettingsCard(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: _UiStyleChoice(
                              label: 'MD3',
                              selected: tc.uiStyle == UiStyle.material,
                              onTap: () => _applyUiStyle(UiStyle.material),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _UiStyleChoice(
                              label: 'CoolQuack',
                              image: 'lib/assets/coolquack/favorite.png',
                              selected: tc.uiStyle == UiStyle.coolQuack,
                              onTap: () => _applyUiStyle(UiStyle.coolQuack),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SettingsDivider(),

                    SettingsTile(
                      icon: Icons.rocket_launch_rounded,
                      title: '启动页面',
                      subtitle: tc.startupPage.label,
                      onTap: () => _selectStartupPage(context),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
              ],

              SectionHeader(title: '设置分组'),
              const SizedBox(height: 8),
              SettingsCard(
                children: [
                  SettingsSwitchTile(
                    icon: Icons.view_list_rounded,
                    title: '旧版设置分组',
                    subtitle: '恢复上一版设置项排布',
                    value: legacyGrouping,
                    onChanged: (v) {
                      try {
                        tc.setLegacySettingsGrouping(v);
                      } catch (_) {}
                    },
                  ),
                ],
              ),
              const SizedBox(height: 24),

              if (widget.player != null) ...[
                SectionHeader(title: '歌词样式'),
                const SizedBox(height: 8),
                SettingsCard(
                  children: [
                    SettingsTile(
                      icon: Icons.animation_rounded,
                      title: '歌词动效',
                      subtitle:
                          '${widget.player!.lyricMotionStyle.label}  '
                          '${widget.player!.lyricMotionStyle.description}',
                      onTap: () => _selectLyricMotionStyle(context),
                    ),
                    if (!isDesktopFormFactor) ...[
                      const SettingsDivider(),
                      SettingsTile(
                        icon: Icons.format_align_left_rounded,
                        title: '歌词样式',
                        subtitle: lyricAppearanceSummary(
                          widget.player!.lyricAppearance,
                        ),
                        onTap: () => _selectLyricStyle(context),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 24),
              ],

              SectionHeader(title: '字体与布局'),
              const SizedBox(height: 8),
              SettingsCard(
                children: [
                  SettingsTile(
                    icon: Icons.text_fields_rounded,
                    title: '字体大小',
                    subtitle: fontScaleLabel(tc.fontScale),
                    onTap: () => _selectFontScale(context),
                  ),
                  const SettingsDivider(),
                  SettingsTile(
                    icon: Icons.font_download_outlined,
                    title: '应用字体',
                    subtitle: ThemeController.appFontOptions
                        .firstWhere((o) => o.$1 == tc.appFont)
                        .$2,
                    onTap: () => _selectAppFont(context),
                  ),

                  const SettingsDivider(),

                  SettingsSwitchTile(
                    icon: Icons.cloud_rounded,
                    title: '云盘入口并入快捷区',
                    subtitle: '关闭时在「我的」页底部单独显示（默认）；打开后并入顶部快捷区',
                    value: tc.libraryCloudInQuickGrid,
                    onChanged: (value) => tc.setLibraryCloudInQuickGrid(value),
                  ),
                  if (!isDesktopFormFactor) ...[
                    const SettingsDivider(),
                    SettingsSwitchTile(
                      icon: Icons.screen_rotation_rounded,
                      title: '横屏模式',
                      subtitle: '允许手机横屏时自动旋转（平板默认开启）',
                      value: tc.landscapeEnabled,
                      onChanged: (value) {
                        tc.setLandscapeEnabled(
                          value,
                          AdaptiveLayout.isTablet(context),
                        );
                      },
                    ),
                    const SettingsDivider(),
                    SettingsSwitchTile(
                      icon: Icons.directions_car_rounded,
                      title: '车机模式',
                      subtitle: '横屏时使用左侧播放面板布局并放大文字',
                      value: tc.carModeEnabled,
                      onChanged: (value) async {
                        final persisted = await tc.setCarModeEnabled(value);
                        if (!persisted) {
                          Toast.error('车机模式设置未能保存，重启后可能恢复原状');
                          return;
                        }

                        if (!tc.isAutomotiveDevice) {
                          Toast.show(
                            '车机模式已切换，建议重启应用以同步通知栏显示方式',
                            duration: const Duration(seconds: 4),
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),

              if (!isDesktopFormFactor && tc.carModeEnabled) ...[
                const SizedBox(height: 24),
                CarDisplaySettingsSection(theme: tc, player: widget.player),
              ],

              if (tc.backgroundImagePath != null) ...[
                const SizedBox(height: 24),
                SectionHeader(title: '当前背景预览'),
                const SizedBox(height: 8),
                _BackgroundPreviewCard(
                  imagePath: tc.backgroundImagePath!,
                  opacity: tc.backgroundOpacity,
                  crop: tc.backgroundCrop,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _selectStartupPage(BuildContext context) async {
    final tc = widget.themeController;
    final selected = await showCoolChoiceSheet<StartupPage>(
      context: context,
      title: '启动页面',
      selectedOf: () => tc.startupPage,
      options: [
        for (final page
            in (tc.isCoolQuack
                ? StartupPage.coolOptions
                : StartupPage.md3Options))
          CoolChoiceOption(value: page, label: page.label),
      ],
    );
    if (selected != null) {
      await tc.setStartupPage(selected);
    }
  }

  Future<void> _selectAppFont(BuildContext context) async {
    final tc = widget.themeController;
    await showCoolBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '应用字体',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                for (final option in ThemeController.appFontOptions)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      option.$1 == tc.appFont
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: option.$1 == tc.appFont
                          ? Theme.of(sheetContext).colorScheme.primary
                          : Theme.of(sheetContext).colorScheme.outline,
                    ),
                    title: Text(option.$2),
                    subtitle: Text(option.$3),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      tc.setAppFont(option.$1);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _selectFontScale(BuildContext context) async {
    final tc = widget.themeController;
    Widget buildOptions(BuildContext ctx) {
      final colorScheme = Theme.of(ctx).colorScheme;
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      return Container(
        decoration: CqSquircleDecoration(
          color: isDark ? Colors.white.withValues(alpha: .06) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: .10)
                : Colors.white.withValues(alpha: .92),
            width: 1.1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? .18 : .06),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: CqClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final scale in ThemeController.fontScaleOptions) ...[
                InkWell(
                  mouseCursor: isDesktopFormFactor
                      ? SystemMouseCursors.click
                      : null,
                  onTap: () => Navigator.of(ctx).pop(scale),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          scale == tc.fontScale
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: scale == tc.fontScale
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant.withValues(
                                  alpha: .6,
                                ),
                          size: 22,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fontScaleLabel(scale),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                scale == 1.0
                                    ? '默认大小'
                                    : '整体放大 ${((scale - 1) * 100).round()}%',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (scale != ThemeController.fontScaleOptions.last)
                  Divider(
                    height: 1,
                    indent: 52,
                    color: colorScheme.outlineVariant.withValues(alpha: .24),
                  ),
              ],
            ],
          ),
        ),
      );
    }

    final selected = await showCoolBottomSheet<double>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '字体大小',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 12),
                buildOptions(sheetContext),
              ],
            ),
          ),
        );
      },
    );

    if (selected != null) {
      await tc.setFontScale(selected);
    }
  }

  Future<void> _pickImage() async {
    if (_pickingBackgroundImage) return;

    setState(() => _pickingBackgroundImage = true);
    try {
      final source = await widget.themeController.pickBackgroundSourceFile();
      if (source == null || !mounted) return;
      final sourceProvider = buildBackgroundImageProvider(source.path);

      final crop = await Navigator.of(context, rootNavigator: true)
          .push<BackgroundCrop>(
            MaterialPageRoute(
              fullscreenDialog: true,
              builder: (_) => BackgroundCropPage(
                image: sourceProvider,
                initialCrop: BackgroundCrop.center,
              ),
            ),
          );

      await sourceProvider.evict();
      if (crop == null || !mounted) return;
      await widget.themeController.installBackgroundImage(source, crop: crop);
      if (!mounted) return;
      Toast.success('背景图已设置');
    } catch (error) {
      if (!mounted) return;
      Toast.error('选择图片失败：$error');
    } finally {
      if (mounted) {
        setState(() => _pickingBackgroundImage = false);
      } else {
        _pickingBackgroundImage = false;
      }
    }
  }

  Future<void> _adjustBackgroundCrop(BuildContext context) async {
    final tc = widget.themeController;
    final path = tc.backgroundImagePath;
    if (path == null) return;

    final crop = await Navigator.of(context, rootNavigator: true)
        .push<BackgroundCrop>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => BackgroundCropPage(
              image: buildBackgroundImageProvider(path),
              initialCrop: tc.backgroundCrop,
            ),
          ),
        );
    if (crop == null || !mounted) return;
    final saved = await tc.setBackgroundCrop(crop);
    if (!mounted) return;
    if (saved) {
      Toast.success('背景位置已更新');
    } else {
      Toast.error('背景位置保存失败，请重试');
    }
  }

  void _showPreview(BuildContext context, String path) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullBackgroundPreview(
          imagePath: path,
          opacity: widget.themeController.backgroundOpacity,
          crop: widget.themeController.backgroundCrop,
        ),
        fullscreenDialog: true,
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除背景图'),
        content: const Text('确定要移除自定义背景图吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final cleared = await widget.themeController.clearBackgroundImage();
      if (!mounted) return;

      if (cleared) {
        Toast.success('已移除背景图');
      } else {
        Toast.error('移除失败，请重试');
      }
    }
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: isDesktopFormFactor
          ? SystemMouseCursors.click
          : MouseCursor.defer,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: CqSquircleDecoration(
                color: color,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(
                        color: Theme.of(context).colorScheme.onSurface,
                        width: 3,
                      )
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: .35),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 24,
                    )
                  : null,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackgroundOpacitySlider extends StatefulWidget {
  const _BackgroundOpacitySlider({
    required this.value,
    required this.onChanged,
  });

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_BackgroundOpacitySlider> createState() =>
      _BackgroundOpacitySliderState();
}

class _BackgroundOpacitySliderState extends State<_BackgroundOpacitySlider> {
  late double _current;

  @override
  void initState() {
    super.initState();
    _current = widget.value;
  }

  @override
  void didUpdateWidget(covariant _BackgroundOpacitySlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _current = widget.value;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Icon(
              Icons.opacity_rounded,
              size: 22,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '背景透明度',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${(_current * 100).round()}%',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Slider(
                  value: _current,
                  min: 0.0,
                  max: 0.8,
                  divisions: 80,
                  label: '${(_current * 100).round()}%',
                  onChanged: (v) => setState(() => _current = v),
                  onChangeEnd: widget.onChanged,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BackgroundPreviewCard extends StatelessWidget {
  const _BackgroundPreviewCard({
    required this.imagePath,
    required this.opacity,
    required this.crop,
  });

  final String imagePath;

  final double opacity;

  final BackgroundCrop crop;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return CqClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 160,
        child: Stack(
          children: [
            Positioned.fill(
              child: BackgroundCropView(
                image: buildBackgroundImageProvider(
                  imagePath,
                  cap: backgroundPreviewDecodeCap,
                ),
                crop: crop,
                errorBuilder: (context) => Container(
                  color: colorScheme.surfaceContainerHighest,
                  child: const Center(
                    child: Icon(Icons.broken_image_rounded, size: 40),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: ColoredBox(
                color: (isDark ? const Color(0xFF06070A) : Colors.white)
                    .withValues(alpha: 1 - opacity),
              ),
            ),
            Positioned(
              left: 16,
              bottom: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: CqSquircleDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '预览效果（透明度 ${(opacity * 100).round()}%）',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: colorScheme.onPrimary,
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

class _FullBackgroundPreview extends StatelessWidget {
  const _FullBackgroundPreview({
    required this.imagePath,
    required this.opacity,
    required this.crop,
  });

  final String imagePath;
  final double opacity;
  final BackgroundCrop crop;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: const Text('背景预览')),
      body: Stack(
        children: [
          Positioned.fill(
            child: BackgroundCropView(
              image: buildBackgroundImageProvider(imagePath),
              crop: crop,
              errorBuilder: (context) =>
                  Container(color: colorScheme.surfaceContainerHighest),
            ),
          ),
          Positioned.fill(
            child: ColoredBox(
              color: (isDark ? const Color(0xFF06070A) : Colors.white)
                  .withValues(alpha: 1 - opacity),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: CqSquircleDecoration(
                      color: colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '背景透明度 ${(opacity * 100).round()}%',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '这是实际使用时的背景效果。内容卡片会叠加在背景图上方，透明度越高背景图越明显。',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UiStyleChoice extends StatelessWidget {
  const _UiStyleChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.image,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? image;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 92),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: CqSquircleDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 2.2 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (image != null)
                  CqClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      image!,
                      width: 34,
                      height: 34,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.auto_awesome_rounded,
                        size: 30,
                        color: scheme.primary,
                      ),
                    ),
                  )
                else
                  Icon(Icons.palette_outlined, size: 30, color: scheme.primary),
                const SizedBox(height: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
