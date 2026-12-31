import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import 'artwork.dart';
import 'cover_play_overlay.dart';
import 'desktop_anchored_menu.dart';
import 'marquee_text.dart';
import 'now_playing_badge.dart';
import 'song_action_sheets.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class HomeSongRow extends StatefulWidget {
  const HomeSongRow({
    super.key,
    required this.song,
    required this.queue,
    required this.onPlay,
    required this.isLiked,
    required this.onLikeTap,
    required this.auth,
    required this.player,
    required this.onViewArtist,
  });

  final Song song;
  final List<Song> queue;
  final void Function(Song song, List<Song> queue) onPlay;
  final bool isLiked;
  final VoidCallback onLikeTap;
  final AuthController auth;
  final PlayerController player;
  final VoidCallback onViewArtist;

  @override
  State<HomeSongRow> createState() => _HomeSongRowState();
}

class _HomeSongRowState extends State<HomeSongRow> {
  bool _hovered = false;

  void _showActionMenu(BuildContext context, {Offset? anchor}) {
    showSongActionSheet(
      context: context,
      song: widget.song,
      anchor: anchor,
      actions: [
        SongSheetAction(
          icon: Icons.queue_music_rounded,
          title: '下一首播放',
          onTap: () => addSongToQueueWithFeedback(
            context: context,
            player: widget.player,
            song: widget.song,
          ),
        ),
        SongSheetAction(
          icon: Icons.playlist_add_rounded,
          title: '添加到歌单',
          onTap: () => showAddToPlaylistSheet(
            context: context,
            auth: widget.auth,
            song: widget.song,
          ),
        ),
        SongSheetAction(
          icon: Icons.person_rounded,
          title: '查看歌手',
          onTap: widget.onViewArtist,
        ),
        if (widget.player.downloadController != null)
          SongSheetAction(
            icon: widget.player.downloadController!.isDownloaded(widget.song)
                ? Icons.download_done_rounded
                : Icons.download_rounded,
            title: widget.player.downloadController!.isDownloaded(widget.song)
                ? '已下载'
                : '下载',
            onTap: () => widget.player.downloadController!.download(
              widget.song,
              widget.player.audioQuality,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDesktop = isDesktopFormFactor;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final rowRadius = BorderRadius.circular(isDesktop ? 8 : 12);
    final coverRadius = isDesktop ? 6.0 : 8.0;
    final coverSize = isDesktop ? 44.0 : 48.0;

    return ExcludeSemantics(
      excluding: isDesktopPlatform,
      child: AnimatedBuilder(
        animation: widget.player,
        builder: (context, _) {
          final active =
              widget.song.hash.isNotEmpty &&
              widget.player.currentSong?.hash == widget.song.hash;
          final activeColor = colorScheme.primary;

          final hoverBg = isDark
              ? Colors.white.withValues(alpha: 0.07)
              : colorScheme.surfaceContainerHigh.withValues(alpha: 0.7);

          final rowBg = active && isDesktop
              ? activeColor.withValues(alpha: 0.10)
              : (isDesktop && _hovered ? hoverBg : Colors.transparent);

          return MouseRegion(
            cursor: isDesktop
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            onEnter: isDesktop ? (_) => setState(() => _hovered = true) : null,
            onExit: isDesktop ? (_) => setState(() => _hovered = false) : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isDesktop
                  ? null
                  : () => widget.onPlay(widget.song, widget.queue),
              onLongPress: () => _showActionMenu(context),
              onDoubleTap: isDesktop
                  ? () => widget.onPlay(widget.song, widget.queue)
                  : null,
              onSecondaryTapDown: isDesktop
                  ? (details) =>
                        _showActionMenu(context, anchor: details.globalPosition)
                  : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                padding: EdgeInsets.symmetric(
                  vertical: isDesktop ? 5 : 6,
                  horizontal: 8,
                ),
                decoration: CqSquircleDecoration(
                  color: rowBg,
                  borderRadius: rowRadius,
                ),

                foregroundDecoration: CqSquircleDecoration(
                  borderRadius: rowRadius,
                  border: Border.all(
                    color: active && isDesktop
                        ? activeColor.withValues(alpha: 0.28)
                        : Colors.transparent,
                    width: 1,
                  ),
                ),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        CoverPlayOverlay(
                          enabled: isDesktop,
                          isHovered: _hovered,
                          isCurrent: active,
                          isPlaying: active && widget.player.isPlaying,
                          onPause: () => widget.player.togglePlay(),
                          onResume: () => widget.player.togglePlay(),
                          borderRadius: coverRadius,
                          buttonSize: isDesktop ? 28 : 32,
                          iconSize: isDesktop ? 18 : 22,
                          buttonColor: Colors.black54,
                          iconColor: Colors.white,
                          onPlay: () =>
                              widget.onPlay(widget.song, widget.queue),
                          cover: Artwork(
                            url: widget.song.coverUrl,
                            size: coverSize,
                            borderRadius: coverRadius,
                          ),
                        ),
                        if (active && !isDesktop)
                          Positioned(
                            right: 3,
                            bottom: 3,
                            child: DecoratedBox(
                              decoration: CqSquircleDecoration(
                                color: Theme.of(
                                  context,
                                ).colorScheme.surface.withValues(alpha: .88),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: NowPlayingBadge(
                                  active: active,
                                  playing: widget.player.isPlaying,
                                  color: activeColor,
                                  size: isDesktop ? 12 : 13,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarqueeText.text(
                            widget.song.title,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  color: active ? activeColor : null,
                                  fontWeight: FontWeight.w600,
                                  fontSize: isDesktop ? 14 : 15,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: active
                                      ? activeColor.withValues(alpha: .72)
                                      : colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w400,
                                  fontSize: isDesktop ? 12 : 12.5,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      mouseCursor: SystemMouseCursors.click,
                      onPressed: widget.onLikeTap,
                      icon: widget.isLiked
                          ? CqIcon(
                              CqIconKind.favorite,
                              icon: Icons.favorite_rounded,
                              size: isDesktop ? 20 : 22,
                              color: Colors.redAccent,
                            )
                          : Icon(
                              Icons.favorite_border_rounded,
                              color: colorScheme.outline,
                              size: isDesktop ? 20 : 22,
                            ),
                      visualDensity: VisualDensity.compact,
                    ),
                    Builder(
                      builder: (moreButtonContext) {
                        return IconButton(
                          tooltip: '更多',
                          mouseCursor: SystemMouseCursors.click,
                          onPressed: () => _showActionMenu(
                            moreButtonContext,
                            anchor: anchorBelow(moreButtonContext),
                          ),
                          icon: CqIcon(
                            CqIconKind.more,
                            icon: Icons.more_horiz_rounded,
                            size: isDesktop ? 18 : 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          iconSize: isDesktop ? 18 : 20,
                          visualDensity: VisualDensity.compact,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
