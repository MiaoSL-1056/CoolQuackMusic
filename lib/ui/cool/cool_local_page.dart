import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../player/song_tap_handler.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/toast.dart';
import 'cool_widgets.dart';

/// 侧栏「本地」入口：与极简收藏页完全一致的单列歌曲列表。
///
/// 扫描/筛选/目录管理等详细能力仍保留在「我的 → 本地」进入的
/// `LocalSongsPage`，这里只做列表播放与长按操作，不叠加统计和搜索栏。
class CoolLocalSongsPage extends StatelessWidget {
  const CoolLocalSongsPage({
    super.key,
    required this.player,
    required this.auth,
    required this.localMusic,
    this.topPadding = 0,
  });

  final PlayerController player;
  final AuthController auth;
  final LocalMusicController localMusic;
  final double topPadding;

  void _play(BuildContext context, Song song, List<Song> songs) {
    if (openPlayerIfSameSong(context, player: player, auth: auth, song: song)) {
      return;
    }
    player.playSong(song, queue: List<Song>.of(songs));
  }

  Future<void> _rescan() async {
    await localMusic.scanLocalMusic();
    if (localMusic.songs.isNotEmpty) {
      Toast.success('扫描完成');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([localMusic, player]),
      builder: (context, _) {
        if (localMusic.isScanning) {
          return const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
          );
        }
        if (!LocalMusicController.isDesktopScanSupported &&
            !localMusic.hasPermission) {
          return _empty(
            context,
            message: '授予音频访问权限后即可显示本地音乐',
            icon: Icons.lock_outline_rounded,
            action: CoolPill(
              label: '授予权限',
              icon: Icons.security_rounded,
              onTap: () async {
                final granted = await localMusic.requestPermission();
                if (granted) {
                  Toast.success('授权成功，正在扫描本地音乐');
                } else {
                  Toast.error('未授予音频访问权限');
                }
              },
            ),
          );
        }
        if (LocalMusicController.isDesktopScanSupported &&
            localMusic.desktopRoots.isEmpty) {
          return _empty(
            context,
            message: '请在「我的 → 本地」中添加音乐目录',
            icon: Icons.folder_open_rounded,
          );
        }
        final songs = localMusic.songs;
        if (songs.isEmpty) {
          return _empty(
            context,
            message: '还没有扫描到本地音乐',
            icon: Icons.library_music_rounded,
            action: CoolPill(
              label: '重新扫描',
              icon: Icons.refresh_rounded,
              onTap: _rescan,
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _rescan,
          child: ListView.builder(
            itemExtent: 68,
            padding: EdgeInsets.only(top: topPadding + 6, bottom: 140),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: songs.length,
            itemBuilder: (context, index) {
              final song = songs[index];
              final current = player.currentSong;
              final active =
                  current != null &&
                  song.hash.isNotEmpty &&
                  current.hash == song.hash;
              return CoolSongRow(
                song: song,
                coverSize: 52,
                active: active,
                onTap: () => _play(context, song, songs),
                onLongPress: () => _showActions(context, song),
                trailing: CoolPress(
                  scale: .9,
                  onTap: () => _showActions(context, song),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 20,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _empty(
    BuildContext context, {
    required String message,
    required IconData icon,
    Widget? action,
  }) {
    return ListView(
      padding: EdgeInsets.fromLTRB(22, topPadding + 80, 22, 140),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        CoolEmpty(message: message, icon: icon),
        if (action != null) Center(child: action),
      ],
    );
  }

  void _showActions(BuildContext context, Song song) {
    showSongActionSheet(
      context: context,
      song: song,
      actions: [
        SongSheetAction(
          icon: Icons.queue_music_rounded,
          title: '下一首播放',
          onTap: () => addSongToQueueWithFeedback(
            context: context,
            player: player,
            song: song,
          ),
        ),
      ],
    );
  }
}
