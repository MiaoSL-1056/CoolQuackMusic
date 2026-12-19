import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import '../../services/identify_service.dart';
import 'm3_search_capsule.dart';
import '../theme/coolquack_ui.dart';

/// 首页底部（悬浮底栏之上）的操作区：搜索胶囊。
///
/// 设计稿：搜索胶囊 304×48 位于底栏正上方（y=672，底栏 y=734）。
/// 只在首页出现；「我的」页不显示。
class M3HomeBottomSearch extends StatelessWidget {
  const M3HomeBottomSearch({
    super.key,
    required this.onSearch,
    this.onIdentify,
    this.controller,
    this.focusNode,
    this.bottomOffset = 0,
  });

  final ValueChanged<String> onSearch;

  /// 听歌识曲：圆形按钮放在「搜索」按钮左侧（设计稿要求）。
  final VoidCallback? onIdentify;

  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// 需要额外抬高的距离（例如键盘弹出）。
  final double bottomOffset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, bottomOffset + 16),
      child: M3SearchCapsule(
        controller: controller,
        focusNode: focusNode,
        onSearch: onSearch,
        onIdentify: onIdentify,
        margin: EdgeInsets.zero,
      ),
    );
  }
}

/// 右下角圆形唱片：显示**封面** + 外圈**播放进度**。
///
/// 取代旧版「播放/暂停图标」：中间是当前歌曲封面（无歌时音符占位），
/// 外圈按 `position / duration` 画进度弧（primary 色，起于 12 点方向顺时
/// 针），底环用 outlineVariant。进度订阅 `positionListenable`，只重绘
/// 进度层，不重建整个底栏。
class M3DiscWithProgress extends StatefulWidget {
  const M3DiscWithProgress({
    super.key,
    required this.player,
    required this.onTap,
    this.size = 64,
  });

  final PlayerController player;
  final VoidCallback onTap;
  final double size;

  @override
  State<M3DiscWithProgress> createState() => _M3DiscWithProgressState();
}

class _M3DiscWithProgressState extends State<M3DiscWithProgress>
    with SingleTickerProviderStateMixin {
  /// 唱片匀速旋转：播放时不停，暂停时停在当前角度（不归零）。
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_syncSpin);
    _syncSpin();
  }

  @override
  void didUpdateWidget(M3DiscWithProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_syncSpin);
      widget.player.addListener(_syncSpin);
      _syncSpin();
    }
  }

  void _syncSpin() {
    final playing = widget.player.isPlaying && widget.player.currentSong != null;
    if (playing && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!playing && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(_syncSpin);
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final player = widget.player;
    final size = widget.size;
    final onTap = widget.onTap;
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final song = player.currentSong;
        return Semantics(
          button: true,
          label: song == null ? '打开播放器' : '正在播放：${song.title}',
          child: GestureDetector(
            onTap: onTap,
            onLongPress: song == null ? null : player.togglePlay,
            child: SizedBox.square(
              dimension: size,
              child: ValueListenableBuilder<Duration>(
                valueListenable: player.positionListenable,
                builder: (context, position, _) {
                  final duration = player.duration;
                  final ratio = duration.inMilliseconds <= 0
                      ? 0.0
                      : (position.inMilliseconds / duration.inMilliseconds)
                          .clamp(0.0, 1.0);
                  return CustomPaint(
                    painter: _DiscRingPainter(
                      base: scheme.outlineVariant,
                      progress: scheme.primary,
                      ratio: ratio,
                      stroke: 3,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: ClipOval(
                        // 封面随播放状态旋转（有歌才转）。
                        child: song == null
                            ? ClipOval(
                                child: CqDefaultCover(
                                  size: 24,
                                  iconSize: 16,
                                ),
                              )
                            : RotationTransition(
                                turns: _spin,
                                child: CoverWidget(
                                  url: song.coverUrl,
                                  size: size - 12,
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DiscRingPainter extends CustomPainter {
  _DiscRingPainter({
    required this.base,
    required this.progress,
    required this.ratio,
    required this.stroke,
  });

  final Color base;
  final Color progress;
  final double ratio;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final basePaint = Paint()
      ..color = base
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, 6.283185307179586, false, basePaint);
    if (ratio <= 0) return;
    final progressPaint = Paint()
      ..color = progress
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    // 从 12 点方向开始顺时针。
    canvas.drawArc(rect, -1.5707963267948966, 6.283185307179586 * ratio, false, progressPaint);
  }

  @override
  bool shouldRepaint(covariant _DiscRingPainter old) =>
      old.ratio != ratio || old.base != base || old.progress != progress;
}

/// 封面（圆形裁切）；无封面时给占位色块。
class CoverWidget extends StatelessWidget {
  const CoverWidget({super.key, required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (url == null || url!.isEmpty) {
      return ClipOval(child: CqDefaultCover(size: size, iconSize: size * .4));
    }
    return Image.network(
      url!,
      fit: BoxFit.cover,
      cacheWidth: (size * 3).round(),
      errorBuilder: (_, _, _) =>
          ClipOval(child: CqDefaultCover(size: size, iconSize: size * .4)),
    );
  }
}

/// 识曲入口可用性（供首页布局判断）。
bool get identifyEntryAvailable => IdentifyService.isSupported;
