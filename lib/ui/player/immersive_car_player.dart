import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../widgets/marquee_text.dart' show MarqueeText;
import 'landscape_player.dart' show LandscapeHeader, LandscapeLyricPanel;
import 'lyric_offset_sheet.dart';
import 'lyric_toggle_controller.dart';
import 'player_controls.dart';
import 'square_cover_art.dart';

class ImmersiveCarPlayerContent extends StatefulWidget {
  const ImmersiveCarPlayerContent({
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
  State<ImmersiveCarPlayerContent> createState() =>
      _ImmersiveCarPlayerContentState();
}

class _ImmersiveCarPlayerContentState extends State<ImmersiveCarPlayerContent> {
  final _toggles = LyricToggleController();

  bool _zenMode = false;

  void _toggleZen() => setState(() => _zenMode = !_zenMode);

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
    final player = widget.player;
    final lyrics = player.lyrics;
    final hasTranslation = lyrics.any((l) => l.translation?.isNotEmpty == true);
    final hasRomanization = lyrics.any(
      (l) => l.romanization?.isNotEmpty == true,
    );

    return AnimatedBuilder(
      animation: _toggles,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 350;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 14 : 22,
              compact ? 4 : 10,
              compact ? 16 : 26,
              compact ? 10 : 24,
            ),
            child: Column(
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _zenMode
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          children: [
                            LandscapeHeader(
                              player: player,
                              auth: widget.auth,
                              song: widget.song,
                              onClose: widget.onClose,
                              compact: compact,

                              showTitle: false,
                              showQualityPill: true,
                              showTranslation: _toggles.showTranslation,
                              showRomanization: _toggles.showRomanization,
                              hasTranslation: hasTranslation,
                              hasRomanization: hasRomanization,
                              onToggleTranslation: _toggles.setShowTranslation,
                              onToggleRomanization:
                                  _toggles.setShowRomanization,
                            ),
                            SizedBox(height: compact ? 4 : 10),
                          ],
                        ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, rowConstraints) {
                      final leftWidth = immersiveLeftColumnWidth(
                        availableWidth: rowConstraints.maxWidth,
                      );
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: leftWidth,
                            child: _ImmersivePlayerColumn(
                              song: widget.song,
                              player: player,
                              auth: widget.auth,
                              compact: compact,
                              zenMode: _zenMode,
                              onToggleZen: _toggleZen,
                              onQueue: widget.onQueue,
                              onSwipedNext: player.next,
                              onSwipedPrevious: player.previous,
                            ),
                          ),
                          SizedBox(width: compact ? 16 : 30),

                          Expanded(
                            child: LandscapeLyricPanel(
                              player: player,
                              songHash: widget.song.hash,
                              lyrics: lyrics,
                              compact: compact,
                              showTranslation: _toggles.showTranslation,
                              showRomanization: _toggles.showRomanization,
                              onOpenLyricOffset: _openLyricOffsetMenu,
                            ),
                          ),
                        ],
                      );
                    },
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

double immersiveLeftColumnWidth({required double availableWidth}) =>
    math.min(availableWidth * .46, 640.0);

class _ImmersivePlayerColumn extends StatelessWidget {
  const _ImmersivePlayerColumn({
    required this.song,
    required this.player,
    required this.auth,
    required this.compact,
    required this.zenMode,
    required this.onToggleZen,
    required this.onQueue,
    required this.onSwipedNext,
    required this.onSwipedPrevious,
  });

  final Song song;
  final PlayerController player;
  final AuthController auth;
  final bool compact;

  final bool zenMode;
  final VoidCallback onToggleZen;
  final VoidCallback onQueue;
  final VoidCallback onSwipedNext;
  final VoidCallback onSwipedPrevious;

  @override
  Widget build(BuildContext context) {
    final album = song.albumName?.trim();
    final subtitle = (album == null || album.isEmpty)
        ? song.artist
        : '${song.artist}  $album';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,

      onLongPress: onToggleZen,

      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0.0;
        if (velocity < -200) {
          onSwipedNext();
        } else if (velocity > 200) {
          onSwipedPrevious();
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tight = compact || constraints.maxHeight < 360;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, coverConstraints) {
                    final side = math.min(
                      math.min(
                        coverConstraints.maxWidth,
                        coverConstraints.maxHeight,
                      ),
                      600.0,
                    );
                    return Center(
                      child: AnimatedScale(
                        scale: player.isPlaying ? 1.0 : .92,
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeOutBack,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 320),
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          child: KeyedSubtree(
                            key: ValueKey('cover-${song.hash}'),
                            child: SquareCoverArt(
                              coverUrl: song.coverUrl,
                              side: side,

                              shadowAlpha: .42,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: zenMode
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(height: tight ? 8 : 18),
                          Center(
                            child: MarqueeText.text(
                              song.title,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontSize: tight ? 20 : 30,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.4,
                                  ),
                            ),
                          ),
                          SizedBox(height: tight ? 2 : 6),

                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Colors.white.withValues(alpha: .70),
                                  fontSize: tight ? 12 : 15,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          SizedBox(height: tight ? 6 : 12),
                          Progress(player: player, bright: true, compact: true),
                          SizedBox(height: tight ? 0 : 2),
                          Controls(
                            player: player,
                            bright: true,
                            onQueue: onQueue,
                            compactOverride: true,
                            denseOverride: tight,
                            likeAuth: auth,
                            likeSong: song,
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
