import 'package:flutter/material.dart';

import '../design_tokens.dart';
import 'now_playing_badge.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

const Duration kCoverPlayOverlayDuration = Duration(milliseconds: 150);

class CoverPlayOverlay extends StatefulWidget {
  const CoverPlayOverlay({
    super.key,
    required this.cover,
    required this.onPlay,
    this.enabled = true,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onPause,
    this.onResume,
    this.borderRadius = AppRadius.lg,
    this.tooltip = '播放',
    this.alignment = Alignment.center,
    this.isHovered,
    this.buttonSize,
    this.iconSize = 26,
    this.buttonColor,
    this.iconColor,
    this.margin,
    this.darkenOnHover = true,
  });

  final Widget cover;

  final VoidCallback onPlay;

  final bool enabled;

  final bool isCurrent;

  final bool isPlaying;

  final VoidCallback? onPause;

  final VoidCallback? onResume;

  final double borderRadius;

  final String? tooltip;

  final AlignmentGeometry alignment;

  final bool? isHovered;

  final double? buttonSize;

  final double iconSize;

  final Color? buttonColor;

  final Color? iconColor;

  final EdgeInsetsGeometry? margin;

  final bool darkenOnHover;

  @override
  State<CoverPlayOverlay> createState() => _CoverPlayOverlayState();
}

class _CoverPlayOverlayState extends State<CoverPlayOverlay> {
  bool _internalHovered = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.cover;
    }
    final colorScheme = Theme.of(context).colorScheme;
    final shown = widget.isHovered ?? _internalHovered;

    final isPlayingNow = widget.isCurrent && widget.isPlaying;
    final isPausedNow = widget.isCurrent && !widget.isPlaying;

    final btnColor = widget.buttonColor ?? colorScheme.primary;
    final icnColor = widget.iconColor ?? colorScheme.onPrimary;
    final effectiveButtonSize = widget.buttonSize;

    final Widget centerControl;

    if (isPlayingNow) {
      final badgeSize = effectiveButtonSize != null
          ? (effectiveButtonSize * 0.6).clamp(14.0, 20.0)
          : 16.0;

      final badgeWidget = NowPlayingBadge(
        active: true,
        playing: true,
        color: Colors.white,
        size: badgeSize,
        barCount: 4,
      );

      final badgeButton = Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          mouseCursor: SystemMouseCursors.click,
          onTap: widget.onPause ?? widget.onPlay,
          child: effectiveButtonSize != null
              ? SizedBox.square(
                  dimension: effectiveButtonSize,
                  child: Center(child: badgeWidget),
                )
              : Padding(padding: const EdgeInsets.all(8), child: badgeWidget),
        ),
      );

      centerControl = Tooltip(message: '暂停', child: badgeButton);
    } else {
      final playIcon = Icon(
        Icons.play_arrow_rounded,
        color: icnColor,
        size: widget.iconSize,
      );

      final playButton = Material(
        color: btnColor,
        shape: const CircleBorder(),
        elevation: 2,
        child: InkWell(
          customBorder: const CircleBorder(),

          mouseCursor: SystemMouseCursors.click,
          onTap: isPausedNow
              ? (widget.onResume ?? widget.onPlay)
              : widget.onPlay,
          child: effectiveButtonSize != null
              ? SizedBox.square(
                  dimension: effectiveButtonSize,
                  child: Center(child: playIcon),
                )
              : Padding(padding: const EdgeInsets.all(8), child: playIcon),
        ),
      );

      final standardTooltip = isPausedNow ? '继续播放' : widget.tooltip;
      centerControl = standardTooltip == null
          ? playButton
          : Tooltip(message: standardTooltip, child: playButton);
    }

    final positionedControl = Align(
      alignment: widget.alignment,
      child: Padding(
        padding:
            widget.margin ??
            (widget.alignment == Alignment.bottomRight
                ? const EdgeInsets.all(8)
                : EdgeInsets.zero),
        child: IgnorePointer(
          ignoring: isPlayingNow ? false : !shown,
          child: AnimatedOpacity(
            opacity: (isPlayingNow || shown) ? 1 : 0,
            duration: kCoverPlayOverlayDuration,
            child: AnimatedScale(
              scale: (isPlayingNow || shown) ? 1 : 0.7,
              duration: kCoverPlayOverlayDuration,
              curve: Curves.easeOutCubic,
              child: centerControl,
            ),
          ),
        ),
      ),
    );

    final showMask = (widget.darkenOnHover && shown) || isPlayingNow;

    return MouseRegion(
      onEnter: (_) => setState(() => _internalHovered = true),
      onExit: (_) => setState(() => _internalHovered = false),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final Widget base =
              constraints.maxWidth.isFinite && constraints.maxHeight.isFinite
              ? SizedBox.expand(child: widget.cover)
              : widget.cover;
          return Stack(
            fit: StackFit.loose,
            children: [
              base,

              if (showMask)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CqClipRRect(
                      borderRadius: BorderRadius.circular(widget.borderRadius),
                      child: const ColoredBox(color: Colors.black38),
                    ),
                  ),
                ),

              Positioned.fill(child: positionedControl),
            ],
          );
        },
      ),
    );
  }
}
