import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../player/player_route.dart';
import '../player/song_tap_handler.dart';
import 'artwork.dart';
import 'marquee_text.dart';
import 'queue_locate.dart';
import 'song_action_sheets.dart' show toggleLikeWithFeedback;
import 'toast.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class CarLeftPlayerPanel extends StatelessWidget {
  const CarLeftPlayerPanel({
    super.key,
    required this.player,
    required this.auth,
  });

  final PlayerController player;
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final sysPadding = MediaQuery.paddingOf(context);
    final availableHeight = size.height - sysPadding.top - sysPadding.bottom;

    final double panelMinWidth = size.width < 960 ? 320.0 : 380.0;
    final double panelWidth = math
        .max(math.min(size.width * 0.30, availableHeight * 0.62), panelMinWidth)
        .toDouble();

    if (availableHeight < 280) {
      return SizedBox(width: panelWidth);
    }

    final double scale = math
        .min(panelWidth / 380.0, availableHeight / 720.0)
        .clamp(0.85, 2.2)
        .toDouble();

    final textScale = math.min(scale, 1.7);
    final panelPadding = 20.0 * scale;

    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final isShortScreen = size.height < 500;
    final verticalPadding = (isShortScreen ? 8.0 : 20.0) * scale;
    final bottomGap = (isShortScreen ? 10.0 : 32.0) * scale;
    final controlsHeight = (isShortScreen ? 68.0 : 80.0) * scale;
    final gapSize = (isShortScreen ? 10.0 : 20.0) * scale;
    final titleGap = (isShortScreen ? 14.0 : 24.0) * scale;
    final progressGap = (isShortScreen ? 16.0 : 28.0) * scale;

    final fixedContentHeight = (isShortScreen ? 244.0 : 310.0) * scale;

    final artworkFitHeight =
        availableHeight -
        verticalPadding * 2 -
        fixedContentHeight -
        28.0 * scale;

    final double artworkMax = math.min(
      (panelWidth - panelPadding * 2) * 0.84,
      availableHeight * 0.40,
    );

    final double artworkByHeight = math.min(
      math.max(
        availableHeight - (isShortScreen ? 250.0 : 340.0) * scale,
        80.0 * scale,
      ),
      artworkMax,
    );
    final double artworkSize = math.min(
      math.max(
        math.min(artworkByHeight, math.max(24.0, artworkFitHeight)),
        24.0,
      ),
      math.max(48.0 * scale, artworkMax),
    );

    final buttonMinWidth = 52.0 * scale;
    final playBtnSize = 64.0 * scale;
    final playIconSize = 40.0 * scale;

    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final song = player.currentSong;
        if (song == null) {
          return Container(
            width: panelWidth,
            color: colorScheme.surfaceContainer,
            padding: EdgeInsets.fromLTRB(
              panelPadding,
              sysPadding.top + verticalPadding,
              panelPadding,
              sysPadding.bottom + verticalPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(
                  context,
                  colorScheme,
                  scale: scale,
                  textScale: textScale,
                ),
                const Expanded(
                  child: Center(
                    child: Text(
                      '暂无播放歌曲',
                      style: TextStyle(
                        color: Colors.grey,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final isPreparing = player.isPreparing;
        final playbackMode = player.playbackMode;

        return Container(
          width: panelWidth,
          padding: EdgeInsets.fromLTRB(
            panelPadding,
            sysPadding.top + verticalPadding,
            panelPadding,
            sysPadding.bottom + verticalPadding,
          ),
          color: colorScheme.surfaceContainer,
          child: ClipRect(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(
                  context,
                  colorScheme,
                  scale: scale,
                  textScale: textScale,
                ),
                const Spacer(),
                Center(
                  child: GestureDetector(
                    onTap: () => PlayerPageRoute.open(
                      context,
                      player: player,
                      auth: auth,
                    ),
                    child: Container(
                      decoration: CqSquircleDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isDark
                              ? Colors.white.withValues(alpha: .10)
                              : Colors.white.withValues(alpha: .92),
                          width: 1.1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? .22 : .10,
                            ),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: CqClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Artwork(
                          url: song.coverUrl,
                          size: artworkSize,
                          borderRadius: 20,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: gapSize),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => PlayerPageRoute.open(
                          context,
                          player: player,
                          auth: auth,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            MarqueeText.text(
                              song.title,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 18 * textScale,
                                  ),
                            ),
                            SizedBox(height: 4 * scale),
                            Text(
                              song.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,

                                    fontSize:
                                        (Theme.of(
                                              context,
                                            ).textTheme.bodyMedium?.fontSize ??
                                            14.0) *
                                        textScale,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: auth,
                      builder: (context, _) {
                        final liked = auth.isLiked(song);

                        final favBtnSize = 60.0 * scale;
                        final favIconSize = 34.0 * scale;
                        return Container(
                          width: favBtnSize,
                          height: favBtnSize,
                          decoration: CqSquircleDecoration(
                            color: liked
                                ? Colors.redAccent.withValues(alpha: .12)
                                : (isDark
                                      ? Colors.white.withValues(alpha: .08)
                                      : colorScheme.surfaceContainerHighest
                                            .withValues(alpha: .9)),
                            shape: BoxShape.circle,
                          ),
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            onPressed: song.source == SongSource.kugou
                                ? () => toggleLikeWithFeedback(auth, song)
                                : null,
                            icon: Icon(
                              liked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: liked
                                  ? Colors.redAccent
                                  : colorScheme.onSurfaceVariant,
                              size: favIconSize,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                SizedBox(height: titleGap),
                _CarProgressBar(
                  player: player,
                  colorScheme: colorScheme,
                  isDark: isDark,
                  scale: scale,
                  textScale: textScale,
                ),
                SizedBox(height: progressGap),
                Container(
                  height: controlsHeight,
                  decoration: CqSquircleDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: .06)
                        : Colors.white,

                    borderRadius: BorderRadius.circular(controlsHeight / 2),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: .10)
                          : Colors.white.withValues(alpha: .92),
                      width: 1.1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? .18 : .06,
                        ),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  padding: EdgeInsets.symmetric(horizontal: 12 * scale),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints(
                          minWidth: buttonMinWidth,
                          minHeight: buttonMinWidth,
                        ),
                        icon: Icon(
                          _getPlaybackModeIcon(playbackMode),
                          size: 28 * scale,
                          color: colorScheme.onSurface,
                        ),
                        onPressed: player.cyclePlaybackMode,
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints(
                          minWidth: buttonMinWidth,
                          minHeight: buttonMinWidth,
                        ),
                        icon: Icon(
                          Icons.skip_previous_rounded,
                          size: 36 * scale,
                          color: colorScheme.onSurface,
                        ),
                        onPressed: isPreparing ? null : player.previous,
                      ),
                      Container(
                        width: playBtnSize,
                        height: playBtnSize,
                        decoration: CqSquircleDecoration(
                          color: colorScheme.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.primary.withValues(alpha: .35),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          icon: AnimatedBuilder(
                            animation: player,
                            builder: (_, _) => Icon(
                              player.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: colorScheme.onPrimary,
                              size: playIconSize,
                            ),
                          ),
                          onPressed: isPreparing ? null : player.togglePlay,
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints(
                          minWidth: buttonMinWidth,
                          minHeight: buttonMinWidth,
                        ),
                        icon: Icon(
                          Icons.skip_next_rounded,
                          size: 36 * scale,
                          color: colorScheme.onSurface,
                        ),
                        onPressed: isPreparing ? null : player.next,
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: BoxConstraints(
                          minWidth: buttonMinWidth,
                          minHeight: buttonMinWidth,
                        ),
                        icon: Icon(
                          Icons.queue_music_rounded,
                          size: 28 * scale,
                          color: colorScheme.onSurface,
                        ),
                        onPressed: () => _showQueue(context),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                SizedBox(height: bottomGap),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ColorScheme colorScheme, {
    double scale = 1.0,
    double textScale = 1.0,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        Container(
          width: 28 * scale,
          height: 28 * scale,
          decoration: CqSquircleDecoration(
            color: colorScheme.primary.withValues(alpha: isDark ? .18 : .10),
            borderRadius: BorderRadius.circular(8 * scale),
          ),
          child: Icon(
            Icons.music_note_rounded,
            color: colorScheme.primary,
            size: 16 * scale,
          ),
        ),
        SizedBox(width: 8 * scale),
        Text(
          AppConfig.appName,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w900,
            color: colorScheme.onSurface,
            fontSize:
                (Theme.of(context).textTheme.titleSmall?.fontSize ?? 14.0) *
                textScale,
          ),
        ),
      ],
    );
  }

  IconData _getPlaybackModeIcon(PlaybackMode mode) {
    return switch (mode) {
      PlaybackMode.playlistLoop => Icons.repeat_rounded,
      PlaybackMode.shuffle => Icons.shuffle_rounded,
      PlaybackMode.singleLoop => Icons.repeat_one_rounded,
    };
  }

  void _showQueue(BuildContext context) {
    showCoolBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _CarQueueSheetBody(player: player),
    );
  }

  static String _formatDuration(Duration d) {
    if (d == Duration.zero) return '00:00';
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _CarQueueSheetBody extends StatefulWidget {
  const _CarQueueSheetBody({required this.player});

  final PlayerController player;

  @override
  State<_CarQueueSheetBody> createState() => _CarQueueSheetBodyState();
}

class _CarQueueSheetBodyState extends State<_CarQueueSheetBody> {
  static const double _rowStride = 74;

  final GlobalKey _activeRowKey = GlobalKey();
  late final QueueLocateController _locate;
  Animation<double>? _entrance;
  bool _correctScheduled = false;

  int _indexOfCurrent() {
    final current = widget.player.currentSong;
    if (current == null) return -1;
    return widget.player.queue.indexWhere((song) => isSameSong(current, song));
  }

  @override
  void initState() {
    super.initState();
    _locate = QueueLocateController(
      rowStride: _rowStride,
      initialIndex: _indexOfCurrent(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _entrance ??= ModalRoute.of(context)?.animation;
    if (_correctScheduled) return;
    _correctScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _locate.correctWhenEntranceSettled(
          _entrance,
          _activeRowKey,
          index: _indexOfCurrent(),
          itemCount: widget.player.queue.length,
        );
      }
    });
  }

  @override
  void dispose() {
    _locate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedBuilder(
              animation: widget.player,
              builder: (context, _) {
                final activeIndex = _indexOfCurrent();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Text(
                        '播放队列',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${widget.player.queue.length} 首',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),

                      IconButton(
                        tooltip: '定位到正在播放',
                        visualDensity: VisualDensity.compact,
                        onPressed: activeIndex >= 0
                            ? () => unawaited(
                                _locate.locate(
                                  activeIndex,
                                  _activeRowKey,
                                  itemCount: widget.player.queue.length,
                                ),
                              )
                            : null,
                        icon: const Icon(Icons.my_location_rounded, size: 20),
                        color: colorScheme.onSurfaceVariant,
                      ),
                      TextButton(
                        onPressed: widget.player.queue.length > 1
                            ? () {
                                final current = widget.player.currentSong;
                                if (current == null) return;
                                Navigator.of(context).pop();

                                unawaited(
                                  widget.player.replaceQueue([current]),
                                );
                                Toast.success('已清空播放队列');
                              }
                            : null,
                        child: Text(
                          '清空',
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            Flexible(
              child: AnimatedBuilder(
                animation: widget.player,
                builder: (context, _) {
                  if (widget.player.queue.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Center(
                        child: Text(
                          '播放队列为空',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    );
                  }

                  final activeIndex = _indexOfCurrent();
                  return ListView.separated(
                    controller: _locate.controller,
                    shrinkWrap: true,
                    itemCount: widget.player.queue.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final song = widget.player.queue[index];
                      final active = isSameSong(
                        widget.player.currentSong,
                        song,
                      );
                      return KeyedSubtree(
                        key: index == activeIndex ? _activeRowKey : null,
                        child: ListTile(
                          selected: active,
                          leading: Artwork(
                            url: song.coverUrl,
                            size: 40,
                            borderRadius: 8,
                          ),
                          title: active
                              ? MarqueeText.text(
                                  song.title,
                                  style: TextStyle(
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                              : Text(
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          subtitle: Text(song.artist),
                          trailing: active
                              ? Icon(
                                  widget.player.isPlaying
                                      ? Icons.equalizer_rounded
                                      : Icons.pause_rounded,
                                  color: colorScheme.primary,
                                )
                              : null,
                          onTap: () {
                            if (isSameSong(widget.player.currentSong, song)) {
                              Navigator.of(context).pop();
                              return;
                            }
                            Navigator.of(context).pop();
                            widget.player.playSong(
                              song,
                              queue: widget.player.queue,
                            );
                          },
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CarProgressBar extends StatelessWidget {
  const _CarProgressBar({
    required this.player,
    required this.colorScheme,
    required this.isDark,
    this.scale = 1.0,
    this.textScale = 1.0,
  });

  final PlayerController player;
  final ColorScheme colorScheme;
  final bool isDark;

  final double scale;
  final double textScale;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionListenable,
      builder: (context, _, _) {
        final duration = player.duration;
        final position = player.smoothPosition;
        final max = duration.inMilliseconds <= 0
            ? 1.0
            : duration.inMilliseconds.toDouble();
        final value = position.inMilliseconds.clamp(0, max.toInt()).toDouble();

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3 * scale,
                thumbShape: RoundSliderThumbShape(
                  enabledThumbRadius: 5 * scale,
                ),
                overlayShape: RoundSliderOverlayShape(
                  overlayRadius: 10 * scale,
                ),
                activeTrackColor: colorScheme.primary,
                inactiveTrackColor: isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.black.withValues(alpha: 0.08),
                thumbColor: colorScheme.primary,
              ),
              child: Slider(
                value: value,
                max: max,
                onChanged: (val) =>
                    player.previewSeek(Duration(milliseconds: val.round())),
                onChangeEnd: (val) async {
                  try {
                    await player.seek(Duration(milliseconds: val.round()));
                  } catch (_) {
                    Toast.error('定位失败，请重试');
                  }
                },
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  CarLeftPlayerPanel._formatDuration(position),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11 * textScale,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  CarLeftPlayerPanel._formatDuration(duration),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11 * textScale,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
