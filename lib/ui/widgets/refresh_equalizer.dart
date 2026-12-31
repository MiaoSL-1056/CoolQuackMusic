import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class RefreshEqualizer extends StatefulWidget {
  const RefreshEqualizer({
    super.key,
    required this.visible,
    this.color,
    this.height = 26,
    this.minVisibleDuration = const Duration(milliseconds: 600),
  });

  final bool visible;

  final Color? color;

  final double height;

  final Duration minVisibleDuration;

  @override
  State<RefreshEqualizer> createState() => _RefreshEqualizerState();
}

class _RefreshEqualizerState extends State<RefreshEqualizer>
    with SingleTickerProviderStateMixin {
  static const _barCount = 5;

  late final AnimationController _controller;

  bool _shown = false;
  bool _holdingForHide = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.visible) {
      _shown = true;
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(RefreshEqualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible) return;
    if (widget.visible) {
      if (_holdingForHide) {
        _holdingForHide = false;
        _controller.repeat();
      } else if (!_shown) {
        _shown = true;
        _controller.repeat();
        setState(() {});
      }
    } else if (_shown) {
      _holdingForHide = true;
      _controller
          .animateTo(
            1.0,
            duration: widget.minVisibleDuration,
            curve: Curves.linear,
          )
          .whenComplete(_collapse);
    }
  }

  void _collapse() {
    if (!mounted || !_shown || !_holdingForHide) return;
    _holdingForHide = false;
    _shown = false;
    _controller.stop();
    setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: _shown
          ? Semantics(
              liveRegion: true,
              label: '正在刷新',
              child: SizedBox(
                height: widget.height,
                child: Center(
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, _) {
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: List.generate(_barCount, (i) {
                          final phase =
                              _controller.value * 2 * math.pi + i * 0.9;
                          final t = (math.sin(phase) + 1) / 2;
                          final barHeight = 6.0 + t * (widget.height - 10.0);
                          return Container(
                            key: ValueKey('refresh_bar_$i'),
                            width: 3,
                            height: barHeight,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            decoration: CqSquircleDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          );
                        }),
                      );
                    },
                  ),
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
