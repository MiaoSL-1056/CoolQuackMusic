import 'package:flutter/material.dart';

import '../../core/utils/app_haptics.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import 'player_comment_button.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class LyricTogglePill extends StatelessWidget {
  const LyricTogglePill({
    super.key,
    required this.label,
    required this.isOn,
    required this.onToggle,
    this.tooltip,
  });

  final String label;
  final bool isOn;
  final VoidCallback onToggle;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = isOn
        ? Colors.white
        : Colors.white.withValues(alpha: 0.38);
    final borderColor = isOn
        ? Colors.white.withValues(alpha: 0.70)
        : Colors.white.withValues(alpha: 0.22);

    final content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onToggle,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Container(
            width: 34,
            height: 30,
            decoration: CqSquircleDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor, width: 1.2),
              color: isOn
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent,
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: effectiveColor,
                height: 1,
              ),
            ),
          ),
          Positioned(
            right: -4,
            top: -5,
            child: Text(
              isOn ? 'on' : 'off',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                color: effectiveColor,
                height: 1,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: content);
    }
    return content;
  }
}

class _LyricSettingsPill extends StatelessWidget {
  const _LyricSettingsPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '调节歌词字号',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 34,
          height: 30,
          decoration: CqSquircleDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.40),
              width: 1.2,
            ),
            color: Colors.transparent,
          ),
          alignment: Alignment.center,
          child: Text(
            '词',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.white.withValues(alpha: 0.85),
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricRoundPlayPauseButton extends StatelessWidget {
  const _LyricRoundPlayPauseButton({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final isPlaying = player.isPlaying;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('lyric_round_play_pause_button'),
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              AppHaptics.lightImpact(HapticCategory.transport);
              player.togglePlay();
            },
            child: Container(
              width: 40,
              height: 40,
              decoration: CqSquircleDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Center(
                child: Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 24,
                  color: Colors.black,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LyricSkipButton extends StatelessWidget {
  const _LyricSkipButton.previous({
    required this.onPressed,
    this.buttonSize = 40,
    this.iconSize = 26,
  }) : tooltip = '上一首',
       icon = Icons.skip_previous_rounded,
       super(key: const ValueKey('lyric_previous_button'));

  const _LyricSkipButton.next({
    required this.onPressed,
    this.buttonSize = 40,
    this.iconSize = 26,
  }) : tooltip = '下一首',
       icon = Icons.skip_next_rounded,
       super(key: const ValueKey('lyric_next_button'));

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final double buttonSize;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: buttonSize,
      child: Tooltip(
        message: tooltip,
        child: IconButton(
          padding: EdgeInsets.zero,
          iconSize: iconSize,
          color: Colors.white.withValues(alpha: 0.85),
          onPressed: onPressed,
          icon: Icon(icon),
        ),
      ),
    );
  }
}

class LyricBottomBar extends StatelessWidget {
  const LyricBottomBar({
    super.key,
    required this.player,
    required this.song,
    required this.showTranslation,
    required this.showRomanization,
    required this.hasTranslation,
    required this.hasRomanization,
    required this.lyricScale,
    required this.onToggleTranslation,
    required this.onToggleRomanization,
    required this.onLyricScaleChanged,
    this.showSkipButtons = false,
    this.onOpenComment,
  });

  final PlayerController player;
  final Song song;
  final bool showTranslation;
  final bool showRomanization;
  final bool hasTranslation;
  final bool hasRomanization;
  final double lyricScale;
  final bool showSkipButtons;
  final ValueChanged<bool> onToggleTranslation;
  final ValueChanged<bool> onToggleRomanization;
  final ValueChanged<double> onLyricScaleChanged;
  final ValueChanged<String>? onOpenComment;

  void _showFontSizeSheet(BuildContext context) {
    AppHaptics.lightImpact(HapticCategory.control);
    showCoolBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _LyricFontSizeSheet(
        initialScale: lyricScale,
        onChanged: onLyricScaleChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final pillGap = !showSkipButtons
            ? 14.0
            : (width < 340 ? 8.0 : (width < 380 ? 10.0 : 14.0));
        final skipGap = width < 340 ? 6.0 : (width < 380 ? 8.0 : 12.0);
        final skipSize = width < 340 ? 32.0 : (width < 380 ? 36.0 : 40.0);
        final skipIcon = width < 340 ? 20.0 : (width < 380 ? 22.0 : 26.0);
        final hPadding = !showSkipButtons ? 16.0 : (width < 340 ? 12.0 : 16.0);

        final rightCluster = Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _LyricSettingsPill(onTap: () => _showFontSizeSheet(context)),
            SizedBox(width: pillGap),

            if (hasTranslation) ...[
              LyricTogglePill(
                label: '译',
                isOn: showTranslation,
                tooltip: '翻译 (${showTranslation ? '已开启' : '已关闭'})',
                onToggle: () {
                  AppHaptics.lightImpact(HapticCategory.control);
                  onToggleTranslation(!showTranslation);
                },
              ),
              SizedBox(width: pillGap),
            ],

            if (hasRomanization) ...[
              LyricTogglePill(
                label: '音',
                isOn: showRomanization,
                tooltip: '拼音/音译 (${showRomanization ? '已开启' : '已关闭'})',
                onToggle: () {
                  AppHaptics.lightImpact(HapticCategory.control);
                  onToggleRomanization(!showRomanization);
                },
              ),
              SizedBox(width: pillGap),
            ],

            if (showSkipButtons) ...[
              _LyricSkipButton.previous(
                onPressed: player.previous,
                buttonSize: skipSize,
                iconSize: skipIcon,
              ),
              SizedBox(width: skipGap),
            ],
            _LyricRoundPlayPauseButton(player: player),
            if (showSkipButtons) ...[
              SizedBox(width: skipGap),
              _LyricSkipButton.next(
                onPressed: player.next,
                buttonSize: skipSize,
                iconSize: skipIcon,
              ),
            ],
          ],
        );

        return Padding(
          padding: EdgeInsets.symmetric(horizontal: hPadding, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              PlayerCommentButton(
                player: player,
                song: song,
                iconSize: 22.0,
                iconColor: Colors.white.withValues(alpha: 0.85),
                onOpenComment: onOpenComment,
              ),

              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: rightCluster,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LyricFontSizeSheet extends StatefulWidget {
  const _LyricFontSizeSheet({
    required this.initialScale,
    required this.onChanged,
  });

  final double initialScale;
  final ValueChanged<double> onChanged;

  @override
  State<_LyricFontSizeSheet> createState() => _LyricFontSizeSheetState();
}

class _LyricFontSizeSheetState extends State<_LyricFontSizeSheet> {
  late double _scale;

  @override
  void initState() {
    super.initState();
    _scale = widget.initialScale;
  }

  void _update(double newScale) {
    final clamped = newScale.clamp(0.7, 1.5);
    setState(() => _scale = clamped);
    widget.onChanged(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final isCool = ThemeController.instance.isCoolQuack;

    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(16),
        decoration: isCool
            ? null
            : CqSquircleDecoration(
                color: const Color(0xFF1E1E24).withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.4),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.format_size_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '歌词字体大小',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () {
                        AppHaptics.lightImpact(HapticCategory.control);
                        _update(1.0);
                      },
                      child: Text(
                        '恢复默认',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    IconButton(
                      tooltip: '缩小字号',
                      icon: const Icon(
                        Icons.remove_rounded,
                        color: Colors.white,
                      ),
                      onPressed: _scale > 0.7
                          ? () {
                              AppHaptics.lightImpact(HapticCategory.control);
                              _update(_scale - 0.1);
                            }
                          : null,
                    ),
                    Expanded(
                      child: Slider(
                        value: _scale,
                        min: 0.7,
                        max: 1.5,
                        divisions: 8,

                        activeColor: Colors.white,
                        inactiveColor: Colors.white.withValues(alpha: 0.24),
                        onChanged: (val) => _update(val),
                        onChangeEnd: (val) {
                          AppHaptics.selectionClick(HapticCategory.slider);
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: '放大字号',
                      icon: const Icon(Icons.add_rounded, color: Colors.white),
                      onPressed: _scale < 1.5
                          ? () {
                              AppHaptics.lightImpact(HapticCategory.control);
                              _update(_scale + 0.1);
                            }
                          : null,
                    ),
                  ],
                ),
                Text(
                  '${(_scale * 100).round()}%',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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
