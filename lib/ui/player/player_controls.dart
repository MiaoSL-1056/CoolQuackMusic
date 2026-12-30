import 'package:flutter/material.dart';

import '../../core/utils/app_haptics.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import '../widgets/audio_quality_sheet.dart';
import '../widgets/climax_slider_track.dart';
import '../widgets/desktop_anchored_menu.dart';
import '../widgets/song_action_sheets.dart' show toggleLikeWithFeedback;
import '../widgets/toast.dart';
import '../theme/coolquack_ui.dart';

Future<void> showAudioQualityPicker(
  BuildContext context,
  PlayerController player, {
  Offset? anchor,
}) async {
  final quality = await showAudioQualitySheet(
    context: context,
    selected: player.audioQuality,
    title: '切换音质',
    subtitle: '会重新加载当前歌曲并尽量保持播放进度',
    anchor: anchor,
  );
  if (quality == null) {
    return;
  }

  await player.setAudioQuality(quality, reloadCurrent: true);
  Toast.success('已切换到 ${quality.label}');
}

class PlayerAudioQualityPill extends StatelessWidget {
  const PlayerAudioQualityPill({
    super.key,
    required this.player,
    this.compact = false,
  });

  final PlayerController player;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final quality = player.audioQuality;
        final label = switch (quality) {
          AudioQuality.standard => '标准',
          AudioQuality.high => '高品',
          AudioQuality.lossless => '无损',
        };
        final tooltip = '音质：${quality.label} (${quality.badge}) - 点击切换';

        return Tooltip(
          message: tooltip,
          child: Material(
            color: Colors.white.withValues(alpha: .18),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: Builder(
              builder: (pillContext) => InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: () {
                  final anchor = isDesktopFormFactor
                      ? anchorBelow(pillContext)
                      : null;
                  showAudioQualityPicker(pillContext, player, anchor: anchor);
                },
                child: Container(
                  constraints: BoxConstraints(
                    minHeight: compact ? 28 : 32,
                    minWidth: compact ? 46 : 56,
                  ),
                  padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 15),
                  alignment: Alignment.center,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: compact ? 13 : 14,
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                      color: Colors.white.withValues(alpha: .92),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class Progress extends StatefulWidget {
  const Progress({
    super.key,
    required this.player,
    this.bright = false,
    this.compact = false,
  });

  final PlayerController player;
  final bool bright;
  final bool compact;

  @override
  State<Progress> createState() => _ProgressState();
}

class _ProgressState extends State<Progress> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final textColor = widget.bright
        ? Colors.white.withValues(alpha: .64)
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return ValueListenableBuilder<Duration>(
      valueListenable: player.positionListenable,
      builder: (context, _, _) {
        final max = player.duration.inMilliseconds <= 0
            ? 1.0
            : player.duration.inMilliseconds.toDouble();
        final pos = player.smoothPosition;

        final value = (_dragValue ?? pos.inMilliseconds)
            .clamp(0, max.toInt())
            .toDouble();
        final shownPosition = _dragValue != null
            ? Duration(milliseconds: _dragValue!.round())
            : pos;

        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: widget.compact ? 4 : 6,

                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 0,
                  disabledThumbRadius: 0,
                  elevation: 0,
                  pressedElevation: 0,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                rangeThumbShape: const RoundRangeSliderThumbShape(
                  enabledThumbRadius: 0,
                ),
                activeTrackColor: widget.bright
                    ? Colors.white.withValues(alpha: .86)
                    : Theme.of(context).colorScheme.primary,
                inactiveTrackColor: widget.bright
                    ? Colors.white.withValues(alpha: .25)
                    : Theme.of(context).colorScheme.surfaceContainerHighest,

                thumbColor: Colors.transparent,
                disabledThumbColor: Colors.transparent,
                overlayColor: Colors.transparent,
                activeTickMarkColor: Colors.transparent,
                inactiveTickMarkColor: Colors.transparent,

                trackShape: const _ClimaxSliderTrackShape(
                  climaxStart: null,
                  markerColor: Colors.transparent,
                ),
              ),
              child: Slider(
                value: value,
                max: max,
                onChanged: (value) => setState(() => _dragValue = value),
                onChangeEnd: (value) async {
                  try {
                    await player.seek(Duration(milliseconds: value.round()));
                  } catch (_) {
                    Toast.error('定位失败，请重试');
                  }
                  if (mounted) {
                    setState(() => _dragValue = null);
                  }
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.compact ? 2 : 4),
              child: Row(
                children: [
                  Text(
                    formatDuration(shownPosition),
                    style: TextStyle(
                      color: textColor,
                      fontSize: widget.compact ? 12 : null,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    formatDuration(player.duration),
                    style: TextStyle(
                      color: textColor,
                      fontSize: widget.compact ? 12 : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

typedef _ClimaxSliderTrackShape = ClimaxSliderTrackShape;

class Controls extends StatelessWidget {
  const Controls({
    super.key,
    required this.player,
    required this.onQueue,
    this.bright = false,
    this.compactOverride = false,
    this.denseOverride = false,
    this.likeAuth,
    this.likeSong,
  });

  final PlayerController player;
  final VoidCallback onQueue;
  final bool bright;
  final bool compactOverride;
  final bool denseOverride;
  final AuthController? likeAuth;
  final Song? likeSong;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final color = bright
            ? Colors.white
            : Theme.of(context).colorScheme.onSurface;
        final size = MediaQuery.sizeOf(context);
        final isLandscape = size.width > size.height;

        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = compactOverride || constraints.maxWidth < 360;
            final dense = denseOverride;

            final isCar =
                isLandscape && ThemeController.instance.carModeEnabled;
            final likeAuth = this.likeAuth;
            final likeSong = this.likeSong;
            final showLike = isCar && likeAuth != null && likeSong != null;

            final centeredTransport = isCar;
            final sideScale = centeredTransport ? .8 : 1.0;

            final edgeBase = (dense ? 34.0 : (isCar ? 64.0 : 48.0)) * sideScale;
            final skipBase = dense ? 42.0 : (isCar ? 80.0 : 64.0);
            final playBase = dense ? 58.0 : (isCar ? 104.0 : 80.0);
            final gapBase = dense
                ? 3.0
                : (isCar ? 24.0 : (compact ? 5.0 : 9.0));
            final carNeededWidth = centeredTransport
                ? (skipBase * 2 + playBase + gapBase * 2) +
                      2.0 *
                          ((showLike
                              ? edgeBase + gapBase + edgeBase
                              : edgeBase))
                : edgeBase * 2 +
                      skipBase * 2 +
                      playBase +
                      gapBase * (showLike ? 5 : 4) +
                      (showLike ? edgeBase : 0.0);

            final carFit =
                !constraints.maxWidth.isFinite ||
                    constraints.maxWidth >= carNeededWidth
                ? 1.0
                : (constraints.maxWidth / carNeededWidth).clamp(0.0, 1.0);

            final edgeButtonSize =
                (dense ? 34.0 : (isCar ? 64.0 : 48.0)) * carFit * sideScale;
            final edgeIconSize =
                (dense ? 21.0 : (isCar ? 34.0 : (compact ? 24.0 : 27.0))) *
                carFit *
                sideScale;
            final skipButtonSize =
                (dense ? 42.0 : (isCar ? 80.0 : 64.0)) * carFit;
            final skipIconSize =
                (dense ? 33.0 : (isCar ? 54.0 : (compact ? 40.0 : 46.0))) *
                carFit;
            final playButtonSize =
                (dense ? 58.0 : (isCar ? 104.0 : 80.0)) * carFit;
            final playIconSize =
                (dense ? 46.0 : (isCar ? 72.0 : (compact ? 56.0 : 64.0))) *
                carFit;
            final gap =
                (dense ? 3.0 : (isCar ? 24.0 : (compact ? 5.0 : 9.0))) * carFit;

            final modeButton = SizedBox.square(
              dimension: edgeButtonSize,
              child: IconButton(
                tooltip: player.playbackModeLabel,
                color: color,
                iconSize: edgeIconSize,
                padding: EdgeInsets.zero,
                onPressed: () {
                  player.cyclePlaybackMode();
                  Toast.show(
                    '已切换到${player.playbackModeLabel}',
                    duration: const Duration(milliseconds: 1100),
                  );
                },
                icon: CqIcon(
                  cqKindForIcon(_playbackModeIcon(player.playbackMode)) ??
                      CqIconKind.repeat,
                  icon: _playbackModeIcon(player.playbackMode),
                  size: edgeIconSize,
                  color: color,
                ),
              ),
            );
            final previousButton = SizedBox.square(
              dimension: skipButtonSize,
              child: IconButton(
                tooltip: '上一首',
                color: color,
                iconSize: skipIconSize,
                padding: EdgeInsets.zero,
                onPressed: () {
                  AppHaptics.lightImpact(HapticCategory.transport);
                  player.previous();
                },
                icon: CqIcon(
                  CqIconKind.prev,
                  icon: Icons.skip_previous_rounded,
                  size: skipIconSize,
                  color: color,
                ),
              ),
            );
            final playButton = SizedBox.square(
              dimension: playButtonSize,
              child: IconButton(
                tooltip: player.isPlaying ? '暂停' : '播放',
                color: color,
                padding: EdgeInsets.zero,
                onPressed: player.isPreparing
                    ? null
                    : () {
                        AppHaptics.lightImpact(HapticCategory.transport);
                        player.togglePlay();
                      },
                iconSize: playIconSize,
                icon: player.isPreparing
                    ? SizedBox.square(
                        dimension: isCar ? 36 : (compact ? 24 : 28),
                        child: const CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Colors.white,
                        ),
                      )
                    : CqIcon(
                        player.isPlaying ? CqIconKind.pause : CqIconKind.play,
                        icon: player.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: playIconSize,
                        color: color,
                      ),
              ),
            );
            final nextButton = SizedBox.square(
              dimension: skipButtonSize,
              child: IconButton(
                tooltip: '下一首',
                color: color,
                iconSize: skipIconSize,
                padding: EdgeInsets.zero,
                onPressed: () {
                  AppHaptics.lightImpact(HapticCategory.transport);
                  player.next();
                },
                icon: CqIcon(
                  CqIconKind.next,
                  icon: Icons.skip_next_rounded,
                  size: skipIconSize,
                  color: color,
                ),
              ),
            );
            final queueButton = SizedBox.square(
              dimension: edgeButtonSize,
              child: IconButton(
                tooltip: '播放列表',
                color: color,
                iconSize: edgeIconSize,
                padding: EdgeInsets.zero,
                onPressed: onQueue,
                icon: CqIcon(
                  CqIconKind.queue,
                  icon: Icons.queue_music_rounded,
                  size: edgeIconSize,
                  color: color,
                ),
              ),
            );

            Widget? buildLikeButton() {
              final auth = likeAuth;
              final song = likeSong;
              if (!showLike || auth == null || song == null) return null;
              return AnimatedBuilder(
                animation: auth,
                builder: (context, _) {
                  final liked = auth.isLiked(song);
                  return SizedBox.square(
                    dimension: edgeButtonSize,
                    child: IconButton(
                      tooltip: liked ? '取消喜欢' : '喜欢',
                      color: color,
                      iconSize: edgeIconSize,
                      padding: EdgeInsets.zero,
                      onPressed: song.source == SongSource.kugou
                          ? () => toggleLikeWithFeedback(auth, song)
                          : null,
                      icon: liked
                          ? CqIcon(
                              CqIconKind.btnLike,
                              icon: Icons.favorite_rounded,
                              size: edgeIconSize,
                              color: color,
                            )
                          : Icon(
                              Icons.favorite_border_rounded,
                              size: edgeIconSize,
                              color: color,
                            ),
                    ),
                  );
                },
              );
            }

            final likeButton = buildLikeButton();

            if (centeredTransport) {
              return Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: modeButton,
                    ),
                  ),
                  previousButton,
                  SizedBox(width: gap),
                  playButton,
                  SizedBox(width: gap),
                  nextButton,
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (likeButton != null) ...[
                            likeButton,
                            SizedBox(width: gap),
                          ],
                          queueButton,
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (likeButton != null) ...[likeButton, SizedBox(width: gap)],
                modeButton,
                SizedBox(width: gap),
                previousButton,
                SizedBox(width: gap),
                playButton,
                SizedBox(width: gap),
                nextButton,
                SizedBox(width: gap),
                queueButton,
              ],
            );
          },
        );
      },
    );
  }

  IconData _playbackModeIcon(PlaybackMode mode) {
    return switch (mode) {
      PlaybackMode.playlistLoop => Icons.repeat_rounded,
      PlaybackMode.shuffle => Icons.shuffle_rounded,
      PlaybackMode.singleLoop => Icons.repeat_one_rounded,
    };
  }
}

class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final VoidCallback? onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: .14),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: IconButton(
          color: Colors.white,
          onPressed: onPressed,
          icon: Icon(icon),
        ),
      ),
    );
  }
}
