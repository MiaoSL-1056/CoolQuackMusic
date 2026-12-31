import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_lyric/flutter_lyric.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/player_logic.dart';
import '../../models/music_models.dart';
import '../../services/lyric_converter.dart';
import '../form_factor.dart';
import '../desktop/desktop_player_bar.dart' hide formatDuration;
import '../pages/desktop_lyrics_settings_page.dart';
import '../pages/song_detail_page.dart';
import '../widgets/artwork.dart';
import '../widgets/audio_effects_sheet.dart';
import '../widgets/desktop_anchored_menu.dart';
import '../widgets/marquee_text.dart';
import '../widgets/playback_speed_sheet.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/toast.dart';
import 'apple_lyrics_adapter.dart';
import 'desktop_lyric_list.dart';
import 'lyric_display_mode.dart';
import 'lyric_offset_sheet.dart';
import 'lyric_seek_pointer_button.dart';
import 'lyric_toggle_controller.dart';
import 'player_controls.dart';
import 'square_cover_art.dart';
import 'song_info_sheet.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class LandscapePlayerContent extends StatefulWidget {
  const LandscapePlayerContent({
    super.key,
    required this.player,
    required this.auth,
    required this.song,
    required this.onClose,
    required this.onQueue,
  });

  final PlayerController player;
  final AuthController auth;
  final Song song;
  final VoidCallback onClose;
  final VoidCallback onQueue;

  @override
  State<LandscapePlayerContent> createState() => _LandscapePlayerContentState();
}

class _LandscapePlayerContentState extends State<LandscapePlayerContent> {
  final _toggles = LyricToggleController();

  @override
  void initState() {
    super.initState();
    unawaited(_toggles.load());
  }

  @override
  void dispose() {
    _toggles.dispose();
    super.dispose();
  }

  void _openLyricOffsetMenu(Offset anchor) {
    unawaited(
      showLyricOffsetMenu(context, player: widget.player, anchor: anchor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final useBottomBar = isDesktopFormFactor;
    final lyrics = widget.player.lyrics;
    final hasTranslation = lyrics.any((l) => l.translation?.isNotEmpty == true);
    final hasRomanization = lyrics.any(
      (l) => l.romanization?.isNotEmpty == true,
    );
    return AnimatedBuilder(
      animation: _toggles,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 350;

          final splitArtworkFlex = isDesktopFormFactor ? 9 : 10;
          final splitPanelFlex = isDesktopFormFactor ? 12 : 11;
          final content = Column(
            children: [
              LandscapeHeader(
                player: widget.player,
                auth: widget.auth,
                song: widget.song,
                onClose: widget.onClose,
                compact: compact,

                showTranslation: _toggles.showTranslation,
                showRomanization: _toggles.showRomanization,
                hasTranslation: hasTranslation,
                hasRomanization: hasRomanization,
                onToggleTranslation: _toggles.setShowTranslation,
                onToggleRomanization: _toggles.setShowRomanization,
              ),
              SizedBox(height: compact ? 2 : 10),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      flex: splitArtworkFlex,
                      child: LandscapeArtworkShowcase(
                        player: widget.player,
                        song: widget.song,
                        compact: compact,
                        showTranslation: _toggles.showTranslation,
                        showRomanization: _toggles.showRomanization,
                        hasTranslation: hasTranslation,
                        hasRomanization: hasRomanization,
                        onToggleTranslation: _toggles.setShowTranslation,
                        onToggleRomanization: _toggles.setShowRomanization,
                        onOpenLyricOffset: _openLyricOffsetMenu,
                      ),
                    ),
                    SizedBox(width: compact ? 14 : 24),
                    Expanded(
                      flex: splitPanelFlex,
                      child: LandscapeRightPanel(
                        player: widget.player,
                        auth: widget.auth,
                        song: widget.song,
                        onQueue: widget.onQueue,
                        compact: compact,

                        showTransport: !useBottomBar,
                        showTranslation: _toggles.showTranslation,
                        showRomanization: _toggles.showRomanization,
                        onOpenLyricOffset: _openLyricOffsetMenu,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          if (!useBottomBar) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 12 : 20,
                compact ? 2 : 6,
                compact ? 14 : 22,
                compact ? 8 : 12,
              ),
              child: content,
            );
          }

          return Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    compact ? 14 : 24,
                    compact ? 4 : 10,
                    compact ? 16 : 30,
                    compact ? 8 : 16,
                  ),
                  child: content,
                ),
              ),

              DesktopPlayerBar(
                player: widget.player,
                auth: widget.auth,
                overlayDark: true,
                openPlayerPageEnabled: false,
                onCollapse: widget.onClose,
                onOpenSongDetail: isDesktopFormFactor
                    ? (song, tab) =>
                          widget.player.openSongDetailRequest.value = (
                            song: song,
                            commentsTab: tab == SongDetailTab.comments,
                          )
                    : null,
              ),
            ],
          );
        },
      ),
    );
  }
}

class LandscapeHeader extends StatelessWidget {
  const LandscapeHeader({
    super.key,
    required this.player,
    required this.auth,
    required this.song,
    required this.onClose,
    required this.compact,
    this.showTranslation = true,
    this.showRomanization = false,
    this.hasTranslation = false,
    this.hasRomanization = false,
    this.onToggleTranslation,
    this.onToggleRomanization,
    this.showTitle = true,
    this.showQualityPill = false,
  });

  final PlayerController player;
  final AuthController auth;
  final Song song;
  final VoidCallback onClose;
  final bool compact;

  final bool showTitle;

  final bool showQualityPill;

  final bool showTranslation;
  final bool showRomanization;

  final bool hasTranslation;
  final bool hasRomanization;

  final ValueChanged<bool>? onToggleTranslation;
  final ValueChanged<bool>? onToggleRomanization;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: compact ? 44 : 58),
      child: Row(
        children: [
          LandscapeHeaderButton(
            tooltip: '返回',
            size: compact ? 38 : 44,
            iconSize: compact ? 30 : 34,
            onPressed: onClose,
            icon: Icons.keyboard_arrow_left_rounded,
          ),
          SizedBox(width: compact ? 10 : 16),
          Expanded(
            child: showTitle
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MarqueeText.text(
                        song.title,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white.withValues(alpha: .94),
                              fontSize: compact ? 17 : 21,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.2,
                            ),
                      ),
                      if (!compact)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: .72),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          if (showQualityPill) ...[
            PlayerAudioQualityPill(player: player, compact: true),
            SizedBox(width: compact ? 8 : 12),
          ],
          if (!isDesktopFormFactor)
            Builder(
              builder: (moreButtonContext) => LandscapeHeaderButton(
                tooltip: '更多',
                size: compact ? 38 : 44,
                iconSize: compact ? 22 : 24,
                onPressed: () => _showMoreSheet(moreButtonContext),
                icon: Icons.more_horiz_rounded,
              ),
            ),
        ],
      ),
    );
  }

  void _showMoreSheet(BuildContext context) {
    showSongActionSheet(
      context: context,
      song: song,

      anchor: anchorBelow(context),
      actions: [
        SongSheetAction(
          icon: Icons.speed_rounded,
          title: '倍速播放',
          subtitle: player.playbackSpeedLabel,
          onTap: () => showPlaybackSpeedSheet(context: context, player: player),
        ),
        SongSheetAction(
          icon: Icons.high_quality_rounded,
          title: '音质：${player.audioQuality.label}',
          subtitle: '切换当前播放音质',
          onTap: () => showAudioQualityPicker(context, player),
        ),
        SongSheetAction(
          icon: Icons.auto_awesome_rounded,
          title: '试听高潮',
          subtitle: '播放歌曲高潮片段',
          onTap: () async {
            final ok = await player.playClimaxPreview();
            if (!ok) Toast.error('暂无高潮片段');
          },
        ),
        if (player.isAudioEffectsSupported)
          SongSheetAction(
            icon: Icons.graphic_eq_rounded,
            title: '音效',
            subtitle: player.audioEffectsLabel,
            onTap: () =>
                showAudioEffectsSheet(context: context, player: player),
          ),
        if (song.source == SongSource.kugou)
          SongSheetAction(
            icon: Icons.playlist_add_rounded,
            title: '添加到歌单',
            onTap: () => showAddToPlaylistSheet(
              context: context,
              auth: auth,
              song: song,
            ),
          ),
        SongSheetAction(
          icon: Icons.bedtime_rounded,
          title: '定时播放',
          subtitle: player.isSleepTimerActive
              ? '剩余 ${formatSleepRemaining(player.sleepTimerRemaining)}'
              : player.isSleepFinishCurrentSong
              ? '播完歌曲后停止'
              : null,
          onTap: () => showSleepTimerSheet(context: context, player: player),
        ),

        SongSheetAction(
          icon: Icons.info_outline_rounded,
          title: '歌曲信息',
          subtitle: '歌手  专辑  发行年份',
          onTap: () => showSongInfoSheet(
            context: context,
            player: player,
            auth: auth,
            song: song,
          ),
        ),

        if (hasTranslation)
          SongSheetAction(
            icon: Icons.translate_rounded,
            title: '歌词翻译',
            subtitle: showTranslation ? '翻译已开启  点击关闭' : '翻译已关闭  点击开启',
            active: showTranslation,
            onTap: () => onToggleTranslation?.call(!showTranslation),
          ),
        if (hasRomanization)
          SongSheetAction(
            icon: Icons.record_voice_over_rounded,
            title: '歌词音译',
            subtitle: showRomanization ? '音译已开启  点击关闭' : '音译已关闭  点击开启',
            active: showRomanization,
            onTap: () => onToggleRomanization?.call(!showRomanization),
          ),

        SongSheetAction(
          icon: Icons.timer_rounded,
          title: '歌词进度',
          subtitle: PlayerLyricOffsetLogic.formatSigned(player.lyricOffset),
          active: player.hasLyricOffset,
          onTap: () {
            if (!context.mounted) return;
            unawaited(
              showLyricOffsetSheet(context, player: player, song: song),
            );
          },
        ),
        if (player.isDesktopLyricsSupported) ...[
          SongSheetAction(
            icon: player.desktopLyricsEnabled
                ? Icons.lyrics_rounded
                : Icons.lyrics_outlined,
            title: '桌面歌词',
            subtitle: player.desktopLyricsEnabled ? '已开启' : '已关闭',
            onTap: () async {
              await player.setDesktopLyricsEnabled(
                !player.desktopLyricsEnabled,
              );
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
}

class LandscapeHeaderButton extends StatelessWidget {
  const LandscapeHeaderButton({
    super.key,
    required this.tooltip,
    required this.size,
    required this.iconSize,
    required this.onPressed,
    required this.icon,
  });

  final String tooltip;
  final double size;
  final double iconSize;
  final VoidCallback? onPressed;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isDesktopFormFactor
            ? Colors.transparent
            : Colors.white.withValues(alpha: .12),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: SizedBox.square(
          dimension: size,
          child: IconButton(
            color: Colors.white,
            iconSize: iconSize,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(width: size, height: size),
            onPressed: onPressed,
            icon: Icon(icon),
          ),
        ),
      ),
    );
  }
}

class LandscapeArtworkShowcase extends StatefulWidget {
  const LandscapeArtworkShowcase({
    super.key,
    required this.player,
    required this.song,
    required this.compact,
    required this.showTranslation,
    required this.showRomanization,
    required this.hasTranslation,
    required this.hasRomanization,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    this.onOpenLyricOffset,
  });

  final PlayerController player;
  final Song song;
  final bool compact;
  final bool showTranslation;
  final bool showRomanization;
  final bool hasTranslation;
  final bool hasRomanization;
  final ValueChanged<bool> onToggleTranslation;
  final ValueChanged<bool> onToggleRomanization;

  final ValueChanged<Offset>? onOpenLyricOffset;

  @override
  State<LandscapeArtworkShowcase> createState() =>
      _LandscapeArtworkShowcaseState();
}

class _LandscapeArtworkShowcaseState extends State<LandscapeArtworkShowcase>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _rotationController;
  bool _appHidden = false;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 32),
    );
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appHidden = lifecycle != null && _isHiddenState(lifecycle);
    _syncRotation();
  }

  static bool _isHiddenState(AppLifecycleState state) =>
      state != AppLifecycleState.resumed && state != AppLifecycleState.inactive;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appHidden = _isHiddenState(state);
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant LandscapeArtworkShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.hash != widget.song.hash) {
      _rotationController.value = 0;
    }
    _syncRotation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotationController.dispose();
    super.dispose();
  }

  void _syncRotation() {
    if (isDesktopFormFactor && widget.player.isPlaying && !_appHidden) {
      if (!_rotationController.isAnimating) {
        _rotationController.repeat();
      }
    } else if (_rotationController.isAnimating) {
      _rotationController.stop(canceled: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0.0;
        if (velocity < -200) {
          widget.player.next();
        } else if (velocity > 200) {
          widget.player.previous();
        }
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final available = math.min(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );

                return Center(
                  child: isDesktopFormFactor
                      ? _buildRotatingDisc(available)
                      : _buildSquareCover(available),
                );
              },
            ),
          ),

          if (isDesktopFormFactor)
            Positioned(
              left: 2,
              bottom: 4,
              child: LandscapeLyricToggleColumn(
                showTranslation: widget.showTranslation,
                showRomanization: widget.showRomanization,
                hasTranslation: widget.hasTranslation,
                hasRomanization: widget.hasRomanization,
                onToggleTranslation: widget.onToggleTranslation,
                onToggleRomanization: widget.onToggleRomanization,
                hasLyricOffset: widget.player.hasLyricOffset,
                onOpenLyricOffset: widget.onOpenLyricOffset,
                buttonSize: widget.compact ? 32.0 : 36.0,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSquareCover(double available) {
    final side = (available * (widget.compact ? .92 : 1.0))
        .clamp(140.0, 600.0)
        .toDouble();
    return ExcludeSemantics(
      excluding: isDesktopPlatform,
      child: SquareCoverArt(coverUrl: widget.song.coverUrl, side: side),
    );
  }

  Widget _buildRotatingDisc(double available) {
    final discSize = (available * (widget.compact ? .84 : .9))
        .clamp(150.0, 330.0)
        .toDouble();
    final coverSize = discSize * (widget.compact ? .58 : .70);

    return ExcludeSemantics(
      excluding: isDesktopPlatform,
      child: SizedBox.square(
        dimension: discSize,
        child: AnimatedBuilder(
          animation: _rotationController,
          builder: (context, child) {
            return Transform.rotate(
              angle: _rotationController.value * math.pi * 2,
              child: child,
            );
          },

          child: RepaintBoundary(
            child: Stack(
              alignment: Alignment.center,
              children: [
                DecoratedBox(
                  decoration: CqSquircleDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Colors.white.withValues(alpha: .88),
                        Colors.white.withValues(alpha: .58),
                        Colors.white.withValues(alpha: .22),
                      ],
                      stops: const [0, .62, 1],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .26),
                        blurRadius: 30,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
                  child: const SizedBox.expand(),
                ),
                for (final ratio in const [.36, .52, .68, .82])
                  SizedBox.square(
                    dimension: discSize * ratio,
                    child: DecoratedBox(
                      decoration: CqSquircleDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: .16),
                        ),
                      ),
                    ),
                  ),
                ClipOval(
                  child: Artwork(
                    url: widget.song.coverUrl,
                    size: coverSize,
                    borderRadius: coverSize,

                    highRes: true,
                  ),
                ),
                SizedBox.square(
                  dimension: discSize * .08,
                  child: DecoratedBox(
                    decoration: CqSquircleDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: .82),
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

class LandscapeRightPanel extends StatelessWidget {
  const LandscapeRightPanel({
    super.key,
    required this.player,
    required this.auth,
    required this.song,
    required this.onQueue,
    required this.compact,
    this.showTransport = true,
    this.showTranslation = true,
    this.showRomanization = false,
    this.onOpenLyricOffset,
  });

  final PlayerController player;
  final AuthController auth;
  final Song? song;
  final VoidCallback onQueue;
  final bool compact;

  final bool showTransport;

  final bool showTranslation;
  final bool showRomanization;

  final ValueChanged<Offset>? onOpenLyricOffset;

  @override
  Widget build(BuildContext context) {
    final currentSong = song;
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScaler = MediaQuery.textScalerOf(context);
        final textScale = textScaler.scale(1.0);
        final veryTight =
            constraints.maxHeight < 250 ||
            (textScale > 1.4 && constraints.maxHeight < 250 * textScale);

        final headlineScaler = textScaler.clamp(maxScaleFactor: 1.4);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (currentSong != null)
              Padding(
                padding: EdgeInsets.only(
                  bottom: veryTight ? 4.0 : 12.0,
                  top: veryTight ? 0.0 : 6.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      currentSong.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: headlineScaler,

                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white.withValues(alpha: .94),
                        fontSize: compact ? 20 : 26,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (!veryTight) ...[
                      const SizedBox(height: 3),
                      Text(
                        currentSong.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: headlineScaler,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: .66),
                          fontSize: compact ? 13.5 : 15.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: LandscapeLyricPanel(
                player: player,
                songHash: currentSong?.hash ?? '',
                lyrics: player.lyrics,
                compact: compact || veryTight,
                showTranslation: showTranslation,
                showRomanization: showRomanization,
                onOpenLyricOffset: onOpenLyricOffset,
              ),
            ),
            if (showTransport) ...[
              SizedBox(height: veryTight ? 2 : 6),
              Progress(player: player, bright: true, compact: true),
              SizedBox(height: veryTight ? 0 : 4),
              Controls(
                player: player,
                bright: true,
                onQueue: onQueue,
                compactOverride: true,
                denseOverride: veryTight,
                likeAuth: auth,
                likeSong: song,
              ),
            ],
          ],
        );
      },
    );
  }
}

class LandscapeLyricPanel extends StatefulWidget {
  const LandscapeLyricPanel({
    super.key,
    required this.player,
    required this.songHash,
    required this.lyrics,
    required this.compact,
    this.showTranslation = true,
    this.showRomanization = false,
    this.onOpenLyricOffset,
  });

  final PlayerController player;
  final String songHash;
  final List<LyricLine> lyrics;
  final bool compact;

  final bool showTranslation;
  final bool showRomanization;

  final ValueChanged<Offset>? onOpenLyricOffset;

  @override
  State<LandscapeLyricPanel> createState() => _LandscapeLyricPanelState();
}

class _LandscapeLyricPanelState extends State<LandscapeLyricPanel> {
  late final LyricController _lyricController;
  late final Ticker _ticker;
  bool _isUserSelecting = false;

  Duration _lastSentProgress = Duration.zero;

  List<LyricLine> _loadedLyrics = const [];

  bool _lastPreparing = false;

  Duration _lastLyricOffset = Duration.zero;

  @override
  void initState() {
    super.initState();
    _loadedLyrics = widget.lyrics;
    _lastPreparing = widget.player.isPreparing;
    _lyricController = LyricController();
    _lyricController.setOnTapLineCallback((position) {
      _lastSentProgress = position;
      _lyricController.setProgress(position);
      widget.player.seekToAndPlay(position);
    });
    _lyricController.isSelectingNotifier.addListener(_onSelectingChanged);
    widget.player.addListener(_onPlayerChanged);
    _syncLyrics();
    _ticker = Ticker(_onTick);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant LandscapeLyricPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerChanged);
      widget.player.addListener(_onPlayerChanged);
      _lastPreparing = widget.player.isPreparing;
    }
    if (oldWidget.songHash != widget.songHash ||
        oldWidget.showTranslation != widget.showTranslation ||
        oldWidget.showRomanization != widget.showRomanization ||
        !_sameLyricContent(oldWidget.lyrics, widget.lyrics)) {
      _loadedLyrics = widget.lyrics;
      _syncLyrics();
    }
    _syncTicker();
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    _lyricController.isSelectingNotifier.removeListener(_onSelectingChanged);
    _ticker.dispose();
    _lyricController.dispose();
    super.dispose();
  }

  void _onSelectingChanged() {
    _isUserSelecting = _lyricController.isSelectingNotifier.value;
    _syncTicker();
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    final current = widget.player.lyrics;
    final preparing = widget.player.isPreparing;
    if (!_sameLyricContent(current, _loadedLyrics) ||
        preparing != _lastPreparing) {
      _loadedLyrics = current;
      _lastPreparing = preparing;
      setState(() {
        _syncLyrics();
        _syncTicker();
      });
      return;
    }
    if (widget.player.lyricOffset != _lastLyricOffset) {
      _lastLyricOffset = widget.player.lyricOffset;
      final position = widget.player.lyricPosition;
      _lastSentProgress = position;
      _lyricController.setProgress(position);
      setState(() {});
      return;
    }
    _syncTicker();
  }

  void _syncLyrics() {
    final lyrics = _loadedLyrics;
    if (lyrics.isNotEmpty) {
      final model = convertToFlutterLyricModel(
        lyrics,
        showTranslation: widget.showTranslation,
        showRomanization: widget.showRomanization,
      );
      _lyricController.loadLyricModel(model);

      final current = widget.player.lyricPosition;
      _lastSentProgress = current;
      _lyricController.setProgress(current);
    }
  }

  bool _sameLyricContent(List<LyricLine> a, List<LyricLine> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _openOffsetAtCenter() {
    final box = context.findRenderObject() as RenderBox?;
    final anchor = (box == null || !box.hasSize)
        ? Offset.zero
        : box.localToGlobal(box.size.center(Offset.zero));
    widget.onOpenLyricOffset?.call(anchor);
  }

  void _syncTicker() {
    final useAppleLyrics =
        widget.player.lyricMotionStyle == LyricMotionStyle.lively;
    final shouldTick =
        !useAppleLyrics &&
        widget.player.isPlaying &&
        _loadedLyrics.isNotEmpty &&
        !widget.player.isScrubbing &&
        !_isUserSelecting;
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

    final pos = widget.player.lyricPosition;
    if (widget.player.isPreparing &&
        _lastSentProgress > Duration.zero &&
        (pos <= Duration.zero ||
            _lastSentProgress - pos > const Duration(milliseconds: 500))) {
      return;
    }
    _lastSentProgress = pos;
    _lyricController.setProgress(pos);
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.player;
    final lyrics = _loadedLyrics;
    if (lyrics.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Text(
          player.isPreparing ? '正在准备音乐...' : '暂无歌词',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: Colors.white.withValues(alpha: .82),
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }

    if (player.lyricMotionStyle == LyricMotionStyle.lively) {
      return ExcludeSemantics(
        excluding: isDesktopPlatform,
        child: CoolQuackAppleLyrics(
          player: player,
          songHash: widget.songHash,
          lyrics: lyrics,
          showTranslation: widget.showTranslation,
          showRomanization: widget.showRomanization,
          lyricScale: widget.compact ? 0.85 : 1.0,
          isPageVisible: true,
          onLongPressLine: widget.onOpenLyricOffset == null
              ? null
              : _openOffsetAtCenter,
        ),
      );
    }

    if (isDesktopFormFactor) {
      return ExcludeSemantics(
        excluding: isDesktopPlatform,
        child: DesktopLyricList(
          player: player,
          songHash: widget.songHash,
          lyrics: lyrics,
          activeIndex: player.activeLyricIndex,
          displayMode: lyricDisplayModeOf(
            showTranslation: widget.showTranslation,
            showRomanization: widget.showRomanization,
          ),
          lyricScale: widget.compact ? 0.85 : 1.0,
          motionStyle: player.lyricMotionStyle,
          onSecondaryTapLine: widget.onOpenLyricOffset,
        ),
      );
    }

    final lyricStyle = landscapeLyricStyleFor(
      Theme.of(context).textTheme,
      compact: widget.compact,
      appearance: player.lyricAppearance,
    );

    return ExcludeSemantics(
      excluding: isDesktopPlatform,
      child: Stack(
        children: [
          LyricView(controller: _lyricController, style: lyricStyle),
          _buildSelectionCrosshair(),
        ],
      ),
    );
  }

  Widget _buildSelectionCrosshair() {
    return SelectListenableBuilder(
      controller: _lyricController,
      builder: (state, _) {
        return Positioned(
          left: 0,
          right: 12,
          top: state.centerY - 14,
          height: 28,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: IgnorePointer(
                  child: Container(
                    height: 1,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: CqSquircleDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0.0),
                          Colors.white.withValues(alpha: 0.08),
                          Colors.white.withValues(alpha: 0.28),
                          Colors.white.withValues(alpha: 0.14),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              LyricSeekPointerButton(
                key: const ValueKey('landscape_lyric_seek_pointer_button'),
                timeText: formatDuration(state.duration),
                onTap: () {
                  _lastSentProgress = state.duration;
                  _lyricController.setProgress(state.duration);
                  _lyricController.stopSelection();
                  widget.player.seekToAndPlay(state.duration);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class LandscapeLyricToggleColumn extends StatelessWidget {
  const LandscapeLyricToggleColumn({
    super.key,
    required this.showTranslation,
    required this.showRomanization,
    required this.hasTranslation,
    required this.hasRomanization,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    this.hasLyricOffset = false,
    this.onOpenLyricOffset,
    this.buttonSize = 36,
  });

  final bool showTranslation;
  final bool showRomanization;
  final bool hasTranslation;
  final bool hasRomanization;
  final ValueChanged<bool> onToggleTranslation;
  final ValueChanged<bool> onToggleRomanization;

  final bool hasLyricOffset;

  final ValueChanged<Offset>? onOpenLyricOffset;

  final double buttonSize;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onOpenLyricOffset != null) ...[
          _LyricOffsetAnchorButton(
            size: buttonSize,
            isOn: hasLyricOffset,
            onOpen: onOpenLyricOffset!,
          ),
          if (hasTranslation || hasRomanization)
            SizedBox(height: buttonSize * .24),
        ],
        if (hasTranslation)
          _LandscapeSquareToggle(
            label: '译',
            size: buttonSize,
            isOn: showTranslation,
            tooltip: '翻译 (${showTranslation ? '已开启' : '已关闭'})',
            onToggle: () => onToggleTranslation(!showTranslation),
          ),
        if (hasTranslation && hasRomanization)
          SizedBox(height: buttonSize * .24),
        if (hasRomanization)
          _LandscapeSquareToggle(
            label: '音',
            size: buttonSize,
            isOn: showRomanization,
            tooltip: '拼音/音译 (${showRomanization ? '已开启' : '已关闭'})',
            onToggle: () => onToggleRomanization(!showRomanization),
          ),
      ],
    );
  }
}

class _LyricOffsetAnchorButton extends StatelessWidget {
  const _LyricOffsetAnchorButton({
    required this.size,
    required this.isOn,
    required this.onOpen,
  });

  final double size;
  final bool isOn;
  final ValueChanged<Offset> onOpen;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final borderColor = isOn ? accent : Colors.white.withValues(alpha: .30);
    final foreground = isOn ? accent : Colors.white.withValues(alpha: .55);

    return Tooltip(
      message: isOn ? '歌词进度（已调整）' : '调整歌词进度',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onOpen(anchorAboveRight(context)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: size,
            height: size,
            decoration: CqSquircleDecoration(
              borderRadius: BorderRadius.circular(size * .26),
              border: Border.all(color: borderColor, width: 1.4),
              color: isOn ? accent.withValues(alpha: .14) : null,
            ),
            alignment: Alignment.center,
            child: Text(
              '调',
              style: TextStyle(
                fontSize: size * .42,
                fontWeight: FontWeight.w700,
                color: foreground,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LandscapeSquareToggle extends StatelessWidget {
  const _LandscapeSquareToggle({
    required this.label,
    required this.size,
    required this.isOn,
    required this.tooltip,
    required this.onToggle,
  });

  final String label;
  final double size;
  final bool isOn;
  final String tooltip;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final borderColor = isOn ? accent : Colors.white.withValues(alpha: .30);
    final foreground = isOn ? accent : Colors.white.withValues(alpha: .55);

    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: size,
            height: size,
            decoration: CqSquircleDecoration(
              borderRadius: BorderRadius.circular(size * .26),
              border: Border.all(color: borderColor, width: 1.4),
              color: isOn ? accent.withValues(alpha: .14) : null,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: size * .42,
                fontWeight: FontWeight.w700,
                color: foreground,
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

LyricStyle landscapeLyricStyleFor(
  TextTheme textTheme, {
  required bool compact,
  LyricAppearance appearance = LyricAppearance.defaults,
}) {
  final fontSize = compact ? 26.0 : 34.0;
  final inactiveFontSize = compact ? 18.0 : 24.0;
  final align = appearance.alignment;
  return LyricStyles.default1.copyWith(
    textStyle: textTheme.titleLarge!.copyWith(
      color: Colors.white.withValues(alpha: .34),
      fontSize: inactiveFontSize,
      height: 1.18,
      fontWeight: appearance.fontWeight.inactive,
    ),
    activeStyle: textTheme.headlineMedium!.copyWith(
      color: Colors.white.withValues(alpha: .34),
      fontSize: fontSize,
      height: 1.18,
      fontWeight: appearance.fontWeight.active,
    ),

    translationStyle: textTheme.titleLarge!.copyWith(
      color: Colors.white.withValues(alpha: .62),
      fontSize: compact ? 18 : 22,
      height: 1.22,
      fontWeight: appearance.fontWeight.inactive,
    ),
    translationActiveColor: Colors.white.withValues(alpha: .88),
    translationLineGap: compact ? 3 : 5,
    selectedColor: Colors.white.withValues(alpha: .85),
    selectedTranslationColor: Colors.white.withValues(alpha: .70),
    lineGap: appearance.scaleLineGap(compact ? 12 : 20),
    contentPadding: EdgeInsets.symmetric(
      horizontal: 24,
      vertical: compact ? 20 : 40,
    ),
    fadeRange: FadeRange(top: 40, bottom: 40),
    textAlign: align.textAlign,
    contentAlignment: align.crossAxisAlignment,
    activeHighlightColor: Colors.white,
  );
}
