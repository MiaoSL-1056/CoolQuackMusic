import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../services/music_api.dart';
import '../settings/playback_settings_section.dart';
import '../widgets/audio_quality_sheet.dart';
import '../widgets/lyric_motion_style_sheet.dart';
import '../widgets/lyric_style_sheet.dart';

class PlaybackSettingsPage extends StatelessWidget {
  const PlaybackSettingsPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.showLyricPageSkipButtons,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;

  final bool showLyricPageSkipButtons;

  Future<void> _selectDefaultAudioQuality(BuildContext context) async {
    final quality = await showAudioQualitySheet(
      context: context,
      selected: player.audioQuality,
      title: '默认音质',
      subtitle: '新播放的歌曲会使用这个音质',
    );
    if (quality == null) return;
    await player.setAudioQuality(quality);
  }

  Future<void> _selectLyricMotionStyle(BuildContext context) async {
    final style = await showLyricMotionStyleSheet(
      context: context,
      selected: player.lyricMotionStyle,
    );
    if (style == null) return;
    await player.setLyricMotionStyle(style);
  }

  Future<void> _selectLyricStyle(BuildContext context) async {
    final appearance = await showLyricStyleSheet(
      context: context,
      selected: player.lyricAppearance,
    );
    if (appearance == null) return;
    await player.setLyricAppearance(appearance);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('播放设置')),
      body: AnimatedBuilder(
        animation: player,
        builder: (context, _) {
          return ListView(
            padding: EdgeInsets.fromLTRB(
              18,
              10,
              18,
              ThemeController.instance.isCoolQuack ? 140 : 32,
            ),
            children: [
              PlaybackSettingsSection(
                api: api,
                auth: auth,
                player: player,
                showLyricPageSkipButtons: showLyricPageSkipButtons,
                onSelectDefaultAudioQuality: () =>
                    _selectDefaultAudioQuality(context),
                onSelectLyricMotionStyle: () =>
                    _selectLyricMotionStyle(context),
                onSelectLyricStyle: () => _selectLyricStyle(context),
              ),
            ],
          );
        },
      ),
    );
  }
}
