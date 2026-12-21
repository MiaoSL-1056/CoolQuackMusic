import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../audio_source/bilibili/bilibili_source.dart';
import '../../controllers/theme_controller.dart';
import '../adaptive_layout.dart';
import '../widgets/toast.dart';
import 'bilibili_controls.dart';
import 'bilibili_danmaku_overlay.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// B站视频全屏页：复用主播放页的 [VideoPlayerController]（不重新解析/初始化，
/// 退出全屏后进度不断），提供点击显示/隐藏、进度拖动、播放暂停、弹幕开关、
/// 自动隐藏控制条。横竖屏由系统/用户旋转决定，这里不做方向锁定。
class BilibiliFullscreenPage extends StatefulWidget {
  const BilibiliFullscreenPage({
    super.key,
    required this.video,
    required this.title,
    required this.danmaku,
    required this.danmakuOn,
    this.onDanmakuChanged,
    this.loadDanmaku,
  });

  final VideoPlayerController video;
  final String title;
  final List<BiliDanmakuItem> danmaku;
  final bool danmakuOn;

  /// 全屏内切换弹幕后回写播放页，保证两边开关状态一致。
  final ValueChanged<bool>? onDanmakuChanged;

  /// 全屏内首次开启弹幕时向播放页请求加载弹幕。
  final Future<List<BiliDanmakuItem>> Function()? loadDanmaku;

  @override
  State<BilibiliFullscreenPage> createState() => _BilibiliFullscreenPageState();
}

class _BilibiliFullscreenPageState extends State<BilibiliFullscreenPage> {
  bool _controlsVisible = true;
  late bool _danmakuOn;
  late List<BiliDanmakuItem> _danmaku;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _danmakuOn = widget.danmakuOn;
    _danmaku = widget.danmaku;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    // 横屏视频才转横屏；竖屏/1:1 视频保持当前方向。
    final ratio = widget.video.value.isInitialized
        ? widget.video.value.aspectRatio
        : 0.0;
    if (ratio > 1.05) {
      unawaited(
        SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]),
      );
    }
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    // 按应用原方向设置恢复（默认仅竖屏，设置开启横屏/平板时允许横屏）。
    final tc = ThemeController.instance;
    final allowLandscape = tc.landscapeEnabled ||
        tc.carModeEnabled ||
        AdaptiveLayout.isTabletByPlatform();
    unawaited(
      SystemChrome.setPreferredOrientations(
        allowLandscape
            ? const [
                DeviceOrientation.portraitUp,
                DeviceOrientation.portraitDown,
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [DeviceOrientation.portraitUp],
      ),
    );
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!widget.video.value.isPlaying) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    _scheduleHide();
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final v = widget.video.value;
    if (v.isPlaying) {
      await widget.video.pause();
    } else {
      await widget.video.play();
    }
    _scheduleHide();
  }

  void _toggleDanmaku() {
    setState(() => _danmakuOn = !_danmakuOn);
    widget.onDanmakuChanged?.call(_danmakuOn);
    Toast.info(_danmakuOn ? '弹幕已开启' : '弹幕已关闭');
    if (_danmakuOn && _danmaku.isEmpty) {
      final loader = widget.loadDanmaku;
      if (loader != null) {
        unawaited(() async {
          final list = await loader();
          if (mounted) setState(() => _danmaku = list);
        }());
      }
    }
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: video,
                builder: (context, v, _) {
                  final ratio = v.isInitialized && v.aspectRatio > 0
                      ? v.aspectRatio
                      : 16 / 9;
                  return AspectRatio(
                    aspectRatio: ratio,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        VideoPlayer(video),
                        if (_danmaku.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: BiliDanmakuOverlay(
                                video: video,
                                items: _danmaku,
                                enabled: _danmakuOn,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            // 控制层：用 IgnorePointer 隐藏时不挡点击；显示时淡入。
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_controlsVisible,
                child: AnimatedOpacity(
                  opacity: _controlsVisible ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: Stack(
                    children: [
                      // 顶部渐变 + 返回/标题/弹幕
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: Container(
                          decoration: const CqSquircleDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xB3000000), Color(0x00000000)],
                            ),
                          ),
                          child: SafeArea(
                            bottom: false,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              child: Row(
                                children: [
                                  IconButton(
                                    tooltip: '退出全屏',
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    icon: const Icon(
                                      Icons.arrow_back_rounded,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: _danmakuOn ? '关闭弹幕' : '开启弹幕',
                                    onPressed: _toggleDanmaku,
                                    icon: Icon(
                                      _danmakuOn
                                          ? Icons.subtitles_rounded
                                          : Icons.subtitles_off_outlined,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // 底部渐变 + 进度 + 播放/全屏退出
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          decoration: const CqSquircleDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [Color(0xCC000000), Color(0x00000000)],
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 8, 8, 6),
                              child: ValueListenableBuilder<VideoPlayerValue>(
                                valueListenable: video,
                                builder: (context, v, _) {
                                  final buffered = v.buffered.isEmpty
                                      ? null
                                      : v.buffered.last.end;
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      BiliProgressBar(
                                        position: v.position,
                                        duration: v.duration,
                                        buffered: buffered,
                                        onSeek: (d) {
                                          unawaited(video.seekTo(d));
                                          _showControls();
                                        },
                                      ),
                                      Row(
                                        children: [
                                          IconButton(
                                            tooltip: v.isPlaying ? '暂停' : '播放',
                                            onPressed: _togglePlay,
                                            icon: Icon(
                                              v.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: Colors.white,
                                              size: 32,
                                            ),
                                          ),
                                          const Spacer(),
                                          IconButton(
                                            tooltip: '退出全屏',
                                            onPressed: () =>
                                                Navigator.of(context).pop(),
                                            icon: const Icon(
                                              Icons.fullscreen_exit_rounded,
                                              color: Colors.white,
                                              size: 28,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
