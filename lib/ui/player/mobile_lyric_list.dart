import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import 'lyric_line_motion.dart';
import 'lyric_views.dart';

class MobileLyricList extends StatefulWidget {
  const MobileLyricList({
    super.key,
    required this.player,
    required this.songHash,
    required this.lyrics,
    required this.activeIndex,
    required this.showTranslation,
    required this.showRomanization,
    required this.lyricScale,
    required this.isPageVisible,
    this.motionStyle = LyricMotionStyle.standard,
    this.appearance = LyricAppearance.defaults,
    this.onLongPressLine,
  });

  final PlayerController player;
  final String songHash;
  final List<LyricLine> lyrics;
  final int activeIndex;
  final bool showTranslation;
  final bool showRomanization;
  final double lyricScale;
  final bool isPageVisible;

  final LyricMotionStyle motionStyle;

  final LyricAppearance appearance;

  final VoidCallback? onLongPressLine;

  @override
  State<MobileLyricList> createState() => _MobileLyricListState();
}

class _MobileLyricListState extends State<MobileLyricList>
    with SingleTickerProviderStateMixin {
  static const _resumeDelay = Duration(milliseconds: 3500);

  double get _focusFraction =>
      widget.motionStyle == LyricMotionStyle.depth ? 0.43 : 0.38;

  Duration get _scrollDuration => widget.motionStyle == LyricMotionStyle.depth
      ? const Duration(milliseconds: 480)
      : const Duration(milliseconds: 280);

  Curve get _scrollCurve => widget.motionStyle == LyricMotionStyle.depth
      ? const Cubic(0.16, 1.0, 0.3, 1.0)
      : Curves.easeOutCubic;

  late final ScrollController _scrollController;
  final _rowKeys = <int, GlobalKey>{};
  Timer? _resumeTimer;
  var _userHolding = false;
  late int _activeLyricIndex;

  int? _seekLockIndex;
  DateTime? _seekLockUntil;
  int? _focusedIndex;
  Duration _smoothPosition = Duration.zero;
  late final Ticker _ticker;

  int _revealToken = 0;

  @override
  void initState() {
    super.initState();
    _activeLyricIndex = widget.lyrics.isEmpty
        ? -1
        : (widget.activeIndex >= 0
              ? widget.activeIndex
              : widget.player.activeLyricIndex);
    _smoothPosition = widget.player.lyricPosition;

    final initialOffset = _estimateOffsetForIndex(_activeLyricIndex);
    _scrollController = ScrollController(initialScrollOffset: initialOffset);

    widget.player.positionListenable.addListener(_onPositionListenableChanged);

    widget.player.addListener(_onPlayerNotified);

    _ticker = createTicker(_onTick);
    _syncTicker();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.isPageVisible) _scrollToActive(animate: false);
    });
  }

  void _syncTicker() {
    final shouldTick =
        widget.isPageVisible &&
        widget.player.isPlaying &&
        widget.lyrics.isNotEmpty &&
        !widget.player.isScrubbing;
    if (shouldTick && !_ticker.isActive) {
      _ticker.start();
    } else if (!shouldTick && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted || widget.player.isScrubbing) return;
    final pos = widget.player.lyricPosition;
    final newIndex = widget.player.activeLyricIndex;

    var needSetState = false;
    if ((_smoothPosition.inMilliseconds - pos.inMilliseconds).abs() > 20) {
      _smoothPosition = pos;
      needSetState = true;
    }

    final locked =
        _seekLockUntil != null && DateTime.now().isBefore(_seekLockUntil!);
    if (locked && newIndex != _seekLockIndex) {
      if (needSetState) setState(() {});
      return;
    }
    if (locked && newIndex == _seekLockIndex) {
      _seekLockUntil = null;
      _seekLockIndex = null;
    }

    if (newIndex != _activeLyricIndex) {
      _activeLyricIndex = newIndex;
      needSetState = true;
      if (!_userHolding) {
        _scrollToActive(animate: true);
      }
    }

    if (needSetState) {
      setState(() {});
    }
  }

  void _onPositionListenableChanged() {
    if (!mounted) return;
    final newIndex = widget.player.activeLyricIndex;
    final pos = widget.player.lyricPosition;

    if (newIndex != _activeLyricIndex || _smoothPosition != pos) {
      setState(() {
        _activeLyricIndex = newIndex;
        _smoothPosition = pos;
      });
      if (!_userHolding && !_ticker.isActive) {
        _scrollToActive(animate: true);
      }
    }
  }

  void _onPlayerNotified() {
    if (!mounted) return;
    final pos = widget.player.lyricPosition;
    if (pos != _smoothPosition) {
      setState(() => _smoothPosition = pos);
    }
  }

  @override
  void didUpdateWidget(covariant MobileLyricList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.positionListenable.removeListener(
        _onPositionListenableChanged,
      );
      widget.player.positionListenable.addListener(
        _onPositionListenableChanged,
      );
      oldWidget.player.removeListener(_onPlayerNotified);
      widget.player.addListener(_onPlayerNotified);
    }
    if (oldWidget.motionStyle != widget.motionStyle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_userHolding) _scrollToActive(animate: false);
      });
    }
    if (oldWidget.songHash != widget.songHash) {
      _rowKeys.clear();
      _resumeTimer?.cancel();
      _userHolding = false;
      _focusedIndex = null;
      _activeLyricIndex = widget.lyrics.isEmpty
          ? -1
          : (widget.activeIndex >= 0
                ? widget.activeIndex
                : widget.player.activeLyricIndex);
      _smoothPosition = widget.player.lyricPosition;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToActive(animate: false);
      });
      _syncTicker();
      return;
    }
    if (oldWidget.lyrics.length != widget.lyrics.length) {
      _activeLyricIndex = widget.lyrics.isEmpty
          ? -1
          : (widget.activeIndex >= 0
                ? widget.activeIndex
                : widget.player.activeLyricIndex);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_userHolding) _scrollToActive(animate: false);
      });
    } else if (widget.activeIndex != _activeLyricIndex) {
      _activeLyricIndex = widget.activeIndex;
      if (!_userHolding) {
        _scrollToActive(animate: true);
      }
    }
    if (!oldWidget.isPageVisible && widget.isPageVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_userHolding) _scrollToActive(animate: false);
      });
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    widget.player.positionListenable.removeListener(
      _onPositionListenableChanged,
    );
    widget.player.removeListener(_onPlayerNotified);
    _resumeTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  double _estimateOffsetForIndex(int index) {
    if (index <= 0 || widget.lyrics.isEmpty) return 0.0;
    final clamped = index.clamp(0, widget.lyrics.length - 1);
    final hasSecondary = widget.showTranslation || widget.showRomanization;
    final rowHeight = (hasSecondary ? 68.0 : 46.0) * widget.lyricScale;
    return clamped * rowHeight;
  }

  RenderBox? _rowBox(int index) {
    final ctx = _rowKeys[index]?.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    final box = ctx.findRenderObject();
    return (box is RenderBox && box.hasSize) ? box : null;
  }

  int _directionToIndex(int target) {
    final viewportBox = context.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.hasSize) return 0;
    int? minAlive;
    int? maxAlive;
    for (final entry in _rowKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null || !ctx.mounted) continue;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
      final bottom = top + box.size.height;
      if (bottom < -100 || top > viewportBox.size.height + 100) continue;
      minAlive = (minAlive == null) ? entry.key : math.min(minAlive, entry.key);
      maxAlive = (maxAlive == null) ? entry.key : math.max(maxAlive, entry.key);
    }
    if (minAlive == null || maxAlive == null) return 0;
    if (target > maxAlive) return 1;
    if (target < minAlive) return -1;
    return 0;
  }

  void _alignRowToFocus(RenderBox rowBox, {required bool animate}) {
    final viewportBox = context.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.hasSize) return;
    final rowCenter = rowBox.localToGlobal(
      rowBox.size.center(Offset.zero),
      ancestor: viewportBox,
    );
    final targetY = viewportBox.size.height * _focusFraction;
    final position = _scrollController.position;
    final target = (position.pixels + rowCenter.dy - targetY).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 0.5) return;
    if (animate) {
      position.animateTo(
        target,
        duration: _scrollDuration,
        curve: _scrollCurve,
      );
    } else {
      position.jumpTo(target);
    }
  }

  void _scrollToActive({required bool animate}) {
    if (!mounted ||
        !widget.isPageVisible ||
        _activeLyricIndex < 0 ||
        widget.lyrics.isEmpty ||
        !_scrollController.hasClients) {
      return;
    }
    final token = ++_revealToken;
    _revealPass(token, animate: animate, passesLeft: 16);
  }

  void _revealPass(
    int token, {
    required bool animate,
    required int passesLeft,
  }) {
    if (token != _revealToken || !mounted || !widget.isPageVisible) return;
    if (_userHolding || !_scrollController.hasClients) return;

    final index = _activeLyricIndex.clamp(0, widget.lyrics.length - 1);
    final box = _rowBox(index);
    if (box != null) {
      _alignRowToFocus(box, animate: animate);
      return;
    }
    if (passesLeft <= 0) return;

    final direction = _directionToIndex(index);
    if (direction == 0) return;
    final position = _scrollController.position;
    final step = math.max(position.viewportDimension, 200) * 1.2;
    position.jumpTo(
      (position.pixels + direction * step).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealPass(token, animate: animate, passesLeft: passesLeft - 1);
    });
  }

  void _updateFocusedIndex(double viewportHeight) {
    if (widget.lyrics.isEmpty) return;
    final targetY = viewportHeight * _focusFraction;
    int bestIndex = _activeLyricIndex.clamp(0, widget.lyrics.length - 1);
    double minDiff = double.infinity;

    final stackRender = context.findRenderObject() as RenderBox?;
    if (stackRender == null || !stackRender.hasSize) return;

    for (final entry in _rowKeys.entries) {
      final key = entry.value;
      final ctx = key.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final localCenter = box.localToGlobal(
        Offset(0, box.size.height / 2),
        ancestor: stackRender,
      );
      final diff = (localCenter.dy - targetY).abs();
      if (diff < minDiff) {
        minDiff = diff;
        bestIndex = entry.key;
      }
    }

    if (_focusedIndex != bestIndex) {
      setState(() {
        _focusedIndex = bestIndex;
      });
    }
  }

  void _startUserHolding(double viewportHeight) {
    _resumeTimer?.cancel();
    if (!_userHolding) {
      _userHolding = true;
      _focusedIndex ??= _activeLyricIndex;
      setState(() {});
    }
    _updateFocusedIndex(viewportHeight);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _userHolding) {
        _updateFocusedIndex(viewportHeight);
      }
    });
    _resumeTimer = Timer(_resumeDelay, () {
      if (!mounted) return;
      _resumeNow();
    });
  }

  void _onUserScroll(double viewportHeight) {
    if (!_userHolding) {
      _startUserHolding(viewportHeight);
      return;
    }
    _resumeTimer?.cancel();
    _updateFocusedIndex(viewportHeight);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _userHolding) {
        _updateFocusedIndex(viewportHeight);
      }
    });
    _resumeTimer = Timer(_resumeDelay, () {
      if (!mounted) return;
      _resumeNow();
    });
  }

  void _resumeNow() {
    _resumeTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _userHolding = false;
      _focusedIndex = null;
    });
    _scrollToActive(animate: true);
  }

  bool _handleScrollNotification(
    ScrollNotification notification,
    double viewportHeight,
  ) {
    if (notification is ScrollStartNotification) {
      if (notification.dragDetails != null) {
        _startUserHolding(viewportHeight);
      }
      return false;
    }
    if (notification is ScrollUpdateNotification ||
        notification is ScrollEndNotification) {
      if (_userHolding) {
        _onUserScroll(viewportHeight);
      }
      return false;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportHeight = constraints.maxHeight;
        final targetY = viewportHeight * _focusFraction;

        final content = Stack(
          children: [
            Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _startUserHolding(viewportHeight),
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) =>
                    _handleScrollNotification(notification, viewportHeight),
                child: ListView.builder(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    targetY > 0 ? targetY : 120,
                    20,
                    viewportHeight * 0.48,
                  ),
                  itemCount: widget.lyrics.length,
                  itemBuilder: (context, index) {
                    final line = widget.lyrics[index];
                    final isPlaying = index == _activeLyricIndex;
                    final isFocused = _userHolding && index == _focusedIndex;
                    final key = _rowKeys.putIfAbsent(index, GlobalKey.new);

                    final showTrans =
                        widget.showTranslation &&
                        line.translation != null &&
                        line.translation!.isNotEmpty;
                    final showRom =
                        widget.showRomanization &&
                        line.romanization != null &&
                        line.romanization!.isNotEmpty;

                    final double fontSize =
                        (isPlaying ? 26.0 : 20.0) * widget.lyricScale;

                    final appearance = widget.appearance;
                    final fontWeight = isPlaying
                        ? appearance.fontWeight.active
                        : appearance.fontWeight.inactive;

                    final Color mainColor;
                    if (isPlaying) {
                      mainColor = Colors.white;
                    } else if (isFocused) {
                      mainColor = Colors.white.withValues(alpha: 0.85);
                    } else {
                      mainColor = Colors.white.withValues(alpha: 0.35);
                    }

                    final mainTextStyle = Theme.of(context)
                        .textTheme
                        .headlineMedium!
                        .copyWith(
                          color: mainColor,
                          fontSize: fontSize,
                          height: 1.28,
                          fontWeight: fontWeight,
                        );

                    Widget mainWidget;

                    if (isPlaying && line.words.isNotEmpty) {
                      mainWidget = LyricText(
                        line: line,
                        active: true,
                        position: _smoothPosition,
                        styleOverride: mainTextStyle,
                        textAlign: appearance.alignment.textAlign,
                      );
                    } else {
                      mainWidget = AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: mainTextStyle,
                        child: Text(
                          line.text,
                          textAlign: appearance.alignment.textAlign,
                        ),
                      );
                    }

                    final Color transColor;
                    if (isPlaying) {
                      transColor = Colors.white.withValues(alpha: 0.85);
                    } else if (isFocused) {
                      transColor = Colors.white.withValues(alpha: 0.70);
                    } else {
                      transColor = Colors.white.withValues(alpha: 0.28);
                    }

                    final Color romColor;
                    if (isPlaying) {
                      romColor = Colors.white.withValues(alpha: 0.80);
                    } else if (isFocused) {
                      romColor = Colors.white.withValues(alpha: 0.65);
                    } else {
                      romColor = Colors.white.withValues(alpha: 0.25);
                    }

                    return GestureDetector(
                      key: key,
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _seekLockIndex = index;
                        _seekLockUntil = DateTime.now().add(
                          const Duration(milliseconds: 600),
                        );
                        widget.player.seekToAndPlay(line.time);
                        setState(() {
                          _activeLyricIndex = index;
                          _smoothPosition = line.time;
                        });
                        _scrollToActive(animate: false);
                        _resumeNow();
                      },

                      onLongPress: widget.onLongPressLine,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 8.5 * appearance.lineSpacing.factor,
                        ),
                        child: LyricLineMotion(
                          style: widget.motionStyle,

                          distance: isFocused
                              ? 0
                              : (index - _activeLyricIndex).abs(),
                          child: Column(
                            crossAxisAlignment:
                                appearance.alignment.crossAxisAlignment,
                            children: [
                              mainWidget,
                              if (showTrans) ...[
                                const SizedBox(height: 4),
                                Text(
                                  line.translation!,
                                  textAlign: appearance.alignment.textAlign,
                                  style: TextStyle(
                                    color: transColor,
                                    fontSize: 14.5 * widget.lyricScale,
                                    height: 1.26,
                                    fontWeight: appearance.fontWeight.inactive,
                                  ),
                                ),
                              ],
                              if (showRom) ...[
                                const SizedBox(height: 3),
                                Text(
                                  line.romanization!,
                                  textAlign: appearance.alignment.textAlign,
                                  style: TextStyle(
                                    color: romColor,
                                    fontSize: 13.5 * widget.lyricScale,
                                    height: 1.24,
                                    fontWeight: appearance.fontWeight.inactive,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );

        if (viewportHeight <= 0) return content;
        final fadeFraction =
            (math.min(40.0, viewportHeight * 0.18) / viewportHeight)
                .clamp(0.0, 0.45)
                .toDouble();
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.0),
              Colors.white,
              Colors.white,
              Colors.white.withValues(alpha: 0.0),
            ],
            stops: [0.0, fadeFraction, 1.0 - fadeFraction, 1.0],
          ).createShader(bounds),
          child: content,
        );
      },
    );
  }
}
