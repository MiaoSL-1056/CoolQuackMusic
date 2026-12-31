library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../controllers/player_logic.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import '../widgets/desktop_anchored_menu.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

Future<void> showLyricOffsetSheet(
  BuildContext context, {
  required PlayerController player,
  Song? song,
}) {
  if (isDesktopFormFactor) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Theme.of(dialogContext).colorScheme.surface,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: _LyricOffsetSheet(
              player: player,
              song: song,
              inDialog: true,
            ),
          ),
        );
      },
    );
  }
  return showCoolBottomSheet<void>(
    context: context,
    showDragHandle: true,

    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    shape: const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) =>
        _LyricOffsetSheet(player: player, song: song, inDialog: false),
  );
}

Future<void> showLyricOffsetMenu(
  BuildContext context, {
  required PlayerController player,
  required Offset anchor,
}) {
  return showDesktopAnchoredMenu<void>(
    context: context,
    anchor: anchor,
    builder: (_) => DesktopPopupMenuPanel(
      title: '歌词进度',
      width: 264,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: LyricOffsetControl(player: player, compact: true),
        ),
      ],
    ),
  );
}

class LyricOffsetControl extends StatelessWidget {
  const LyricOffsetControl({
    super.key,
    required this.player,
    this.compact = false,
  });

  final PlayerController player;

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final offset = player.lyricOffset;
        final hasOffset = offset != Duration.zero;

        final buttonSize = compact ? 52.0 : 48.0;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Visibility(
              visible: hasOffset,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Padding(
                padding: EdgeInsets.only(bottom: compact ? 10 : 14),
                child: Text(
                  '${PlayerLyricOffsetLogic.formatSigned(offset)}  已为本首歌记忆',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: compact ? 12 : 13.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.center,

              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: compact ? 240 : double.infinity,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
                  child: Row(
                    mainAxisAlignment: compact
                        ? MainAxisAlignment.spaceEvenly
                        : MainAxisAlignment.spaceBetween,
                    children: [
                      _SquareActionButton(
                        icon: Icons.remove_rounded,
                        label: '0.5 秒',
                        tooltip: '歌词延后 0.5 秒',
                        size: buttonSize,
                        compact: compact,
                        repeatable: true,
                        onPressed: () => unawaited(
                          player.adjustLyricOffset(-kLyricOffsetStep),
                        ),
                      ),
                      _SquareActionButton(
                        icon: Icons.restart_alt_rounded,
                        label: '重置',
                        tooltip: '恢复原始进度',
                        size: buttonSize,
                        compact: compact,
                        enabled: hasOffset,
                        onPressed: () => unawaited(player.resetLyricOffset()),
                      ),
                      _SquareActionButton(
                        icon: Icons.add_rounded,
                        label: '0.5 秒',
                        tooltip: '歌词提前 0.5 秒',
                        size: buttonSize,
                        compact: compact,
                        repeatable: true,
                        onPressed: () => unawaited(
                          player.adjustLyricOffset(kLyricOffsetStep),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SquareActionButton extends StatefulWidget {
  const _SquareActionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.size,
    required this.compact,
    required this.onPressed,
    this.enabled = true,
    this.repeatable = false,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final double size;
  final bool compact;
  final bool enabled;
  final bool repeatable;
  final VoidCallback onPressed;

  @override
  State<_SquareActionButton> createState() => _SquareActionButtonState();
}

class _SquareActionButtonState extends State<_SquareActionButton> {
  static const _repeatInterval = Duration(milliseconds: 130);

  Timer? _repeat;
  bool _pressed = false;
  bool _hovering = false;

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  void _cancelRepeat() {
    _repeat?.cancel();
    _repeat = null;
  }

  void _startRepeat() {
    _cancelRepeat();
    _repeat = Timer.periodic(_repeatInterval, (_) => widget.onPressed());
  }

  void _endPress() {
    _cancelRepeat();
    if (_pressed) {
      setState(() => _pressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final Color background = isDark
        ? colorScheme.surfaceContainerHigh
        : colorScheme.surface;
    final Color cardBorder = isDark
        ? Colors.white.withValues(alpha: .07)
        : Colors.transparent;
    final shadow = [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? .35 : .10),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ];

    final Color fill;
    final Color iconColor;
    if (!widget.enabled) {
      fill = background;
      iconColor = colorScheme.onSurface;
    } else if (_pressed) {
      fill = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: .18),
        background,
      );
      iconColor = colorScheme.primary;
    } else if (_hovering) {
      fill = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: .07),
        background,
      );
      iconColor = colorScheme.onSurface;
    } else {
      fill = background;
      iconColor = colorScheme.onSurface;
    }

    final radius = widget.size * (widget.compact ? .28 : .26);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: widget.enabled ? 1 : .38,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: widget.tooltip,
            child: MouseRegion(
              cursor: widget.enabled
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              onEnter: (_) {
                if (widget.enabled) setState(() => _hovering = true);
              },
              onExit: (_) {
                if (_hovering) setState(() => _hovering = false);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: widget.enabled
                    ? (_) => setState(() => _pressed = true)
                    : null,
                onTapUp: widget.enabled
                    ? (_) => setState(() => _pressed = false)
                    : null,
                onTapCancel: widget.enabled
                    ? () => setState(() => _pressed = false)
                    : null,
                onTap: widget.enabled ? widget.onPressed : null,
                onLongPressStart: widget.enabled && widget.repeatable
                    ? (_) {
                        widget.onPressed();
                        _startRepeat();
                      }
                    : null,
                onLongPressEnd: widget.enabled && widget.repeatable
                    ? (_) => _endPress()
                    : null,
                onLongPressCancel: widget.enabled && widget.repeatable
                    ? _endPress
                    : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: widget.size,
                  height: widget.size,
                  decoration: CqSquircleDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(radius),
                    border: Border.all(color: cardBorder),
                    boxShadow: shadow,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    widget.icon,
                    size: widget.compact ? 22 : 21,
                    color: iconColor,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: widget.compact ? 6 : 8),

          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              widget.label,
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontSize: widget.compact ? 11 : 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricOffsetSheet extends StatelessWidget {
  const _LyricOffsetSheet({
    required this.player,
    required this.inDialog,
    this.song,
  });

  final PlayerController player;
  final bool inDialog;
  final Song? song;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final content = AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final target = player.currentSong ?? song;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '调整歌词进度',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              target == null || target.artist.isEmpty
                  ? '校准结果按歌曲单独记忆'
                  : '${target.artist}  ${target.title}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 20),
            LyricOffsetControl(player: player),
          ],
        );
      },
    );

    if (inDialog) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: SingleChildScrollView(child: content),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: SingleChildScrollView(child: content),
      ),
    );
  }
}
