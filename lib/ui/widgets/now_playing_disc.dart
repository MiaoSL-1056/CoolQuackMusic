import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import 'artwork.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

Color discRingColor(ColorScheme scheme) {
  final isDark = scheme.brightness == Brightness.dark;
  return Color.lerp(scheme.primary, Colors.white, isDark ? .30 : .16)!;
}

Color discRingTrackColor(ColorScheme scheme) =>
    scheme.outlineVariant.withValues(alpha: .38);

class NowPlayingDisc extends StatefulWidget {
  const NowPlayingDisc({
    super.key,
    required this.player,
    required this.ringSize,
    required this.coverSize,
    this.strokeWidth = 2.2,
    this.ringBackgroundColor,
    this.showTransportIcon = false,
    this.showVinylDetail = false,
    this.coverBorder,
    this.includeSemantics = true,
  }) : assert(coverSize < ringSize);

  final PlayerController player;

  final double ringSize;

  final double coverSize;

  final double strokeWidth;

  final Color? ringBackgroundColor;

  final bool showTransportIcon;

  final bool showVinylDetail;

  final BorderSide? coverBorder;

  final bool includeSemantics;

  @override
  State<NowPlayingDisc> createState() => _NowPlayingDiscState();
}

class _NowPlayingDiscState extends State<NowPlayingDisc>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _rotationPeriod = Duration(seconds: 24);

  late final AnimationController _rotation;
  bool _appInBackground = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(vsync: this, duration: _rotationPeriod);
    WidgetsBinding.instance.addObserver(this);
    _syncRotation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    _reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _syncRotation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInBackground = state != AppLifecycleState.resumed;
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant NowPlayingDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRotation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotation.dispose();
    super.dispose();
  }

  void _syncRotation() {
    final shouldRotate =
        widget.player.isPlaying && !_appInBackground && !_reduceMotion;
    if (shouldRotate) {
      if (!_rotation.isAnimating) {
        _rotation.repeat();
      }
    } else if (_rotation.isAnimating) {
      _rotation.stop(canceled: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final coverSize = widget.coverSize;

    final glassSize = widget.ringSize;

    return AnimatedBuilder(
      animation: widget.player,
      builder: (context, _) {
        _syncRotation();
        final song = widget.player.currentSong;
        final hasSong = song != null;

        Widget disc = SizedBox.square(
          dimension: widget.ringSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.square(
                dimension: glassSize,
                child: const _LiquidGlassDisc(),
              ),

              ValueListenableBuilder<Duration>(
                valueListenable: widget.player.positionListenable,
                builder: (context, position, _) {
                  final durationMs = widget.player.duration.inMilliseconds;
                  final positionMs = position.inMilliseconds;
                  final progress =
                      (durationMs > 0 && hasSong
                              ? positionMs / durationMs
                              : 0.0)
                          .clamp(0.0, 1.0);

                  final ringColor = widget.player.errorMessage != null
                      ? colorScheme.error
                      : discRingColor(colorScheme);
                  return SizedBox.square(
                    dimension: widget.ringSize,
                    child: CircularProgressIndicator(
                      value: hasSong ? progress : 0.0,
                      strokeWidth: widget.strokeWidth,
                      strokeCap: StrokeCap.round,
                      valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                      backgroundColor:
                          widget.ringBackgroundColor ??
                          discRingTrackColor(colorScheme),
                    ),
                  );
                },
              ),

              SizedBox.square(
                dimension: coverSize,
                child: ClipOval(
                  child: hasSong
                      ? RepaintBoundary(
                          child: RotationTransition(
                            turns: _rotation,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Artwork(
                                  url: song.coverUrl,
                                  size: coverSize,
                                  borderRadius: coverSize / 2,
                                ),
                                if (widget.showVinylDetail) ...[
                                  DecoratedBox(
                                    decoration: CqSquircleDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: .25,
                                        ),
                                        width: .8,
                                      ),
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : CqDefaultCover(
                          size: coverSize,
                          iconSize: coverSize * .45,
                        ),
                ),
              ),

              if (widget.showTransportIcon && hasSong)
                Container(
                  width: 18,
                  height: 18,
                  decoration: CqSquircleDecoration(
                    color: Colors.black.withValues(alpha: .45),
                    shape: BoxShape.circle,
                  ),
                  child: CqIcon(
                    widget.player.isPlaying
                        ? CqIconKind.pause
                        : CqIconKind.play,
                    icon: widget.player.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        );

        if (widget.includeSemantics) {
          disc = Semantics(
            container: true,
            label: hasSong ? '正在播放：${song.title} - ${song.artist}' : '暂无播放歌曲',
            child: disc,
          );
        }
        return disc;
      },
    );
  }
}

class _LiquidGlassDisc extends StatelessWidget {
  const _LiquidGlassDisc();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return ClipOval(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9),
        child: DecoratedBox(
          decoration: CqSquircleDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: isDark ? .08 : .14),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
