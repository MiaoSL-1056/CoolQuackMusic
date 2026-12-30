import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/utils/app_haptics.dart';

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
import 'download_sheet.dart';
import 'player_cover_hero.dart';
import '../widgets/cover_download.dart';

class PosterPlayerPage extends StatefulWidget {
  const PosterPlayerPage({
    super.key,
    required this.player,
    required this.song,
    required this.onQueue,
    required this.auth,
    required this.onArtistTap,
    this.isPageVisible = true,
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
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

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
                    AppHaptics.lightImpact(HapticCategory.gesture);
                    widget.onCoverTap?.call();
                  },
            onLongPress: () => downloadCoverToDownloads(
              coverUrl: widget.song.coverUrl,
              title: widget.song.title,
            ),
            child: showVideo
                ? BilibiliVideoBox(song: biliSong)
                : Hero(
                    tag: kPlayerCoverHeroTag,

                    flightShuttleBuilder:
                        (
                          flightContext,
                          animation,
                          direction,
                          fromContext,
                          toContext,
                        ) => buildPlayerCoverFlightShuttle(
                          flightContext,
                          animation,
                          direction,
                          fromContext,
                          toContext,
                          widget.song.coverUrl,
                        ),
                    child: Artwork(
                      url: widget.song.coverUrl,
                      size: double.infinity,
                      borderRadius: 8,

                      highRes: true,
                    ),
                  ),
          );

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
                if (!short) const Spacer(flex: 1),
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
                SizedBox(height: compact ? 10 : 14),
                PosterSongInfoRow(
                  song: widget.song,
                  player: widget.player,
                  auth: widget.auth,
                  onArtistTap: widget.onArtistTap,
                ),
                if (!tiny) ...[
                  SizedBox(height: compact ? 10 : 18),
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
                if (!short) const Spacer(flex: 2),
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
          );
        },
      ),
    );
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
            onPressed: () => showPlaybackDownloadSheet(
              context: context,
              song: song,
              player: player,
            ),
          );
        },
      );
    }

    return IconButton(
      iconSize: 24,
      tooltip: '下载',
      icon: const Icon(Icons.download_rounded),
      color: Colors.white.withValues(alpha: .85),
      onPressed: () => showPlaybackDownloadSheet(
        context: context,
        song: song,
        player: player,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        IconButton(
          iconSize: 24,
          tooltip: '添加到歌单',
          icon: const Icon(Icons.playlist_add_rounded),
          color: Colors.white.withValues(alpha: .85),
          onPressed: () =>
              showAddToPlaylistSheet(context: context, auth: auth, song: song),
        ),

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

        _buildDownloadButton(context),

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
