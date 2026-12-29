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
            // 统一半透明灰色（无损也一样），不做颜色区分。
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
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 12 : 15,
                  ),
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

/// 拖拽值保存在本 State 局部，不触碰 controller 的 scrub 锁：
/// 即使拖拽中组件被移除（如 Esc 关闭页面导致 onChangeEnd 不触发），
/// 也不会残留 scrubbing 状态导致进度/歌词冻结
/// （与桌面底部播放栏 `_ProgressBar` 同一套方案）。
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
        // 拖拽中显示拖拽位置，其余时刻跟随播放进度。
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
                // Google 风格进度条：无头部圆点，亮/暗两段表达进度。
                trackHeight: widget.compact ? 4 : 6,
                // 视觉仍无圆点，但把命中半径放大到 12（原来 0，
                // 手指很难点在进度条上）。
                // 完全不可见的圆点：视觉消失，只留命中半径。
                // 圆点半径为 0：进度条上完全不画可见圆点（命中区仍靠整条
                // 轨道与 overlay 的透明大半径承担）。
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
                // 头部圆点保留但完全透明：视觉无圆，只有大命中区。
                thumbColor: Colors.transparent,
                disabledThumbColor: Colors.transparent,
                overlayColor: Colors.transparent,
                activeTickMarkColor: Colors.transparent,
                inactiveTickMarkColor: Colors.transparent,
                // 不再在轨道上画半透明高潮标记（会像进度条上顶着一个半透明圆点）。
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
                    await player.seek(
                      Duration(milliseconds: value.round()),
                    );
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

/// 播放页进度条的高潮标记轨道已抽到共享组件 [ClimaxSliderTrackShape]
/// （`lib/ui/widgets/climax_slider_track.dart`），与桌面底部播放栏共用，
/// 此处保留别名以收敛改动。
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
    // 播放/暂停图标、播放模式、音质等状态来自 PlayerController：播放页外层
    // 不再随任意 player 通知整页重建（性能优化），控件必须自己监听——否则
    // 点暂停后音乐停了，按钮图标仍停在播放态。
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
        // 超大按钮仅在车机模式开启时使用，普通横屏用标准尺寸。
        final isCar = isLandscape && ThemeController.instance.carModeEnabled;
        final likeAuth = this.likeAuth;
        final likeSong = this.likeSong;
        final showLike = isCar && likeAuth != null && likeSong != null;
        // 车机播放页（沉浸/分栏）：常用三键（上一首/播放暂停/下一首）居中，
        // 播放模式、收藏、队列收小一档放两边（issue #42 复核）。
        final centeredTransport = isCar;
        final sideScale = centeredTransport ? .8 : 1.0;

        // 车机那一套尺寸是按 1280 宽屏定的：800x480、1024x600 这类窄屏塞不下
        // 同一排（实测分别溢出 144 / 26dp，黄黑条纹直接糊在控制键上）。
        // 按可用宽度等比缩一档，保住一排不换行、也不把播放键缩没。
        //
        // 不设下限：分栏版式在 480x320 这类极窄车机窗口里右栏只有 ~230dp，
        // 原先的 .5 下限会把这一排锁在 264dp，反而制造 34dp 溢出。宁可极端
        // 窄屏上按钮更小，也不能溢出。
        //
        // 公式必须与实际按钮尺寸用同一组基数：此前用写死的 56/72/96 估算，
        // 而真实边缘键是 64、切歌 80、播放 104，且居中布局两侧各只有一半
        // 剩余宽度 → 800x480 @ 字体 1.3 时右侧「喜欢+队列」溢出 19dp。
        final edgeBase =
            (dense ? 34.0 : (isCar ? 64.0 : 48.0)) * sideScale;
        final skipBase = dense ? 42.0 : (isCar ? 80.0 : 64.0);
        final playBase = dense ? 58.0 : (isCar ? 104.0 : 80.0);
        final gapBase = dense
            ? 3.0
            : (isCar ? 24.0 : (compact ? 5.0 : 9.0));
        final carNeededWidth = centeredTransport
            // 中间：上一首 + 间隙 + 播放 + 间隙 + 下一首。
            ? (skipBase * 2 + playBase + gapBase * 2) +
                  // 两侧各分一半剩余宽度，取更宽的一侧（右侧多了收藏）。
                  2.0 *
                      ((showLike ? edgeBase + gapBase + edgeBase : edgeBase))
            : edgeBase * 2 +
                  skipBase * 2 +
                  playBase +
                  gapBase * (showLike ? 5 : 4) +
                  (showLike ? edgeBase : 0.0);
        // 非车机也同样按可用宽度等比缩：360dp 宽的小屏（海报页 short 模式）
        // 控制行本来就会差 4dp 溢出，等比微缩一档塞下，比挤断换行好。
        final carFit = !constraints.maxWidth.isFinite ||
                constraints.maxWidth >= carNeededWidth
            ? 1.0
            : (constraints.maxWidth / carNeededWidth).clamp(0.0, 1.0);
        // 全局统一：边缘键 = 48、切歌键 = 64、播放主键 = 80（车机放大 1.5x）。
        final edgeButtonSize =
            (dense ? 34.0 : (isCar ? 64.0 : 48.0)) *
            carFit *
            sideScale;
        final edgeIconSize =
            (dense ? 21.0 : (isCar ? 34.0 : (compact ? 24.0 : 27.0))) *
            carFit *
            sideScale;
        final skipButtonSize =
            (dense ? 42.0 : (isCar ? 80.0 : 64.0)) * carFit;
        final skipIconSize =
            (dense ? 33.0 : (isCar ? 54.0 : (compact ? 40.0 : 46.0))) * carFit;
        final playButtonSize =
            (dense ? 58.0 : (isCar ? 104.0 : 80.0)) * carFit;
        final playIconSize =
            (dense ? 46.0 : (isCar ? 72.0 : (compact ? 56.0 : 64.0))) * carFit;
        final gap =
            (dense ? 3.0 : (isCar ? 24.0 : (compact ? 5.0 : 9.0))) * carFit;

        // ---- 各按钮 ----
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
        // 收藏只在车机模式、且有歌曲/登录态时出现（与原先同一门槛）。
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
          // 常用三键居中：两侧各一个等宽 Expanded，主控组永远落在整行正中。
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
            if (likeButton != null) ...[
              likeButton,
              SizedBox(width: gap),
            ],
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

