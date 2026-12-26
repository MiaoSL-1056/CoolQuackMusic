import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/physics.dart';

import '../../audio_source/bilibili/bilibili_video_box.dart';
import '../../audio_source/manager/source_manager.dart';
import '../../audio_source/models.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import '../widgets/artwork.dart';
import '../widgets/audio_effects_sheet.dart';
import '../widgets/marquee_text.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/toast.dart';
import 'lyric_views.dart';
import 'player_comment_button.dart';
import 'player_controls.dart';
import '../widgets/cover_download.dart';

class PosterPlayerPage extends StatefulWidget {
  const PosterPlayerPage({
    super.key,
    required this.player,
    required this.song,
    required this.onQueue,
    required this.auth,
    required this.onArtistTap,
    this.useHero = true,
    this.isPageVisible = true,
    this.morph,
    this.onLyricTap,
    this.onCoverTap,
    this.onVerticalDragDown,
    this.onVerticalDragStart,
    this.onVerticalDragUpdate,
    this.onVerticalDragEnd,
    this.onVerticalDragCancel,
  });

  final PlayerController player;
  final Song song;
  final VoidCallback onQueue;
  final AuthController auth;
  final ValueChanged<Song> onArtistTap;

  /// CQ 迷你胶囊已经自行驱动封面 morph 时关闭 Hero，避免二次飞行动画。
  final bool useHero;

  /// 共享展开进度：0 = 胶囊，1 = 全屏播放页。
  final ValueNotifier<double>? morph;

  /// 本页是否可见（播放页 PageView 的当前页）。划到歌词页后本页被
  /// `AutomaticKeepAliveClientMixin` 留在树上，不门控的话海报歌词预览
  /// 仍会以 ~30Hz setState 空转。
  final bool isPageVisible;
  final VoidCallback? onLyricTap;
  final VoidCallback? onCoverTap;
  final GestureDragDownCallback? onVerticalDragDown;
  final GestureDragStartCallback? onVerticalDragStart;
  final GestureDragUpdateCallback? onVerticalDragUpdate;
  final GestureDragEndCallback? onVerticalDragEnd;
  final GestureDragCancelCallback? onVerticalDragCancel;

  @override
  State<PosterPlayerPage> createState() => _PosterPlayerPageState();
}

class _PosterPlayerPageState extends State<PosterPlayerPage>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;

  AnimationController? _entrance;

  @override
  void initState() {
    super.initState();
    if (widget.morph != null) {
      _entrance = AnimationController.unbounded(vsync: this, value: 0);
      _entrance!.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 170, damping: 24),
          0,
          1,
          0,
        ),
      );
    }
  }

  @override
  void dispose() {
    _entrance?.dispose();
    super.dispose();
  }

  /// B站歌曲：是否用视频播放框替换封面。
  bool _showVideo = false;

  SongResult? get _biliSong {
    if (!SourceManager.instance.bilibiliVideoMode) return null;
    final r = SourceManager.instance.externalSongForSong(widget.song);
    return r != null && r.sourceId == SourceId.bilibili ? r : null;
  }

  @override
  void didUpdateWidget(covariant PosterPlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.hash != widget.song.hash) {
      // 换歌后回到封面形态。
      _showVideo = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragDown: widget.onVerticalDragDown,
      onVerticalDragStart: widget.onVerticalDragStart,
      onVerticalDragUpdate: widget.onVerticalDragUpdate,
      onVerticalDragEnd: widget.onVerticalDragEnd,
      onVerticalDragCancel: widget.onVerticalDragCancel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 650;
          // 矮横屏（手机开横屏模式、矮高平板）：固定块（歌名/歌词预览/
          // 操作栏/进度/控制按钮）合计约 340dp，Spacer 已无弹性可收，
          // 控制按钮会被整段挤出屏幕（对齐上游 PR#111 的问题）。
          // short 档封面改 Expanded+FittedBox 弹性缩放吸收高度缺口；
          // tiny 档再隐藏歌词预览与操作栏，优先保证歌名与控制按钮完整。
          final short = constraints.maxHeight < 560;
          final tiny = constraints.maxHeight < 400;
          final horizontalPadding = compact ? 20.0 : 28.0;

          final maxArtworkHeight =
              (constraints.maxHeight * (compact ? 0.34 : 0.42)).clamp(
                130.0,
                330.0,
              );
          final artworkMaxWidth = math.min(
            constraints.maxWidth - horizontalPadding * 2,
            maxArtworkHeight,
          );

          final biliSong = _biliSong;
          final showVideo = _showVideo && biliSong != null;
          final cover = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: showVideo
                ? null
                : () {
                    widget.onCoverTap?.call();
                  },
            onLongPress: () => downloadCoverToDownloads(
              coverUrl: widget.song.coverUrl,
              title: widget.song.title,
            ),
            child: showVideo
                ? BilibiliVideoBox(song: biliSong)
                : widget.morph == null
                ? _MaybeHero(
                    enabled: widget.useHero,
                    tag: 'player_cover',
                    child: Artwork(
                      url: widget.song.coverUrl,
                      size: double.infinity,
                      borderRadius: 36,
                      // 播放页海报大图：任何形态都保持 2x/600 解码档。
                      highRes: true,
                    ),
                  )
                : ValueListenableBuilder<double>(
                    valueListenable: widget.morph!,
                    builder: (context, value, _) => Opacity(
                      opacity: value.clamp(0.0, 1.0),
                      child: Artwork(
                        url: widget.song.coverUrl,
                        size: double.infinity,
                        borderRadius: 36,
                        highRes: true,
                      ),
                    ),
                  ),
          );
          // B站歌曲：封面右上角提供「看视频 / 返回封面」切换。
          final coverArea = Stack(
            fit: StackFit.expand,
            children: [
              cover,
              if (biliSong != null)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Material(
                    color: Colors.black45,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: showVideo ? '返回封面' : '看视频',
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      icon: Icon(
                        showVideo
                            ? Icons.music_note_rounded
                            : Icons.play_circle_fill_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => setState(() => _showVideo = !_showVideo),
                    ),
                  ),
                ),
            ],
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              compact ? 0 : 2,
              horizontalPadding,
              compact ? 8 : 12,
            ),
            child: Column(
              children: [
                if (!short)
                  SizedBox(height: constraints.maxHeight >= 600 ? 8.0 : 0.0),
                if (short)
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: SizedBox.square(
                          dimension: artworkMaxWidth,
                          child: coverArea,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: artworkMaxWidth),
                    child: AspectRatio(aspectRatio: 1, child: coverArea),
                  ),
                SizedBox(height: compact ? 12 : 20),
                _PosterFadeGroup(
                  morph: widget.morph,
                  child: Column(
                    children: [
                      PosterSongInfoRow(
                        song: widget.song,
                        player: widget.player,
                        auth: widget.auth,
                        onArtistTap: widget.onArtistTap,
                      ),
                      if (!tiny) ...[
                        SizedBox(height: compact ? 8 : 14),
                        PosterLyricPreview(
                          player: widget.player,
                          onLyricTap: widget.onLyricTap,
                          compact: compact,
                          isPageVisible: widget.isPageVisible,
                        ),
                        SizedBox(height: compact ? 8 : 12),
                        PosterActionRail(
                          player: widget.player,
                          song: widget.song,
                          auth: widget.auth,
                        ),
                      ],
                    ],
                  ),
                ),
                if (!short) const Spacer(),
                _PosterBottomSlides(
                  morph: widget.morph,
                  entrance: _entrance,
                  compact: compact,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Progress(player: widget.player, bright: true),
                      SizedBox(height: compact ? 6 : 10),
                      Controls(
                        player: widget.player,
                        bright: true,
                        onQueue: widget.onQueue,
                        compactOverride: short,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MaybeHero extends StatelessWidget {
  const _MaybeHero({
    required this.enabled,
    required this.tag,
    required this.child,
  });

  final bool enabled;
  final Object tag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return enabled ? Hero(tag: tag, child: child) : child;
  }
}

class PosterSongInfoRow extends StatelessWidget {
  const PosterSongInfoRow({
    super.key,
    required this.song,
    required this.player,
    required this.auth,
    required this.onArtistTap,
  });

  final Song song;
  final PlayerController player;
  final AuthController auth;
  final ValueChanged<Song> onArtistTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              MarqueeText.text(
                song.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              // 当前播放源（外部源才显示，酷狗不显示）。
              if (song.source != SongSource.kugou)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    song.source == SongSource.local ? '本地音频' : '外部音源  视频音频',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: .72),
                    ),
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onArtistTap(song),
                      child: Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PlayerAudioQualityPill(player: player, compact: true),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ListenableBuilder(
          listenable: auth,
          builder: (context, _) {
            final liked = auth.isLiked(song);
            // 与顶栏/车机面板统一：仅酷狗源可喜欢，非酷狗禁用
            // （喜欢走歌单 fileId 体系，非酷狗无稳定映射）
            final likeEnabled = song.source == SongSource.kugou;
            return SizedBox(
              width: 44,
              height: 44,
              child: IconButton(
                padding: EdgeInsets.zero,
                iconSize: 26,
                tooltip: liked ? '取消喜欢' : '喜欢',
                onPressed: likeEnabled
                    ? () => toggleLikeWithFeedback(auth, song)
                    : null,
                icon: Icon(
                  liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: liked
                      ? Colors.redAccent
                      : Colors.white.withValues(alpha: likeEnabled ? .7 : .3),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class PosterActionRail extends StatelessWidget {
  const PosterActionRail({
    super.key,
    required this.player,
    required this.song,
    required this.auth,
  });

  final PlayerController player;
  final Song song;
  final AuthController auth;

  Widget _buildDownloadButton(BuildContext context) {
    DownloadController? downloadCtrl;
    try {
      downloadCtrl = player.downloadController;
    } catch (_) {
      downloadCtrl = null;
    }

    if (downloadCtrl != null) {
      final ctrl = downloadCtrl;
      return ListenableBuilder(
        listenable: ctrl,
        builder: (context, _) {
          final downloaded = ctrl.isDownloaded(song);
          if (downloaded) {
            // 已下载：直接显示文字，不再用蓝色图标。
            return TextButton(
              onPressed: () => Toast.info('歌曲已下载'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white.withValues(alpha: .9),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(48, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text(
                '已下载',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            );
          }
          return IconButton(
            iconSize: 24,
            tooltip: '下载',
            icon: const Icon(Icons.download_rounded),
            color: Colors.white.withValues(alpha: .85),
            onPressed: () {
              ctrl.download(song, player.audioQuality);
              Toast.success('已加入下载队列');
            },
          );
        },
      );
    }

    return IconButton(
      iconSize: 24,
      tooltip: '下载',
      icon: const Icon(Icons.download_rounded),
      color: Colors.white.withValues(alpha: .85),
      onPressed: () {
        Toast.info('下载功能未就绪');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        // 1. 收藏到歌单
        IconButton(
          iconSize: 24,
          tooltip: '添加到歌单',
          icon: const Icon(Icons.playlist_add_rounded),
          color: Colors.white.withValues(alpha: .85),
          onPressed: () =>
              showAddToPlaylistSheet(context: context, auth: auth, song: song),
        ),

        // 2. 音效 / 定时
        AnimatedBuilder(
          animation: player,
          builder: (context, _) {
            final hasAudioEffects = player.isAudioEffectsSupported;
            return IconButton(
              iconSize: 24,
              tooltip: hasAudioEffects ? '音效' : '定时播放',
              icon: Icon(
                hasAudioEffects
                    ? Icons.graphic_eq_rounded
                    : Icons.bedtime_rounded,
              ),
              color: Colors.white.withValues(alpha: .85),
              onPressed: () {
                if (hasAudioEffects) {
                  showAudioEffectsSheet(context: context, player: player);
                } else {
                  showSleepTimerSheet(context: context, player: player);
                }
              },
            );
          },
        ),

        // 3. 下载
        _buildDownloadButton(context),

        // 4. 评论
        PlayerCommentButton(
          player: player,
          song: song,
          iconSize: 22,
          iconColor: Colors.white.withValues(alpha: .85),
        ),
      ],
    );
  }
}

int activeLyricIndexFor(List<LyricLine> lyrics, Duration position) {
  if (lyrics.isEmpty) return -1;
  var index = 0;
  for (var i = 0; i < lyrics.length; i++) {
    if (position >= lyrics[i].time) {
      index = i;
    } else {
      break;
    }
  }
  return index;
}

class PosterLyricPreview extends StatefulWidget {
  const PosterLyricPreview({
    super.key,
    required this.player,
    this.onLyricTap,
    this.compact = false,
    this.isPageVisible = true,
  });

  final PlayerController player;
  final VoidCallback? onLyricTap;
  final bool compact;

  /// 本页是否可见。不可见时停掉 ticker：本组件由海报页持有，而海报页
  /// 在划到歌词页后仍被 keep-alive 缓存，否则会持续 ~30Hz setState。
  /// （移动端歌词列表对同一问题已有门控，见 MobileLyricList._syncTicker。）
  final bool isPageVisible;

  @override
  State<PosterLyricPreview> createState() => _PosterLyricPreviewState();
}

class _PosterLyricPreviewState extends State<PosterLyricPreview> {
  late final Ticker _ticker;
  Duration _position = Duration.zero;

  @override
  void initState() {
    super.initState();
    _position = widget.player.lyricPosition;
    _ticker = Ticker(_onTick);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant PosterLyricPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.player.isScrubbing) {
      _position = widget.player.lyricPosition;
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _syncTicker() {
    final shouldTick =
        widget.isPageVisible &&
        widget.player.isPlaying &&
        widget.player.lyrics.isNotEmpty &&
        !widget.player.isScrubbing;
    if (shouldTick && !_ticker.isActive) {
      _ticker.start();
    } else if (!shouldTick && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted || widget.player.isScrubbing) {
      return;
    }
    // 歌词高亮按字推进，~30Hz 刷新视觉足够；无阈值逐帧 setState 会把
    // 预览子树在高刷屏上推到 165Hz 重建（对齐 mobile_lyric_list 的做法）。
    final next = widget.player.lyricPosition;
    if ((next - _position).abs() < const Duration(milliseconds: 20)) {
      return;
    }
    setState(() => _position = next);
  }

  @override
  Widget build(BuildContext context) {
    final previewHeight = widget.compact ? 56.0 : 72.0;
    final lyrics = widget.player.lyrics;

    if (lyrics.isEmpty) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onLyricTap,
        child: SizedBox(
          height: previewHeight,
          child: Center(
            child: Text(
              widget.player.isPreparing ? '歌词加载中...' : '暂无歌词',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: Colors.white.withValues(alpha: .78),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    final index = activeLyricIndexFor(lyrics, _position);
    final current = lyrics[index];
    final next = index + 1 < lyrics.length ? lyrics[index + 1] : null;
    final currentStyle = Theme.of(context).textTheme.titleLarge!.copyWith(
      color: Colors.white,
      fontSize: widget.compact ? 18 : 22,
      height: 1.22,
      fontWeight: FontWeight.w900,
    );
    final nextStyle = Theme.of(context).textTheme.titleMedium!.copyWith(
      color: Colors.white.withValues(alpha: .46),
      fontSize: widget.compact ? 13 : 15,
      height: 1.18,
      fontWeight: FontWeight.w700,
    );

    // 歌词预览每帧更新位置，仅桌面 Windows 排除语义树（AXTree 竞态）
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onLyricTap,
      child: ExcludeSemantics(
        excluding: isDesktopPlatform,
        child: SizedBox(
          height: previewHeight,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            child: Column(
              key: ValueKey(current.time.inMilliseconds),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: widget.compact ? 28 : 34,
                  child: MarqueeSingleLine(
                    textKey: current.time.inMilliseconds,
                    child: LyricText(
                      line: current,
                      active: true,
                      position: _position,
                      styleOverride: currentStyle,
                      textAlign: TextAlign.center,
                      singleLine: true,
                    ),
                  ),
                ),
                SizedBox(height: widget.compact ? 4 : 6),
                SizedBox(
                  height: widget.compact ? 20 : 24,
                  child: MarqueeSingleLine(
                    textKey:
                        current.translation != null &&
                            current.translation!.isNotEmpty
                        ? current.time.inMilliseconds
                        : (next?.time.inMilliseconds ?? -1),
                    child: Text(
                      current.translation != null &&
                              current.translation!.isNotEmpty
                          ? current.translation!
                          : (next?.text ?? ''),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: nextStyle,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MarqueeSingleLine extends StatefulWidget {
  const MarqueeSingleLine({
    super.key,
    required this.child,
    required this.textKey,
  });

  final Widget child;
  final Object textKey;

  @override
  State<MarqueeSingleLine> createState() => _MarqueeSingleLineState();
}

class _MarqueeSingleLineState extends State<MarqueeSingleLine>
    with SingleTickerProviderStateMixin {
  final _viewportKey = GlobalKey();
  final _contentKey = GlobalKey();
  late final AnimationController _controller;
  double _overflow = 0;
  double _contentWidth = 0;

  /// 两份文本之间的空白间隔。
  static const double _marqueeGap = 56;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(covariant MarqueeSingleLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.textKey != widget.textKey) {
      _controller
        ..stop()
        ..reset();
      _overflow = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _measure() {
    if (!mounted) {
      return;
    }
    final viewport = _viewportKey.currentContext?.size?.width ?? 0;
    final content = _contentKey.currentContext?.size?.width ?? 0;
    final overflow = math.max(0.0, content - viewport);
    _contentWidth = content;
    if ((overflow - _overflow).abs() < 1) {
      return;
    }
    setState(() => _overflow = overflow);
    if (overflow > 0) {
      // 一轮 = 一份文本 + 间隔：播完一遍后空出一段再重复。
      _controller
        ..duration = Duration(
          milliseconds: ((content + _marqueeGap) * 42).round().clamp(
            2000,
            20000,
          ),
        )
        ..repeat();
    } else {
      _controller
        ..stop()
        ..reset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return ClipRect(
          key: _viewportKey,
          child: SizedBox(
            width: constraints.maxWidth,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final offset = _overflow <= 0
                    ? 0.0
                    : -(_contentWidth + _marqueeGap) * _controller.value;
                return Align(
                  alignment: _overflow <= 0
                      ? Alignment.center
                      : Alignment.centerLeft,
                  child: Transform.translate(
                    offset: Offset(offset, 0),
                    child: child,
                  ),
                );
              },
              child: OverflowBox(
                minWidth: 0,
                maxWidth: double.infinity,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RepaintBoundary(key: _contentKey, child: widget.child),
                    // 间隔 + 第二份：播完一遍空一段后再接上。
                    if (_overflow > 0) const SizedBox(width: _marqueeGap),
                    if (_overflow > 0) widget.child,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}


class _PosterFadeGroup extends StatelessWidget {
  const _PosterFadeGroup({required this.morph, required this.child});

  final ValueNotifier<double>? morph;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final morph = this.morph;
    if (morph == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: morph,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: Curves.easeOutCubic.transform(value.clamp(0.0, 1.0)),
        child: child,
      ),
    );
  }
}

class _PosterBottomSlides extends StatelessWidget {
  const _PosterBottomSlides({
    required this.morph,
    required this.entrance,
    required this.compact,
    required this.child,
  });

  final ValueNotifier<double>? morph;
  final Animation<double>? entrance;
  final bool compact;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final morph = this.morph;
    if (morph == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: morph,
      child: child,
      builder: (context, value, child) {
        final entranceValue = entrance?.value ?? 1.0;
        final progress = math.min(
          value.clamp(0.0, 1.0),
          entranceValue.clamp(0.0, 1.0),
        );
        final travel = compact ? 72.0 : 104.0;
        return IgnorePointer(
          ignoring: progress < .82,
          child: Opacity(
            opacity: Curves.easeOutCubic.transform(progress),
            child: Transform.translate(
              offset: Offset(
                0,
                (1 - Curves.easeOutCubic.transform(progress)) * travel,
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
