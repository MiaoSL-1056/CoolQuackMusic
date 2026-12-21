import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../player/player_route.dart';
import '../widgets/toast.dart';
import '../theme/coolquack_ui.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// M3 播放页顶部栏：关闭 + 歌曲信息 + 更多，下滑关闭手势。
///
/// 与旧 `TopBar` 的差别：
/// - 不再用「居中的封面/歌词页签 + 两侧按钮」的三段结构（页签已移到
///   底部 SegmentedButton，符合 M3 的手在下方操作区惯例）；
/// - 按钮全部是 IconButton 语义（48dp 触控目标、state layer 由主题统一接管）；
/// - 下滑关闭的拖动区域整个顶栏都可拖，拇指区留给关闭按钮。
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
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: onVerticalDragDown,
      onVerticalDragStart: onVerticalDragStart,
      onVerticalDragUpdate: onVerticalDragUpdate,
      onVerticalDragEnd: onVerticalDragEnd,
      onVerticalDragCancel: onVerticalDragCancel,
      child: Column(
        children: [
          // M3 拖拽把手：下滑关闭的可发现性提示（宽 32、高 4、圆端）。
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
                // 顶栏不再显示歌名/歌手（正文已有大标题），按钮统一白色。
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


/// 迷你播放唱片入口（M3 圆形 FAB 语义，落在底部导航/迷你播放条上）。
///
/// 从旧 AppShell 的 `CenterDisc` 迁移而来：点击用 [PlayerPageRoute] 打开
/// 全屏播放页（非不透明路由，背景内容保持可见），长按切换播放/暂停。
/// 视觉从「描边唱片」改为 M3 的 `FilledIconButton`（primaryContainer 底）。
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
            backgroundColor: hasSong ? scheme.primaryContainer : scheme.surfaceContainerHigh,
            foregroundColor: hasSong ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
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
              : ClipOval(
                  child: CqDefaultCover(
                    size: 30,
                    iconSize: 20,
                  ),
                ),
        );
      },
    );
  }
}
