import 'dart:async';

import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../audio_source/bilibili/bilibili_source.dart';

/// B站弹幕层：复用成熟开源包 `canvas_danmaku`（CustomPainter 直绘 + 轨道排布
/// + 渲染缓存），只负责「随视频时间线投递弹幕」。
///
/// 旧实现的问题：在播放页每 200ms 定时 `setState` 重建整页，按
/// `time <= t && time > t - 8` 临时取最多 20 条、用 `i % 6` 固定轨道，
/// 弹幕会成批闪现/重叠/跳动，且每次重建都带动评论列表等整棵子树。
///
/// 这里：
/// - 用 100ms 的轻量轮询只读视频进度，满足时间的弹幕交给 canvas_danmaku；
///   它内部用 Ticker + CustomPainter 自绘，只有弹幕层重绘，不重建整页；
/// - 视频暂停/缓冲时暂停弹幕 Ticker，播放时恢复；
/// - 用户拖动/跳转（进度突变 > 1.5s）时清空当前弹幕并按新进度重排，
///   不再出现「拖完进度条后旧弹幕继续飘」的错位。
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

  /// 下一条待投递弹幕在 [widget.items] 中的下标。
  int _next = 0;

  /// 上一次观察到的视频时间（秒）；-1 表示尚未同步。
  double _lastTime = -1;

  /// 上一次观察到的播放状态，用于只在切换时 pause/resume。
  bool _lastPlaying = false;

  /// 上一次的开关状态：关闭时 clear/pause 但保持 DanmakuScreen 挂载，
  /// 再次打开无需重建组件/重新初始化进度。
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
      // 关闭弹幕：清空并暂停 Ticker，但组件保持挂载；重新开启时从当前进度续播。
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
      // 首帧或从封面恢复：起点可能已被 seek 到中间，直接从当前时间附近开始。
      if (t > 1.0) _next = _lowerBound(t);
    }
    if ((t - _lastTime).abs() > 1.5) {
      // 拖动进度条/跳转：清掉旧弹幕，按新时间重排。
      controller.clear();
      _next = _lowerBound(t);
    }
    _lastTime = t;
    if (controller.viewWidth <= 0) return;
    final items = widget.items;
    while (_next < items.length && items[_next].time <= t) {
      final item = items[_next++];
      // 跳转或卡顿后，已经过期太久的弹幕不再补投。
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
