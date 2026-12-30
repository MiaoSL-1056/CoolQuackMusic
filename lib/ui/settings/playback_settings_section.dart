import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../form_factor.dart';
import '../pages/audio_interruption_settings_page.dart';
import '../pages/desktop_lyrics_settings_page.dart';
import '../pages/playback_history_page.dart';
import '../pages/playback_stats_page.dart';
import '../pages/status_bar_lyrics_settings_page.dart';
import '../widgets/audio_effects_sheet.dart';
import '../widgets/toast.dart';
import 'notification_buttons_settings.dart';
import 'settings_widgets.dart';
import '../cool/cool_sheet.dart';
import 'startup_play_picker.dart';

String lyricAppearanceSummary(LyricAppearance appearance) =>
    '${appearance.fontWeight.label}  '
    '${appearance.alignment.label}  '
    '行距${appearance.lineSpacing.label}';

class PlaybackSettingsSection extends StatelessWidget {
  const PlaybackSettingsSection({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.onSelectDefaultAudioQuality,
    this.onSelectLyricMotionStyle,
    this.onSelectLyricStyle,
    required this.showLyricPageSkipButtons,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final VoidCallback onSelectDefaultAudioQuality;

  final VoidCallback? onSelectLyricMotionStyle;

  final VoidCallback? onSelectLyricStyle;

  final bool showLyricPageSkipButtons;

  String _audioInterruptionSummary(PlayerController player) {
    final parts = <String>[];
    if (!player.audioInterruptionEnabled) parts.add('已阻止打断');
    if (player.autoResumeAfterInterruption) parts.add('自动恢复');
    if (player.autoPauseOnDeviceDisconnect) parts.add('断开即停');
    return parts.isEmpty ? '未开启' : parts.join('  ');
  }

  bool get _hasNotificationButtons =>
      !isDesktopFormFactor &&
      defaultTargetPlatform == TargetPlatform.android &&
      !ThemeController.instance.carModeEnabled &&
      !ThemeController.instance.isAutomotiveDevice;

  bool get _showsVoiceSearch =>
      !isDesktopFormFactor && defaultTargetPlatform == TargetPlatform.android;

  String _voiceSearchModeLabel(String mode) =>
      mode == 'first' ? '仅播首曲（插入当前队列）' : '全部结果（替换播放队列）';

  Future<void> _selectVoiceSearchMode(
    BuildContext context,
    PlayerController player,
  ) async {
    final selected = await showCoolChoiceSheet<String>(
      context: context,
      title: '语音点歌',
      selectedOf: () => player.voiceSearchMode,
      options: [
        CoolChoiceOption(value: 'all', label: _voiceSearchModeLabel('all')),
        CoolChoiceOption(value: 'first', label: _voiceSearchModeLabel('first')),
      ],
    );
    if (selected != null) {
      await player.setVoiceSearchMode(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qualityTiles = <Widget>[
      SettingsTile(
        icon: Icons.high_quality_rounded,
        title: '默认音质',
        subtitle: player.audioQuality.label,
        onTap: onSelectDefaultAudioQuality,
      ),
      const SettingsDivider(),
      SettingsSwitchTile(
        icon: Icons.auto_awesome_rounded,
        title: '智能音质',
        subtitle: '播放失败时自动降级音质重试',
        value: player.smartQualityEnabled,
        onChanged: player.setSmartQualityEnabled,
      ),
    ];
    if (player.isAudioEffectsSupported) {
      qualityTiles.add(const SettingsDivider());
      qualityTiles.add(
        SettingsTile(
          icon: Icons.graphic_eq_rounded,
          title: '音效',
          subtitle: player.audioEffectsLabel,
          onTap: () => showAudioEffectsSheet(context: context, player: player),
        ),
      );
    }
    qualityTiles.add(const SettingsDivider());
    qualityTiles.add(
      SettingsSwitchTile(
        icon: Icons.volume_up_rounded,
        title: '响度均衡',

        subtitle: !isDesktopFormFactor
            ? '基于 EBU R128 LUFS 标准化，降低各首歌曲音量差异'
            : switch (defaultTargetPlatform) {
                TargetPlatform.macOS => 'macOS 暂不支持响度分析',
                _ => '基于 EBU R128 LUFS 标准化，降低各首歌曲音量差异',
              },
        value: player.loudnessEnabled,
        onChanged: player.setLoudnessEnabled,
      ),
    );

    final behaviorTiles = <Widget>[
      SettingsSwitchTile(
        icon: Icons.queue_music_rounded,
        title: '搜索点歌替换播放队列',
        subtitle: player.searchPlayReplaceQueue
            ? '点搜索结果会以整个搜索列表作为播放队列'
            : '点搜索结果只把该曲插入当前队列，不打乱正在播放的歌单',
        value: player.searchPlayReplaceQueue,
        onChanged: player.setSearchPlayReplaceQueue,
      ),

      if (_showsVoiceSearch) ...[
        const SettingsDivider(),
        SettingsTile(
          icon: Icons.mic_rounded,
          title: '语音点歌',
          subtitle: _voiceSearchModeLabel(player.voiceSearchMode),
          onTap: () => _selectVoiceSearchMode(context, player),
        ),
      ],
      const SettingsDivider(),
      SettingsSwitchTile(
        icon: Icons.power_settings_new_rounded,
        title: '启动时自动播放',
        subtitle: '打开应用时自动播放',
        value: player.autoPlayOnStartupEnabled,
        onChanged: player.setAutoPlayOnStartupEnabled,
      ),

      if (player.autoPlayOnStartupEnabled) ...[
        const SettingsDivider(),
        SettingsTile(
          icon: Icons.playlist_play_rounded,
          title: '启动播放内容',
          subtitle: player.startupPlaySelection.summary,
          onTap: () => showStartupPlayPicker(
            context,
            player: player,
            auth: auth,
            api: api,
          ),
        ),
      ],
    ];
    if (!isDesktopFormFactor) {
      behaviorTiles.add(const SettingsDivider());
      behaviorTiles.add(
        SettingsSwitchTile(
          icon: Icons.bluetooth_audio_rounded,
          title: '连接新音频设备自动播放',
          subtitle: '连接蓝牙或耳机时自动恢复播放',
          value: player.autoPlayOnDeviceConnected,
          onChanged: player.setAutoPlayOnDeviceConnected,
        ),
      );
      behaviorTiles.add(const SettingsDivider());

      behaviorTiles.add(
        SettingsSwitchTile(
          icon: Icons.stay_current_portrait_rounded,
          title: '播放页保持屏幕常亮',
          subtitle: '仅在播放中常亮；暂停或停止后交回系统自动休眠',
          value: player.keepScreenOnEnabled,
          onChanged: player.setKeepScreenOnEnabled,
        ),
      );
      if (showLyricPageSkipButtons) {
        behaviorTiles.add(const SettingsDivider());
        behaviorTiles.add(
          SettingsSwitchTile(
            icon: Icons.skip_next_rounded,
            title: '歌词页切歌键',
            subtitle: '在歌词页底部显示上一首/下一首按钮，无需滑回封面页',
            value: player.lyricPageSkipButtonsEnabled,
            onChanged: player.setLyricPageSkipButtonsEnabled,
          ),
        );
      }
    }

    final backgroundTiles = <Widget>[];
    if (!isDesktopFormFactor) {
      backgroundTiles.add(
        SettingsTile(
          icon: Icons.block_rounded,
          title: '后台打断机制',
          subtitle: _audioInterruptionSummary(player),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AudioInterruptionSettingsPage(player: player),
            ),
          ),
        ),
      );
      backgroundTiles.add(const SettingsDivider());

      backgroundTiles.add(
        SettingsSwitchTile(
          icon: Icons.wifi_rounded,
          title: '移动数据下后台缓存',
          subtitle: player.allowCellularPrecache
              ? '蜂窝网络也会预缓存下一首'
              : '默认仅 WiFi 下预缓存，省流量',
          value: player.allowCellularPrecache,
          onChanged: player.setAllowCellularPrecache,
        ),
      );
      backgroundTiles.add(const SettingsDivider());
      backgroundTiles.add(
        SettingsSwitchTile(
          icon: Icons.timelapse_rounded,
          title: '增加听歌时长',
          subtitle: '每播放 30 分钟自动同步一次',
          value: player.addListeningTimeEnabled,
          onChanged: player.setAddListeningTimeEnabled,
        ),
      );

      if (_hasNotificationButtons) {
        backgroundTiles.add(const SettingsDivider());
        backgroundTiles.add(const NotificationButtonsSettings());
      }
    }

    final lyricTiles = <Widget>[
      SettingsTile(
        icon: Icons.animation_rounded,
        title: '歌词动效',
        subtitle:
            '${player.lyricMotionStyle.label}  '
            '${player.lyricMotionStyle.description}',
        onTap: onSelectLyricMotionStyle,
      ),

      if (!isDesktopFormFactor) ...[
        const SettingsDivider(),
        SettingsTile(
          icon: Icons.format_align_left_rounded,
          title: '歌词样式',
          subtitle: lyricAppearanceSummary(player.lyricAppearance),
          onTap: onSelectLyricStyle,
        ),
      ],
    ];
    if (player.isDesktopLyricsSupported) {
      if (lyricTiles.isNotEmpty) lyricTiles.add(const SettingsDivider());
      lyricTiles.add(
        SettingsSwitchTile(
          icon: Icons.lyrics_rounded,
          title: '桌面歌词',
          subtitle: '在其他应用上方显示歌词悬浮窗',
          value: player.desktopLyricsEnabled,
          onChanged: (value) async {
            await player.setDesktopLyricsEnabled(value);
            if (!player.desktopLyricsEnabled && value) {
              Toast.error('需要悬浮窗权限才能使用桌面歌词');
            }
          },
        ),
      );
      if (player.desktopLyricsEnabled) {
        lyricTiles.add(const SettingsDivider());
        lyricTiles.add(
          SettingsTile(
            icon: Icons.tune_rounded,
            title: '歌词设置',
            subtitle: '透明度、颜色、锁定位置等',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DesktopLyricsSettingsPage(player: player),
              ),
            ),
          ),
        );
      }
    }
    if (player.isBluetoothLyricsSupported) {
      if (lyricTiles.isNotEmpty) lyricTiles.add(const SettingsDivider());
      lyricTiles.add(
        SettingsSwitchTile(
          icon: Icons.bluetooth_rounded,
          title: '车载蓝牙歌词',
          subtitle: '通过系统广播将歌词同步到车机/第三方歌词 App',
          value: player.bluetoothLyricsEnabled,
          onChanged: player.setBluetoothLyricsEnabled,
        ),
      );

      if (player.bluetoothLyricsEnabled) {
        lyricTiles.add(const SettingsDivider());
        lyricTiles.add(
          SettingsSwitchTile(
            icon: Icons.watch_rounded,
            title: '手环 / AVRCP 歌词同步',
            subtitle: '将实时歌词同步为媒体标题，供手环、手表与车机仪表盘显示',
            value: player.bluetoothLyricsTitleSyncEnabled,
            onChanged: player.setBluetoothLyricsTitleSyncEnabled,
          ),
        );
      }
    }

    if (!isDesktopFormFactor &&
        defaultTargetPlatform == TargetPlatform.android) {
      if (lyricTiles.isNotEmpty) lyricTiles.add(const SettingsDivider());
      lyricTiles.add(
        SettingsTile(
          icon: Icons.vertical_align_top_rounded,
          title: '状态栏歌词',
          subtitle: player.statusBarLyricsSettings.enabled
              ? '已开启  贴顶悬浮显示'
              : '在屏幕顶部悬浮显示歌词',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => StatusBarLyricsSettingsPage(player: player),
            ),
          ),
        ),
      );
    }

    final dataTiles = <Widget>[
      SettingsSwitchTile(
        icon: Icons.visibility_off_rounded,
        title: '显示已下架/无版权歌曲',
        subtitle: player.showUnavailableSongs
            ? '在歌单与专辑中置灰显示，点击不会播放'
            : '不显示这些歌曲，仅在列表上方提示数量',
        value: player.showUnavailableSongs,
        onChanged: player.setShowUnavailableSongs,
      ),
      const SettingsDivider(),
      SettingsTile(
        icon: Icons.bar_chart_rounded,
        title: '播放统计',
        subtitle: '听歌时长、最常听歌手等',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => PlaybackStatsPage(player: player)),
        ),
      ),
      const SettingsDivider(),
      SettingsTile(
        icon: Icons.history_rounded,
        title: '播放历史',
        subtitle: '最近播放的歌曲',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                PlaybackHistoryPage(api: api, auth: auth, player: player),
          ),
        ),
      ),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _group('音质与音效', qualityTiles),
        _group('播放行为', behaviorTiles),
        if (backgroundTiles.isNotEmpty) _group('后台与网络', backgroundTiles),
        if (lyricTiles.isNotEmpty) _group('歌词与设备', lyricTiles),
        _group('内容与数据', dataTiles),
      ],
    );
  }

  Widget _group(String title, List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: title),
        const SizedBox(height: 8),
        SettingsCard(children: children),
        const SizedBox(height: 20),
      ],
    );
  }
}
