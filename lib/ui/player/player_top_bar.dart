import 'dart:async';

import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/player_logic.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import '../pages/desktop_lyrics_settings_page.dart';
import '../widgets/desktop_anchored_menu.dart';
import '../widgets/playback_speed_sheet.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/toast.dart';
import 'lyric_offset_sheet.dart';
import 'player_controls.dart';
import 'song_info_sheet.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class PlayerPageIndicator extends StatelessWidget {
  const PlayerPageIndicator({
    super.key,
    required this.currentPage,
    this.onPageSelected,
  });

  final int currentPage;
  final ValueChanged<int>? onPageSelected;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [_buildDot(0), const SizedBox(width: 4), _buildDot(1)],
    );
  }

  Widget _buildDot(int pageIndex) {
    final active = currentPage == pageIndex;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onPageSelected?.call(pageIndex),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: active ? 14.0 : 4.0,
          height: 3.5,
          decoration: CqSquircleDecoration(
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(2.0),
          ),
        ),
      ),
    );
  }
}

class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.player,
    required this.auth,
    required this.song,
    required this.onClose,
    required this.onArtistTap,
    this.currentPage,
    this.onPageSelected,
    this.onVerticalDragDown,
    this.onVerticalDragStart,
    this.onVerticalDragUpdate,
    this.onVerticalDragEnd,
    this.onVerticalDragCancel,
  });

  final PlayerController player;
  final AuthController auth;
  final Song song;
  final VoidCallback onClose;
  final ValueChanged<Song> onArtistTap;
  final int? currentPage;
  final ValueChanged<int>? onPageSelected;
  final GestureDragDownCallback? onVerticalDragDown;
  final GestureDragStartCallback? onVerticalDragStart;
  final GestureDragUpdateCallback? onVerticalDragUpdate;
  final GestureDragEndCallback? onVerticalDragEnd;
  final GestureDragCancelCallback? onVerticalDragCancel;

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (currentPage != null) {
      content = Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              color: Colors.white,
              onPressed: onClose,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            Expanded(
              child: Center(
                child: PlayerPageIndicator(
                  currentPage: currentPage!,
                  onPageSelected: onPageSelected,
                ),
              ),
            ),
            Builder(
              builder: (moreButtonContext) => IconButton(
                tooltip: '更多',
                color: Colors.white,
                onPressed: () => _showMoreSheet(moreButtonContext),
                icon: const CqIcon(
                  CqIconKind.more,
                  icon: Icons.more_horiz_rounded,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      content = AnimatedBuilder(
        animation: auth,
        builder: (context, _) {
          final liked = auth.isLiked(song);
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 16, 6),
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回',
                  color: Colors.white,
                  onPressed: onClose,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
                const SizedBox(width: 4),

                const Spacer(),
                IconButton(
                  tooltip: liked ? '取消喜欢' : '喜欢',
                  color: Colors.white,
                  onPressed: song.source == SongSource.kugou
                      ? () => toggleLikeWithFeedback(auth, song)
                      : null,
                  icon: liked
                      ? const CqIcon(
                          CqIconKind.favorite,
                          icon: Icons.favorite_rounded,
                          color: Colors.white,
                        )
                      : const Icon(
                          Icons.favorite_border_rounded,
                          color: Colors.white,
                        ),
                ),
                const SizedBox(width: 8),
                PlayerAudioQualityPill(player: player),
                const SizedBox(width: 8),
                Builder(
                  builder: (moreButtonContext) => IconButton(
                    tooltip: '更多',
                    color: Colors.white,
                    onPressed: () => _showMoreSheet(moreButtonContext),
                    icon: const CqIcon(
                      CqIconKind.more,
                      icon: Icons.more_horiz_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragDown: onVerticalDragDown,
      onVerticalDragStart: onVerticalDragStart,
      onVerticalDragUpdate: onVerticalDragUpdate,
      onVerticalDragEnd: onVerticalDragEnd,
      onVerticalDragCancel: onVerticalDragCancel,
      child: content,
    );
  }

  void _showMoreSheet(BuildContext context) {
    showPlayerMoreSheet(
      context: context,
      player: player,
      auth: auth,
      song: song,
      anchor: anchorBelow(context),
    );
  }
}

void showPlayerMoreSheet({
  required BuildContext context,
  required PlayerController player,
  required AuthController auth,
  required Song song,
  Offset? anchor,
}) {
  showSongActionSheet(
    context: context,
    song: song,
    anchor: anchor,
    actions: [
      if (song.source == SongSource.kugou)
        SongSheetAction(
          icon: Icons.playlist_add_rounded,
          title: '添加到歌单',
          isGrid: true,
          onTap: () =>
              showAddToPlaylistSheet(context: context, auth: auth, song: song),
        ),
      SongSheetAction(
        icon: Icons.speed_rounded,
        title: '倍速',
        subtitle: player.playbackSpeedLabel,
        isGrid: true,
        onTap: () => showPlaybackSpeedSheet(context: context, player: player),
      ),
      SongSheetAction(
        icon: Icons.high_quality_rounded,
        title: '音质',
        subtitle: player.audioQuality.badge,
        isGrid: true,
        onTap: () => showAudioQualityPicker(context, player),
      ),
      SongSheetAction(
        icon: Icons.info_outline_rounded,
        title: '歌曲信息',
        isGrid: true,
        onTap: () => showSongInfoSheet(
          context: context,
          player: player,
          auth: auth,
          song: song,
        ),
      ),

      SongSheetAction(
        icon: Icons.auto_awesome_rounded,
        title: '高潮',
        onTap: () async {
          final ok = await player.playClimaxPreview();
          if (!ok) Toast.error('暂无高潮片段');
        },
      ),

      SongSheetAction(
        icon: Icons.bedtime_rounded,
        title: '定时',
        onTap: () => showSleepTimerSheet(context: context, player: player),
      ),

      SongSheetAction(
        icon: Icons.timer_rounded,
        title: '歌词进度',
        subtitle: PlayerLyricOffsetLogic.formatSigned(player.lyricOffset),
        active: player.hasLyricOffset,
        onTap: () {
          if (!context.mounted) return;
          if (isDesktopFormFactor) {
            unawaited(
              showLyricOffsetMenu(
                context,
                player: player,
                anchor: anchor ?? anchorBelow(context),
              ),
            );
          } else {
            unawaited(
              showLyricOffsetSheet(context, player: player, song: song),
            );
          }
        },
      ),

      if (player.isDesktopLyricsSupported) ...[
        SongSheetAction(
          icon: player.desktopLyricsEnabled
              ? Icons.lyrics_rounded
              : Icons.lyrics_outlined,
          title: '桌面歌词',
          onTap: () async {
            await player.setDesktopLyricsEnabled(!player.desktopLyricsEnabled);
          },
        ),
        if (player.desktopLyricsEnabled)
          SongSheetAction(
            icon: Icons.tune_rounded,
            title: '歌词设置',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => DesktopLyricsSettingsPage(player: player),
              ),
            ),
          ),
      ],
    ],
  );
}
