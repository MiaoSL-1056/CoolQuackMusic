import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../audio_source/bilibili/bilibili_source.dart';

class BiliDanmakuOverlay extends StatefulWidget {
  const BiliDanmakuOverlay({
    super.key,
    required this.video,
    required this.items,
    this.enabled = true,
  });

  final VideoPlayerController video;
  final List<BiliDanmakuItem> items;
  final bool enabled;

  @override
  State<BiliDanmakuOverlay> createState() => _BiliDanmakuOverlayState();
}

class _BiliDanmakuOverlayState extends State<BiliDanmakuOverlay> {
  static const _option = DanmakuOption(
    fontSize: 15,
    fontWeight: 5,
    duration: 8,
    staticDuration: 4,
    opacity: 0.95,
    strokeWidth: 1.2,
    safeArea: true,
    lineHeight: 1.4,
    area: 0.9,
    massiveMode: false,
  );

  DanmakuController<BiliDanmakuItem>? _controller;
  Timer? _timer;

  int _next = 0;

  double _lastTime = -1;

  bool _lastPlaying = false;

  bool _lastEnabled = true;

  @override
  void initState() {
    super.initState();
    _lastEnabled = widget.enabled;
    _restartTicker();
  }

  @override
  void didUpdateWidget(covariant BiliDanmakuOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video != widget.video || oldWidget.items != widget.items) {
      _controller?.clear();
      _next = 0;
      _lastTime = -1;
      _lastPlaying = false;
      _lastEnabled = widget.enabled;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller = null;
    super.dispose();
  }

  void _restartTicker() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  void _tick() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    if (!widget.enabled) {
      if (_lastEnabled) {
        _lastEnabled = false;
        _controller?.clear();
        _controller?.pause();
      }
      _next = 0;
      _lastTime = -1;
      _lastPlaying = false;
      return;
    }
    if (!_lastEnabled) {
      _lastEnabled = true;
      _next = 0;
      _lastTime = -1;
      _lastPlaying = false;
    }
    final value = widget.video.value;
    if (!value.isInitialized) return;
    final playing = value.isPlaying && !value.isBuffering;
    if (playing != _lastPlaying) {
      _lastPlaying = playing;
      if (playing) {
        controller.resume();
      } else {
        controller.pause();
      }
    }
    final t = value.position.inMilliseconds / 1000.0;
    if (!playing) {
      _lastTime = t;
      return;
    }
    if (_lastTime < 0) {
      if (t > 1.0) _next = _lowerBound(t);
    }
    if ((t - _lastTime).abs() > 1.5) {
      controller.clear();
      _next = _lowerBound(t);
    }
    _lastTime = t;
    if (controller.viewWidth <= 0) return;
    final items = widget.items;
    while (_next < items.length && items[_next].time <= t) {
      final item = items[_next++];

      if (t - item.time > 2.0) continue;
      controller.addDanmaku(_toContent(item));
    }
  }

  int _lowerBound(double time) {
    var lo = 0;
    var hi = widget.items.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (widget.items[mid].time < time) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  DanmakuContentItem<BiliDanmakuItem> _toContent(BiliDanmakuItem item) {
    final type = switch (item.mode) {
      4 => DanmakuItemType.bottom,
      5 => DanmakuItemType.top,
      _ => DanmakuItemType.scroll,
    };
    return DanmakuContentItem<BiliDanmakuItem>(
      item.text,
      color: Color(0xFF000000 | (item.color & 0xFFFFFF)),
      type: type,
      extra: item,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    return DanmakuScreen<BiliDanmakuItem>(
      createdController: (controller) {
        _controller = controller;
      },
      option: _option,
    );
  }
}
