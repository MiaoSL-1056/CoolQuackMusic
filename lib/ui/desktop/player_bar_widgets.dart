import 'dart:math' show pi;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

const double kVolumeWheelStep = 0.05;

const double kDefaultRestoreVolume = 0.5;

IconData playbackModeIcon(PlaybackMode mode) {
  return switch (mode) {
    PlaybackMode.playlistLoop => Icons.repeat_rounded,
    PlaybackMode.shuffle => Icons.shuffle_rounded,
    PlaybackMode.singleLoop => Icons.repeat_one_rounded,
  };
}

String playbackModeTooltip(PlaybackMode mode) {
  return switch (mode) {
    PlaybackMode.playlistLoop => '列表循环（点击切换）',
    PlaybackMode.shuffle => '随机播放（点击切换）',
    PlaybackMode.singleLoop => '单曲循环（点击切换）',
  };
}

IconData volumeIconFor(double volume) {
  if (volume <= 0) return Icons.volume_off_rounded;
  return volume < 0.5 ? Icons.volume_down_rounded : Icons.volume_up_rounded;
}

(double, double?) toggleMute(double currentVolume, double? remembered) {
  if (currentVolume > 0) {
    return (0.0, currentVolume.clamp(0.0, 1.0));
  }
  final restored = (remembered ?? kDefaultRestoreVolume).clamp(0.0, 1.0);
  return (restored, remembered);
}

double applyVolumeWheel(
  double currentVolume,
  bool scrollUp, {
  double step = kVolumeWheelStep,
}) {
  return (currentVolume + (scrollUp ? step : -step)).clamp(0.0, 1.0);
}

Duration positionForHover(double localX, double trackWidth, Duration duration) {
  if (trackWidth <= 0 || duration <= Duration.zero) return Duration.zero;
  final fraction = (localX / trackWidth).clamp(0.0, 1.0);
  return Duration(milliseconds: (duration.inMilliseconds * fraction).round());
}

class PlayModeButton extends StatelessWidget {
  const PlayModeButton({super.key, required this.player, this.iconSize = 22});

  final PlayerController player;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: playbackModeTooltip(player.playbackMode),
      onPressed: player.cyclePlaybackMode,
      icon: Icon(playbackModeIcon(player.playbackMode), size: iconSize),
      color: Theme.of(context).colorScheme.onSurface,
    );
  }
}

class VolumeIconButton extends StatefulWidget {
  const VolumeIconButton({super.key, required this.player, this.iconSize = 20});

  final PlayerController player;
  final double iconSize;

  @override
  State<VolumeIconButton> createState() => _VolumeIconButtonState();
}

class _VolumeIconButtonState extends State<VolumeIconButton> {
  double? _volumeBeforeMute;

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;

    widget.player.setVolume(
      applyVolumeWheel(widget.player.volume, event.scrollDelta.dy < 0),
    );
  }

  void _handleTap() {
    final (volume, memory) = toggleMute(
      widget.player.volume,
      _volumeBeforeMute,
    );
    setState(() => _volumeBeforeMute = memory);
    widget.player.setVolume(volume);
  }

  @override
  Widget build(BuildContext context) {
    final volume = widget.player.volume.clamp(0.0, 1.0);
    return Tooltip(
      message: volume <= 0 ? '取消静音' : '静音',
      child: Listener(
        onPointerSignal: _handlePointerSignal,
        child: InkWell(
          onTap: _handleTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              volumeIconFor(volume),
              size: widget.iconSize,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class VolumePopoverButton extends StatefulWidget {
  const VolumePopoverButton({
    super.key,
    required this.player,
    this.iconSize = 22,
  });

  final PlayerController player;
  final double iconSize;

  @override
  State<VolumePopoverButton> createState() => _VolumePopoverButtonState();
}

class _VolumePopoverButtonState extends State<VolumePopoverButton> {
  final OverlayPortalController _overlayController = OverlayPortalController();
  final LayerLink _link = LayerLink();
  double? _volumeBeforeMute;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerChanged);
  }

  @override
  void didUpdateWidget(covariant VolumePopoverButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerChanged);
      widget.player.addListener(_onPlayerChanged);
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    if (mounted) setState(() {});
  }

  void _toggle() {
    if (_overlayController.isShowing) {
      _hide();
    } else {
      _show();
    }
  }

  void _show() {
    _overlayController.show();
    if (mounted) setState(() {});
  }

  void _hide() {
    if (_overlayController.isShowing) {
      _overlayController.hide();
      if (mounted) setState(() {});
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    widget.player.setVolume(
      applyVolumeWheel(widget.player.volume, event.scrollDelta.dy < 0),
    );
  }

  void _handleMuteToggle() {
    final (newVol, mem) = toggleMute(widget.player.volume, _volumeBeforeMute);
    setState(() => _volumeBeforeMute = mem);
    widget.player.setVolume(newVol);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isOpen = _overlayController.isShowing;
    final volume = widget.player.volume.clamp(0.0, 1.0);

    return TapRegion(
      groupId: 'desktop_volume_popover',
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _overlayController,
          overlayChildBuilder: (context) {
            return Stack(
              children: [
                CompositedTransformFollower(
                  link: _link,
                  targetAnchor: Alignment.topCenter,
                  followerAnchor: Alignment.bottomCenter,
                  offset: const Offset(0, -8),
                  child: TapRegion(
                    groupId: 'desktop_volume_popover',
                    onTapOutside: (_) => _hide(),
                    child: _VolumePopoverCard(
                      player: widget.player,
                      onMuteToggle: _handleMuteToggle,
                      onPointerSignal: _handlePointerSignal,
                    ),
                  ),
                ),
              ],
            );
          },
          child: Tooltip(
            message: '音量',
            child: Listener(
              onPointerSignal: _handlePointerSignal,
              child: Container(
                decoration: CqSquircleDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isOpen
                        ? colorScheme.primary.withValues(alpha: 0.6)
                        : Colors.transparent,
                    width: 1.5,
                  ),
                  color: isOpen
                      ? colorScheme.primary.withValues(alpha: 0.08)
                      : Colors.transparent,
                ),
                child: IconButton(
                  onPressed: _toggle,
                  icon: Icon(volumeIconFor(volume), size: widget.iconSize),
                  color: isOpen ? colorScheme.primary : colorScheme.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VolumePopoverCard extends StatefulWidget {
  const _VolumePopoverCard({
    required this.player,
    required this.onMuteToggle,
    required this.onPointerSignal,
  });

  final PlayerController player;
  final VoidCallback onMuteToggle;
  final ValueChanged<PointerSignalEvent> onPointerSignal;

  @override
  State<_VolumePopoverCard> createState() => _VolumePopoverCardState();
}

class _VolumePopoverCardState extends State<_VolumePopoverCard> {
  double? _dragValue;

  @override
  void didUpdateWidget(covariant _VolumePopoverCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.player != oldWidget.player) {
      _dragValue = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF262D3D) : Colors.white;
    final borderColor = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.3 : 0.5,
    );

    return AnimatedBuilder(
      animation: widget.player,
      builder: (context, _) {
        final volume = (_dragValue ?? widget.player.volume).clamp(0.0, 1.0);
        final percent = (volume * 100).round();

        return Listener(
          onPointerSignal: widget.onPointerSignal,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 178,
                decoration: CqSquircleDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor, width: 1),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.4 : 0.12,
                      ),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 8),

                    SizedBox(
                      height: 100,
                      width: 32,
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 10,
                            ),
                            activeTrackColor: colorScheme.primary,
                            thumbColor: colorScheme.primary,
                            inactiveTrackColor: colorScheme.outlineVariant
                                .withValues(alpha: 0.3),
                          ),
                          child: Slider(
                            value: volume,
                            onChanged: (val) {
                              setState(() => _dragValue = val);
                              widget.player.setVolume(val);
                            },
                            onChangeEnd: (val) {
                              widget.player.setVolume(val);
                              if (mounted) {
                                setState(() => _dragValue = null);
                              }
                            },
                          ),
                        ),
                      ),
                    ),

                    Text(
                      '$percent%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),

                    IconButton(
                      key: const ValueKey('volume_popover_mute_button'),
                      tooltip: volume <= 0 ? '取消静音' : '静音',
                      onPressed: widget.onMuteToggle,
                      icon: Icon(
                        volumeIconFor(volume),
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
              Transform.translate(
                offset: const Offset(0, -1),
                child: CustomPaint(
                  size: const Size(12, 6),
                  painter: _BeakPainter(color: bg, borderColor: borderColor),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BeakPainter extends CustomPainter {
  const _BeakPainter({required this.color, required this.borderColor});

  final Color color;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fillPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0)
      ..close();

    canvas.drawPath(path, fillPaint);

    final borderPath = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width, 0);
    canvas.drawPath(borderPath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _BeakPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.borderColor != borderColor;
}

class HoverTimeBubble extends StatefulWidget {
  const HoverTimeBubble({
    super.key,
    required this.duration,
    required this.showBubble,
    required this.formatDuration,
    required this.child,
  });

  final Duration duration;

  final bool showBubble;

  final String Function(Duration) formatDuration;

  final Widget child;

  @override
  State<HoverTimeBubble> createState() => _HoverTimeBubbleState();
}

class _HoverTimeBubbleState extends State<HoverTimeBubble> {
  double? _hoverX;

  double _trackWidth = 0;

  bool get _visible =>
      widget.showBubble && widget.duration > Duration.zero && _hoverX != null;

  void _onHover(PointerEvent event) {
    final box = context.findRenderObject();
    setState(() {
      _hoverX = event.localPosition.dx;
      if (box is RenderBox && box.hasSize) {
        _trackWidth = box.size.width;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: _onHover,
      onExit: (_) => setState(() => _hoverX = null),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (_visible)
            Positioned(
              top: 0,
              left: _hoverX!.clamp(0.0, _trackWidth),
              child: FractionalTranslation(
                translation: const Offset(-0.5, 0),

                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey('hover_time_bubble'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: CqSquircleDecoration(
                      color: colorScheme.inverseSurface,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      widget.formatDuration(
                        positionForHover(
                          _hoverX!,
                          _trackWidth,
                          widget.duration,
                        ),
                      ),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onInverseSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ExpandDetailIcon extends StatelessWidget {
  const ExpandDetailIcon({
    super.key,
    this.size = 18,
    this.color = Colors.white,
    this.strokeWidth = 2.0,
  });

  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _ExpandDetailPainter(color: color, strokeWidth: strokeWidth),
    );
  }
}

class _ExpandDetailPainter extends CustomPainter {
  const _ExpandDetailPainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;
    final p = strokeWidth / 2;

    final pathTopRight = Path()
      ..moveTo(w * 0.67, p)
      ..lineTo(w * 0.67, h * 0.33)
      ..lineTo(w - p, h * 0.33);
    canvas.drawPath(pathTopRight, paint);

    final pathBottomLeft = Path()
      ..moveTo(p, h * 0.67)
      ..lineTo(w * 0.33, h * 0.67)
      ..lineTo(w * 0.33, h - p);
    canvas.drawPath(pathBottomLeft, paint);
  }

  @override
  bool shouldRepaint(covariant _ExpandDetailPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}

class CommentBubbleIcon extends StatelessWidget {
  const CommentBubbleIcon({
    super.key,
    this.size = 18,
    required this.color,
    this.showBadgeGap = false,
    this.strokeWidth = 1.6,
  });

  final double size;
  final Color color;
  final bool showBadgeGap;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _CommentBubblePainter(
        color: color,
        strokeWidth: strokeWidth,
        showBadgeGap: showBadgeGap,
      ),
    );
  }
}

class _CommentBubblePainter extends CustomPainter {
  const _CommentBubblePainter({
    required this.color,
    required this.strokeWidth,
    required this.showBadgeGap,
  });

  final Color color;
  final double strokeWidth;
  final bool showBadgeGap;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final s = size.width;
    final p = strokeWidth / 2;
    final r = s * 0.28;

    final bubbleBottom = s - s * 0.16;

    final hasGap = showBadgeGap;

    final bubble = Path()
      ..moveTo(hasGap ? s * 0.52 : s - p - r, p)
      ..lineTo(p + r, p)
      ..arcTo(Rect.fromLTWH(p, p, r * 2, r * 2), -pi / 2, -pi / 2, false)
      ..lineTo(p, bubbleBottom - r)
      ..arcTo(
        Rect.fromLTWH(p, bubbleBottom - r * 2, r * 2, r * 2),
        pi,
        -pi / 2,
        false,
      )
      ..lineTo(s * 0.47, bubbleBottom)
      ..lineTo(s * 0.37, s - p)
      ..lineTo(s * 0.30, bubbleBottom)
      ..lineTo(s - p - r, bubbleBottom)
      ..arcTo(
        Rect.fromLTWH(s - p - r * 2, bubbleBottom - r * 2, r * 2, r * 2),
        pi / 2,
        -pi / 2,
        false,
      )
      ..lineTo(s - p, hasGap ? s * 0.40 : p + r);
    if (!hasGap) {
      bubble.arcTo(
        Rect.fromLTWH(s - p - r * 2, p, r * 2, r * 2),
        0,
        -pi / 2,
        false,
      );
    }
    canvas.drawPath(bubble, stroke);

    final dot = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final dotRadius = s * 0.052;
    canvas.drawCircle(Offset(s * 0.40, s * 0.52), dotRadius, dot);
    canvas.drawCircle(Offset(s * 0.60, s * 0.52), dotRadius, dot);
  }

  @override
  bool shouldRepaint(covariant _CommentBubblePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.showBadgeGap != showBadgeGap;
}
