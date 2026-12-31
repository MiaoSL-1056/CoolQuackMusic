import 'dart:async';

import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../design_tokens.dart';
import '../form_factor.dart';
import 'artwork.dart';
import 'cover_play_overlay.dart';
import 'desktop_anchored_menu.dart';
import 'now_playing_badge.dart';
import 'song_action_sheets.dart' show toggleLikeWithFeedback;
import 'package:coolquack_music/ui/theme/squircle.dart';

class DesktopSongTableStickyHeaderDelegate
    extends SliverPersistentHeaderDelegate {
  DesktopSongTableStickyHeaderDelegate({required this.child});

  final Widget child;

  @override
  double get minExtent => 36.0;

  @override
  double get maxExtent => 36.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => child;

  @override
  bool shouldRebuild(
    covariant DesktopSongTableStickyHeaderDelegate oldDelegate,
  ) => child != oldDelegate.child;
}

class MusicCircleCheckbox extends StatelessWidget {
  const MusicCircleCheckbox({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final unselectedBorderColor = isDark
        ? Colors.white.withValues(alpha: .32)
        : colorScheme.outlineVariant.withValues(alpha: .95);

    return InkResponse(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      radius: 18,
      containedInkWell: false,
      highlightShape: BoxShape.circle,
      child: SizedBox.square(
        dimension: 32,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: 22,
            height: 22,
            decoration: CqSquircleDecoration(
              shape: BoxShape.circle,
              color: value ? colorScheme.primary : Colors.transparent,
              border: Border.all(
                color: value ? colorScheme.primary : unselectedBorderColor,
                width: 1.5,
              ),
            ),
            child: value
                ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}

class DesktopSongTableHeader extends StatelessWidget {
  const DesktopSongTableHeader({
    super.key,
    required this.selecting,
    required this.allSelected,
    required this.onToggleSelectAll,
  });

  final bool selecting;
  final bool allSelected;
  final VoidCallback? onToggleSelectAll;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final headerStyle = TextStyle(
      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
    );

    return Container(
      height: 36,
      decoration: CqSquircleDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Center(
              child: selecting
                  ? MusicCircleCheckbox(
                      value: allSelected,
                      onChanged: onToggleSelectAll == null
                          ? null
                          : (_) => onToggleSelectAll!(),
                    )
                  : Text('#', style: headerStyle),
            ),
          ),
          Expanded(
            flex: 4,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '歌曲标题',
                style: headerStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '歌手',
                style: headerStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(
                '专辑',
                style: headerStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          SizedBox(
            width: 140,
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('时长', style: headerStyle),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DesktopSongTableRow extends StatefulWidget {
  static const double rowHeight = 48.0;

  const DesktopSongTableRow({
    super.key,
    required this.song,
    required this.index,
    required this.player,
    required this.auth,
    required this.canDelete,
    required this.selecting,
    required this.selected,
    required this.isFocused,
    required this.onTap,
    required this.onDoubleTap,
    required this.onPlay,
    required this.onAddToPlaylist,
    required this.onDelete,
    required this.onViewArtist,
    required this.onMore,
    this.unavailable = false,
    this.onSecondaryMore,
    this.showHoverActions = true,
    this.showCover = true,
    this.trailingBadge,
  });

  final Song song;
  final int index;
  final PlayerController player;
  final AuthController auth;

  final bool unavailable;
  final bool canDelete;
  final bool selecting;
  final bool selected;
  final bool isFocused;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onPlay;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onDelete;
  final VoidCallback onViewArtist;
  final VoidCallback onMore;

  final void Function(Offset globalPosition)? onSecondaryMore;

  final bool showHoverActions;

  final bool showCover;

  final Widget? trailingBadge;

  @override
  State<DesktopSongTableRow> createState() => _DesktopSongTableRowState();
}

class _DesktopSongTableRowState extends State<DesktopSongTableRow> {
  bool _hovering = false;

  void _invokeMore([Offset? anchor]) {
    final void Function(Offset)? positionAware = widget.onSecondaryMore;
    if (positionAware != null && anchor != null) {
      positionAware(anchor);
    } else {
      widget.onMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final song = widget.song;
    final index = widget.index;
    final player = widget.player;
    final auth = widget.auth;
    final canDelete = widget.canDelete;
    final selecting = widget.selecting;
    final selected = widget.selected;
    final isFocused = widget.isFocused;
    final unavailable = widget.unavailable;
    final mutedColor = colorScheme.onSurface.withValues(alpha: 0.45);

    return MouseRegion(
      cursor: SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: ExcludeSemantics(
        excluding: isDesktopPlatform,
        child: AnimatedBuilder(
          animation: Listenable.merge([player, auth]),
          builder: (context, _) {
            final active =
                !selecting &&
                !unavailable &&
                song.hash.isNotEmpty &&
                player.currentSong?.hash == song.hash;
            final isCurrentPlaying = active && player.isPlaying;
            final activeColor = colorScheme.primary;

            Color bgColor;
            if (selecting) {
              if (selected) {
                bgColor = activeColor.withValues(alpha: 0.12);
              } else if (_hovering) {
                bgColor = isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.7,
                      );
              } else {
                bgColor = Colors.transparent;
              }
            } else {
              if (active) {
                bgColor = activeColor.withValues(alpha: 0.10);
              } else if (isFocused) {
                bgColor = isDark
                    ? Colors.white.withValues(alpha: 0.09)
                    : colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.85,
                      );
              } else if (_hovering) {
                bgColor = isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.7,
                      );
              } else {
                bgColor = Colors.transparent;
              }
            }

            final isLiked = auth.isLiked(song);
            final albumText =
                (song.albumName != null && song.albumName!.trim().isNotEmpty)
                ? song.albumName!
                : '-';
            final titleStyle = TextStyle(
              color: unavailable
                  ? mutedColor
                  : active
                  ? activeColor
                  : colorScheme.onSurface,
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w400,
            );
            final albumStyle = TextStyle(
              color: unavailable
                  ? mutedColor.withValues(alpha: 0.8)
                  : colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
              fontSize: 13,
              fontWeight: FontWeight.w400,
            );

            return Container(
              height: DesktopSongTableRow.rowHeight,
              decoration: CqSquircleDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: (selecting && selected) || active
                      ? activeColor.withValues(alpha: 0.25)
                      : (isFocused && !active)
                      ? (isDark ? Colors.white : colorScheme.outline)
                            .withValues(alpha: 0.18)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),

                        mouseCursor: SystemMouseCursors.basic,
                        onTap: widget.onTap,
                        onDoubleTap: widget.onDoubleTap,

                        onSecondaryTapDown: (details) =>
                            _invokeMore(details.globalPosition),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: IgnorePointer(
                          child: Center(
                            child: selecting
                                ? MusicCircleCheckbox(
                                    value: selected,
                                    onChanged: null,
                                  )
                                : active
                                ? NowPlayingBadge(
                                    active: active,
                                    playing: player.isPlaying,
                                    color: activeColor,
                                    size: 14,
                                  )
                                : Text(
                                    index.toString().padLeft(2, '0'),
                                    style: TextStyle(
                                      color: colorScheme.onSurfaceVariant
                                          .withValues(
                                            alpha: unavailable ? .4 : .75,
                                          ),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ),

                      Expanded(
                        flex: 4,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Row(
                            children: [
                              if (widget.showCover) ...[
                                SizedBox.square(
                                  dimension: 36,
                                  child: CoverPlayOverlay(
                                    enabled: !unavailable,
                                    isHovered:
                                        !selecting &&
                                        !unavailable &&
                                        _hovering &&
                                        widget.showHoverActions,
                                    isCurrent: active,
                                    isPlaying: isCurrentPlaying,
                                    onPause: () => player.togglePlay(),
                                    onResume: () => player.togglePlay(),
                                    borderRadius: 4,
                                    buttonSize: 26,
                                    iconSize: 18,
                                    buttonColor: Colors.black54,
                                    iconColor: Colors.white,
                                    onPlay: widget.onPlay,
                                    cover: Artwork(
                                      url: song.coverUrl,
                                      size: 36,
                                      borderRadius: 4,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Flexible(
                                child: _HoverTipText(
                                  text: song.title,
                                  style: titleStyle,
                                ),
                              ),
                              if (_buildQualityBadge(context, song)
                                  case final badge?) ...[
                                const SizedBox(width: 6),
                                IgnorePointer(child: badge),
                              ],

                              if (unavailable) ...[
                                const SizedBox(width: 6),
                                IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: CqSquircleDecoration(
                                      borderRadius: BorderRadius.circular(3),
                                      color: colorScheme.onSurfaceVariant
                                          .withValues(alpha: 0.12),
                                    ),
                                    child: Text(
                                      '已下架',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                        color: colorScheme.onSurfaceVariant
                                            .withValues(alpha: 0.8),
                                        height: 1.1,
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              if (widget.trailingBadge != null) ...[
                                const SizedBox(width: 6),
                                IgnorePointer(child: widget.trailingBadge!),
                              ],
                            ],
                          ),
                        ),
                      ),

                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: _ArtistLinkText(
                            artistName: song.artist.isNotEmpty
                                ? song.artist
                                : '未知艺人',
                            onTap: widget.onViewArtist,
                            enabled: !unavailable,
                          ),
                        ),
                      ),

                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: _HoverTipText(
                            text: albumText,
                            style: albumStyle,
                          ),
                        ),
                      ),

                      SizedBox(
                        width: 140,
                        child:
                            (!selecting &&
                                _hovering &&
                                widget.showHoverActions &&
                                !unavailable)
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  _DesktopRowIconButton(
                                    icon: isCurrentPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    tooltip: isCurrentPlaying
                                        ? '暂停'
                                        : (active ? '继续播放' : '播放'),
                                    onTap: () {
                                      if (active) {
                                        player.togglePlay();
                                      } else {
                                        widget.onPlay();
                                      }
                                    },
                                  ),
                                  const SizedBox(width: 2),
                                  _DesktopRowIconButton(
                                    icon: isLiked
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    iconColor: isLiked
                                        ? Colors.redAccent
                                        : null,
                                    tooltip: isLiked ? '取消收藏' : '收藏',

                                    onTap: () =>
                                        toggleLikeWithFeedback(auth, song),
                                  ),
                                  const SizedBox(width: 2),
                                  _DesktopRowIconButton(
                                    icon: Icons.playlist_add_rounded,
                                    tooltip: '添加到歌单',
                                    onTap: widget.onAddToPlaylist,
                                  ),
                                  const SizedBox(width: 2),
                                  Builder(
                                    builder: (moreButtonContext) {
                                      return _DesktopRowIconButton(
                                        icon: canDelete
                                            ? Icons.delete_outline_rounded
                                            : Icons.more_horiz_rounded,
                                        tooltip: canDelete ? '从歌单删除' : '更多',
                                        danger: canDelete,
                                        onTap: canDelete
                                            ? widget.onDelete
                                            : () => _invokeMore(
                                                anchorBelow(moreButtonContext),
                                              ),
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 12),
                                ],
                              )
                            : IgnorePointer(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 16),
                                    child: Text(
                                      formatDuration(song.duration),
                                      style: TextStyle(
                                        color: active
                                            ? activeColor.withValues(alpha: 0.8)
                                            : colorScheme.onSurfaceVariant,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w400,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HoverTipText extends StatefulWidget {
  const _HoverTipText({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_HoverTipText> createState() => _HoverTipTextState();
}

class _HoverTipTextState extends State<_HoverTipText> {
  static final Duration _showDelay = AppDesktopTheme.tooltipWaitDuration;

  final _layerLink = LayerLink();
  OverlayEntry? _entry;
  Timer? _timer;

  void _handleEnter() {
    if (!(_isTruncated())) return;
    _timer?.cancel();
    _timer = Timer(_showDelay, _showTip);
  }

  void _handleExit() {
    _timer?.cancel();
    _hideTip();
  }

  bool _isTruncated() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: widget.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final truncated =
        painter.didExceedMaxLines || painter.width > box.size.width + 0.5;
    painter.dispose();
    return truncated;
  }

  void _showTip() {
    if (_entry != null || !mounted) return;
    final colorScheme = Theme.of(context).colorScheme;
    final boxTop = (context.findRenderObject() as RenderBox)
        .localToGlobal(Offset.zero)
        .dy;

    final showBelow = boxTop < 90;

    _entry = OverlayEntry(
      builder: (context) => Positioned(
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          targetAnchor: showBelow ? Alignment.bottomLeft : Alignment.topLeft,
          followerAnchor: showBelow ? Alignment.topLeft : Alignment.bottomLeft,
          offset: Offset(0, showBelow ? 4 : -6),
          child: IgnorePointer(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: CqSquircleDecoration(
                color: colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                widget.text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onInverseSurface,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_entry!);
  }

  void _hideTip() {
    _entry?.remove();
    _entry = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hideTip();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      opaque: false,
      onEnter: (_) => _handleEnter(),
      onExit: (_) => _handleExit(),
      child: IgnorePointer(
        child: CompositedTransformTarget(
          link: _layerLink,
          child: Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}

class _ArtistLinkText extends StatefulWidget {
  const _ArtistLinkText({
    required this.artistName,
    required this.onTap,
    this.enabled = true,
  });

  final String artistName;
  final VoidCallback onTap;
  final bool enabled;

  @override
  State<_ArtistLinkText> createState() => _ArtistLinkTextState();
}

class _ArtistLinkTextState extends State<_ArtistLinkText> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(
      color: _hovering && widget.enabled
          ? colorScheme.primary
          : colorScheme.onSurfaceVariant.withValues(
              alpha: widget.enabled ? 0.85 : 0.45,
            ),
      fontSize: 13,

      fontWeight: FontWeight.w400,
      decoration: _hovering && widget.enabled
          ? TextDecoration.underline
          : TextDecoration.none,
      decorationColor: colorScheme.primary,
    );

    return Align(
      alignment: Alignment.centerLeft,
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? widget.onTap : null,
          child: Text(
            widget.artistName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyle,
          ),
        ),
      ),
    );
  }
}

class _DesktopRowIconButton extends StatelessWidget {
  const _DesktopRowIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
    this.danger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = danger
        ? Colors.redAccent
        : (iconColor ?? colorScheme.onSurfaceVariant);

    return Tooltip(
      message: tooltip,
      waitDuration: AppDesktopTheme.tooltipWaitDuration,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(
            dimension: 26,
            child: Center(child: Icon(icon, size: 17, color: color)),
          ),
        ),
      ),
    );
  }
}

Widget? _buildQualityBadge(BuildContext context, Song song) {
  final raw = (song.rawTitle ?? '').toUpperCase();
  final title = song.title.toUpperCase();

  String? badgeText;
  Color badgeColor = Colors.deepOrange;

  if (song.isCloudDrive) {
    badgeText = '云盘';
    badgeColor = Colors.amber.shade800;
  } else if (raw.contains('HI-RES') || title.contains('HI-RES')) {
    badgeText = 'Hi-Res';
    badgeColor = const Color(0xFFE5A000);
  } else if (raw.contains('SQ') ||
      title.contains('SQ') ||
      raw.contains('FLAC') ||
      raw.contains('无损')) {
    badgeText = 'SQ';
    badgeColor = Colors.deepOrange;
  } else if (raw.contains('VIP') || title.contains('VIP')) {
    badgeText = 'VIP';
    badgeColor = Colors.redAccent;
  }

  if (badgeText == null) return null;

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    decoration: CqSquircleDecoration(
      borderRadius: BorderRadius.circular(3),
      border: Border.all(color: badgeColor.withValues(alpha: 0.8), width: 1),
    ),
    child: Text(
      badgeText,
      style: TextStyle(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        color: badgeColor,
        height: 1.1,
      ),
    ),
  );
}
