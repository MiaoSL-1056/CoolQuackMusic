import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../player/player_route.dart';
import '../widgets/toast.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class M3PlayerTopBar extends StatelessWidget {
  const M3PlayerTopBar({
    super.key,
    required this.song,
    required this.onClose,
    required this.onMore,
    required this.onVerticalDragDown,
    required this.onVerticalDragStart,
    required this.onVerticalDragUpdate,
    required this.onVerticalDragEnd,
    required this.onVerticalDragCancel,
  });

  final Song song;
  final VoidCallback onClose;
  final VoidCallback onMore;
  final GestureDragDownCallback onVerticalDragDown;
  final GestureDragStartCallback onVerticalDragStart;
  final GestureDragUpdateCallback onVerticalDragUpdate;
  final GestureDragEndCallback onVerticalDragEnd;
  final VoidCallback onVerticalDragCancel;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: onVerticalDragDown,
      onVerticalDragStart: onVerticalDragStart,
      onVerticalDragUpdate: onVerticalDragUpdate,
      onVerticalDragEnd: onVerticalDragEnd,
      onVerticalDragCancel: onVerticalDragCancel,
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 4),
            width: 32,
            height: 4,
            decoration: CqSquircleDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: '关闭',
                  onPressed: onClose,
                  icon: const Icon(
                    Icons.keyboard_arrow_down,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '更多',
                  onPressed: onMore,
                  icon: CqIcon(
                    CqIconKind.more,
                    icon: Icons.more_vert,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

@visibleForTesting
class CenterDisc extends StatelessWidget {
  const CenterDisc({super.key, required this.player, required this.auth});

  final PlayerController player;
  final AuthController auth;

  void _openPlayer(BuildContext context) {
    if (player.currentSong == null) {
      Toast.info('先去挑选一首喜欢的歌曲吧');
      return;
    }
    PlayerPageRoute.open(context, player: player, auth: auth);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final playing = player.isPlaying;
        final hasSong = player.currentSong != null;
        return IconButton.filledTonal(
          tooltip: hasSong ? (playing ? '正在播放' : '继续播放') : '播放',
          iconSize: 28,
          style: IconButton.styleFrom(
            backgroundColor: hasSong
                ? scheme.primaryContainer
                : scheme.surfaceContainerHigh,
            foregroundColor: hasSong
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
            minimumSize: const Size(56, 56),
          ),
          onPressed: () => _openPlayer(context),
          icon: hasSong
              ? CqIcon(
                  playing ? CqIconKind.pause : CqIconKind.play,
                  icon: playing ? Icons.pause : Icons.play_arrow,
                  size: 28,
                  color: scheme.onPrimaryContainer,
                )
              : ClipOval(child: CqDefaultCover(size: 30, iconSize: 20)),
        );
      },
    );
  }
}
