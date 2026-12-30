import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import 'download_location_settings.dart';
import 'download_name_template_settings.dart';
import 'download_quality_settings.dart';
import 'settings_widgets.dart';

class StorageSettingsSection extends StatelessWidget {
  const StorageSettingsSection({
    super.key,
    required this.player,
    required this.onOpenManager,
    this.downloads,
  });

  final DownloadController? downloads;
  final PlayerController player;
  final VoidCallback onOpenManager;

  @override
  Widget build(BuildContext context) {
    final downloads = this.downloads;
    final children = <Widget>[];
    if (!Platform.isIOS) {
      children.add(const DownloadLocationSettings());
      if (downloads != null) {
        children.add(const SettingsDivider());
        children.add(
          DownloadQualitySettings(downloads: downloads, player: player),
        );
        children.add(const SettingsDivider());

        children.add(const DownloadNameTemplateSettings());

        children.add(const SettingsDivider());
        children.add(_SaveLyricsFileTile(downloads: downloads));
        children.add(const SettingsDivider());
        children.add(_SaveCoverFileTile(downloads: downloads));
      }
      children.add(const SettingsDivider());
    }
    children.add(
      SettingsTile(
        icon: Icons.storage_rounded,
        title: '缓存管理',
        subtitle: '查看和清理缓存',
        onTap: onOpenManager,
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: '存储与下载'),
        const SizedBox(height: 8),
        SettingsCard(children: children),
        const SizedBox(height: 20),
      ],
    );
  }
}

class _SaveLyricsFileTile extends StatelessWidget {
  const _SaveLyricsFileTile({required this.downloads});

  final DownloadController downloads;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: downloads,
      builder: (context, _) {
        return SettingsSwitchTile(
          icon: Icons.lyrics_outlined,
          title: '同时保存 LRC 歌词',
          subtitle: '下载时额外保留一份同名歌词文件；内嵌失败会自动保存',
          value: downloads.saveLyricsFile,
          onChanged: downloads.setSaveLyricsFile,
        );
      },
    );
  }
}

class _SaveCoverFileTile extends StatelessWidget {
  const _SaveCoverFileTile({required this.downloads});

  final DownloadController downloads;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: downloads,
      builder: (context, _) {
        return SettingsSwitchTile(
          icon: Icons.image_outlined,
          title: '同时保存封面',
          subtitle: '下载时把歌曲封面保存为同名图片文件',
          value: downloads.saveCoverFile,
          onChanged: downloads.setSaveCoverFile,
        );
      },
    );
  }
}
