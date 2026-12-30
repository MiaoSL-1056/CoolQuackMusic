import 'package:flutter/material.dart';

import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../widgets/toast.dart';
import 'settings_widgets.dart';
import '../cool/cool_sheet.dart';

class DownloadQualitySettings extends StatefulWidget {
  const DownloadQualitySettings({
    super.key,
    required this.downloads,
    required this.player,
  });

  final DownloadController downloads;

  final PlayerController player;

  @override
  State<DownloadQualitySettings> createState() =>
      _DownloadQualitySettingsState();
}

class _DownloadQualitySettingsState extends State<DownloadQualitySettings> {
  bool _saving = false;

  @override
  void initState() {
    super.initState();

    widget.downloads.addListener(_handleChanged);

    widget.player.addListener(_handleChanged);
  }

  @override
  void didUpdateWidget(covariant DownloadQualitySettings oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!identical(oldWidget.downloads, widget.downloads)) {
      oldWidget.downloads.removeListener(_handleChanged);
      widget.downloads.addListener(_handleChanged);
    }
    if (!identical(oldWidget.player, widget.player)) {
      oldWidget.player.removeListener(_handleChanged);
      widget.player.addListener(_handleChanged);
    }
  }

  @override
  void dispose() {
    widget.downloads.removeListener(_handleChanged);
    widget.player.removeListener(_handleChanged);
    super.dispose();
  }

  void _handleChanged() {
    if (!mounted) return;
    setState(() {});
  }

  String get _subtitle {
    final override = widget.downloads.downloadQualityOverride;
    if (override == null) {
      return '跟随播放音质（当前 ${widget.player.audioQuality.badge}）';
    }
    return '${override.label}（${override.badge}）';
  }

  Future<void> _selectQuality() async {
    if (_saving) return;
    final current = widget.downloads.downloadQualityOverride;
    final playback = widget.player.audioQuality;
    final choices = <_QualityChoice>[
      _QualityChoice(
        quality: null,
        title: '跟随播放音质',
        subtitle:
            '当前：${playback.label}（${playback.badge}）；'
            '播放音质变了下载也跟着变',
      ),
      const _QualityChoice(
        quality: AudioQuality.standard,
        title: '标准音质  128K',
        subtitle: '省流量，文件最小',
      ),
      const _QualityChoice(
        quality: AudioQuality.high,
        title: '高品音质  320K',
        subtitle: '推荐；体积与音质均衡',
      ),
      const _QualityChoice(
        quality: AudioQuality.lossless,
        title: '无损音质  FLAC',
        subtitle: '单曲约 30–50MB；该曲无无损源时自动降级',
      ),
    ];

    final currentIndex = choices.indexWhere(
      (choice) => choice.quality == current,
    );
    final selected = await showCoolChoiceSheet<int>(
      context: context,
      title: '下载音质',
      selectedOf: () => currentIndex,
      options: [
        for (var i = 0; i < choices.length; i++)
          CoolChoiceOption(
            value: i,
            label: choices[i].title,
            subtitle: choices[i].subtitle,
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final quality = choices[selected].quality;
    setState(() => _saving = true);
    try {
      await widget.downloads.setDownloadQuality(quality);

      debugPrint('[设置] 下载音质已更新: ${quality?.label ?? '跟随播放音质'}');
    } catch (error) {
      debugPrint('[设置] 保存下载音质失败: $error');
      if (mounted) Toast.error('保存下载音质失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: Icons.graphic_eq_rounded,
      title: '下载音质',
      subtitle: _subtitle,
      loading: _saving,
      onTap: _selectQuality,
    );
  }
}

class _QualityChoice {
  const _QualityChoice({
    required this.quality,
    required this.title,
    required this.subtitle,
  });

  final AudioQuality? quality;
  final String title;
  final String subtitle;
}
