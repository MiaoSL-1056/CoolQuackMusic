import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import 'artwork.dart';
import 'marquee_text.dart';
import 'now_playing_badge.dart';
import 'toast.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';
import '../../core/utils/app_haptics.dart';

class AppSongRow extends StatefulWidget {
  const AppSongRow({
    super.key,
    required this.song,
    required this.player,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing = const [],
    this.highlighted = false,
    this.excludeSemantics = false,
    this.showDownloadedBadge = true,
    this.unavailable = false,
    this.onLongPress,
    this.onSecondaryTapDown,
    this.homeStyle = false,
  });

  final Song song;
  final PlayerController player;
  final VoidCallback onTap;

  final VoidCallback? onLongPress;

  final ValueChanged<Offset>? onSecondaryTapDown;

  final bool homeStyle;

  final String? subtitle;

  final Widget? leading;

  final List<Widget> trailing;

  final bool highlighted;
  final bool excludeSemantics;

  final bool showDownloadedBadge;

  final bool unavailable;

  @override
  State<AppSongRow> createState() => _AppSongRowState();
}

class _AppSongRowState extends State<AppSongRow> {
  var _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return MouseRegion(
      cursor: widget.unavailable
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: ExcludeSemantics(
        excluding: widget.excludeSemantics,
        child: AnimatedBuilder(
          animation: widget.player,
          builder: (context, _) {
            final song = widget.song;
            final player = widget.player;
            final unavailable = widget.unavailable;
            final active =
                !unavailable &&
                song.hash.isNotEmpty &&
                player.currentSong?.hash == song.hash;
            final activeColor = colorScheme.primary;
            final mutedColor = colorScheme.onSurface.withValues(alpha: .45);
            final bgColor = widget.homeStyle
                ? Colors.transparent
                : widget.highlighted
                ? activeColor.withValues(alpha: .10)
                : active
                ? activeColor.withValues(alpha: .08)
                : _hovering && !unavailable
                ? (isDark
                      ? Colors.white.withValues(alpha: .06)
                      : colorScheme.surfaceContainerHighest.withValues(
                          alpha: .5,
                        ))
                : Colors.transparent;

            final fullBleed =
                !widget.homeStyle && (active || widget.highlighted);
            final rowRadius = widget.homeStyle
                ? BorderRadius.circular(12)
                : fullBleed
                ? BorderRadius.zero
                : BorderRadius.circular(10);
            return Container(
              decoration: CqSquircleDecoration(
                color: bgColor,
                borderRadius: rowRadius,
              ),
              child: InkWell(
                borderRadius: rowRadius,
                onTap: () {
                  AppHaptics.lightImpact(HapticCategory.listItem);
                  widget.onTap();
                },
                onLongPress: widget.onLongPress == null
                    ? null
                    : () {
                        AppHaptics.mediumImpact(HapticCategory.listItem);
                        widget.onLongPress!.call();
                      },
                onSecondaryTapDown: widget.onSecondaryTapDown == null
                    ? null
                    : (details) =>
                          widget.onSecondaryTapDown!(details.globalPosition),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.homeStyle ? 8 : 16,
                    vertical: widget.homeStyle ? 6 : 7,
                  ),
                  decoration: CqSquircleDecoration(borderRadius: rowRadius),
                  child: Row(
                    children: [
                      if (widget.leading != null) ...[
                        widget.leading!,
                        const SizedBox(width: 8),
                      ],
                      SizedBox.square(
                        dimension: widget.homeStyle ? 48 : 46,
                        child: Stack(
                          children: [
                            Opacity(
                              opacity: unavailable ? .45 : 1,
                              child: Artwork(
                                url: song.coverUrl,
                                size: widget.homeStyle ? 48 : 46,
                                borderRadius: 8,
                              ),
                            ),

                            if (widget.showDownloadedBadge && !unavailable)
                              Positioned(
                                left: 3,
                                bottom: 3,
                                child: _DownloadedBadge(
                                  player: player,
                                  song: song,
                                ),
                              ),
                            if (active)
                              Positioned(
                                right: 3,
                                bottom: 3,
                                child: DecoratedBox(
                                  decoration: CqSquircleDecoration(
                                    color: colorScheme.surface.withValues(
                                      alpha: .92,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: NowPlayingBadge(
                                      active: active,
                                      playing: player.isPlaying,
                                      color: activeColor,
                                      size: 12,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MarqueeText.text(
                              song.title,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    color: unavailable
                                        ? mutedColor
                                        : active
                                        ? activeColor
                                        : null,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                            ),
                            SizedBox(height: widget.homeStyle ? 3 : 2),
                            Text(
                              widget.subtitle ?? song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: unavailable
                                        ? mutedColor.withValues(alpha: .8)
                                        : active
                                        ? activeColor.withValues(alpha: .72)
                                        : colorScheme.onSurfaceVariant,
                                    fontSize: widget.homeStyle ? 12.5 : null,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      if (unavailable) ...[
                        const SizedBox(width: 6),
                        _UnavailableBadge(colorScheme: colorScheme),
                      ],
                      if (widget.trailing.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        ...widget.trailing,
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _UnavailableBadge extends StatelessWidget {
  const _UnavailableBadge({required this.colorScheme});

  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: CqSquircleDecoration(
        color: colorScheme.onSurfaceVariant.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '已下架',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurfaceVariant.withValues(alpha: .8),
          height: 1.1,
        ),
      ),
    );
  }
}

class _DownloadedBadge extends StatelessWidget {
  const _DownloadedBadge({required this.player, required this.song});

  final PlayerController player;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final downloads = player.downloadController;
    if (downloads == null) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: downloads,
      builder: (context, _) {
        if (!downloads.isDownloaded(song)) return const SizedBox.shrink();
        final colorScheme = Theme.of(context).colorScheme;

        return Tooltip(
          message: '已下载',
          child: Material(
            color: colorScheme.surface.withValues(alpha: .92),
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => Toast.info('已下载，播放时将优先使用本地文件'),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(
                  Icons.check_rounded,
                  size: 12,
                  color: Color(0xFF24C768),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class AppSongRowMenuButton extends StatelessWidget {
  const AppSongRowMenuButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: '更多',
      visualDensity: VisualDensity.compact,
      iconSize: 19,
      color: colorScheme.onSurfaceVariant.withValues(alpha: .55),
      onPressed: onPressed,
      icon: CqIcon(
        CqIconKind.more,
        icon: Icons.more_vert_rounded,
        size: 19,
        color: colorScheme.onSurfaceVariant.withValues(alpha: .55),
      ),
    );
  }
}
