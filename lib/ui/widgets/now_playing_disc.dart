import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import 'artwork.dart';
import '../theme/coolquack_ui.dart';

/// 唱片外圈进度环的主题色（加亮一档）。
///
/// 首页底栏唱片与其他页面悬浮唱片共用：进度环必须是主题色，而且在
/// 深浅色背景上都要比原 `primary` 更醒目一点，避免贴在玻璃盘上发暗。
Color discRingColor(ColorScheme scheme) {
  final isDark = scheme.brightness == Brightness.dark;
  return Color.lerp(scheme.primary, Colors.white, isDark ? .30 : .16)!;
}

/// 进度环底环：主题色低透明度，保持整圈清晰可见（不再用 outlineVariant）。
Color discRingTrackColor(ColorScheme scheme) =>
    scheme.primary.withValues(alpha: .16);

/// 旋转唱片 + 外圈环形播放进度（对齐上游 3.2.0 的
/// `MiniPlayer` / `_CenterPlayerDisc` 视觉与交互）。
///
/// 视觉（首页底栏与其他页面的悬浮唱片共用同一实现，保证两处一致）：
/// - 最外圈：环形播放进度，主题色加亮，底环为主题色低透明度；
/// - 封面下：**液态玻璃盘**（`BackdropFilter` 模糊 + 超透明渐变 + 0.6px
///   透明细描边 + 描边内一圈折射环），没有白色实色盘与投影/高光；
/// - 内部：旋转封面（`Artwork`，按 cover 裁成圆形，16:9 横图不拉伸）。
///
/// 性能设计：
/// - 进度环只订阅 [PlayerController.positionListenable]（与旧线性进度条同频，
///   约每 200ms 一次），不参与逐帧重绘；
/// - 封面旋转由 24s/圈的 [AnimationController] 驱动 `RotationTransition`，
///   仅在「播放中 + App 前台 + 系统未开启减少动画」时 repeat；暂停/后台立即停；
/// - 旋转子树包 [RepaintBoundary]：每帧只更新图层的变换矩阵，不重绘封面；
/// - 页面被不透明路由盖住时 Flutter Overlay 会把该路由的 TickerMode 置 false，
///   [TickerProviderStateMixin] 的 Ticker 自动静音，不会在后台页面空转；
/// - BackdropFilter 只作用于 58px 的小圆盘（不覆盖整条迷你条），面积小，
///   抵消了离屏合成的开销，用来换用户要求的液态玻璃质感。
class NowPlayingDisc extends StatefulWidget {
  const NowPlayingDisc({
    super.key,
    required this.player,
    required this.ringSize,
    required this.coverSize,
    this.strokeWidth = 2.2,
    this.ringBackgroundColor,
    this.showTransportIcon = false,
    this.showVinylDetail = false,
    this.coverBorder,
    this.includeSemantics = true,
  }) : assert(coverSize < ringSize);

  final PlayerController player;

  /// 环形进度的外径（含进度环）。
  final double ringSize;

  /// 内部圆形封面直径。
  final double coverSize;

  final double strokeWidth;

  /// 进度环底色；null 为主题色低透明度底环。
  final Color? ringBackgroundColor;

  /// 是否叠加播放/暂停小图标（首页底栏唱片沿用该交互提示）。
  final bool showTransportIcon;

  /// 是否绘制黑胶细节（同心圆边缘纹理）。
  ///
  /// 默认关闭：玻璃盘自带折射环，封面上再叠白圈会被误读成高光，也会
  /// 遮住横图封面。
  final bool showVinylDetail;

  /// 封面外描边（首页底栏唱片的白圈）。
  final BorderSide? coverBorder;

  /// 是否由本组件输出语义节点。首页底栏唱片自己有「打开播放器」语义，
  /// 传 false 避免 TalkBack 重复朗读两个节点。
  final bool includeSemantics;

  @override
  State<NowPlayingDisc> createState() => _NowPlayingDiscState();
}

class _NowPlayingDiscState extends State<NowPlayingDisc>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// 一圈 24 秒：与上游一致，慢速旋转不晃眼。
  static const _rotationPeriod = Duration(seconds: 24);

  late final AnimationController _rotation;
  bool _appInBackground = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(vsync: this, duration: _rotationPeriod);
    WidgetsBinding.instance.addObserver(this);
    _syncRotation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 尊重系统「减少动画」无障碍设置：静态封面，不跑 ticker。
    _reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _syncRotation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInBackground = state != AppLifecycleState.resumed;
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant NowPlayingDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRotation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rotation.dispose();
    super.dispose();
  }

  void _syncRotation() {
    final shouldRotate =
        widget.player.isPlaying && !_appInBackground && !_reduceMotion;
    if (shouldRotate) {
      if (!_rotation.isAnimating) {
        _rotation.repeat();
      }
    } else if (_rotation.isAnimating) {
      _rotation.stop(canceled: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final coverSize = widget.coverSize;
    // 玻璃盘位于进度环以内、封面以外：外径 = 环外径 - 两侧环宽。
    // 64 外环 / 3 环宽 → 58 玻璃盘；封面 50，玻璃盘露出一圈可见边缘。
    final glassSize = (widget.ringSize - widget.strokeWidth * 2)
        .clamp(coverSize, widget.ringSize)
        .toDouble();

    return AnimatedBuilder(
      animation: widget.player,
      builder: (context, _) {
        // 播放状态变化（play/pause/切歌）即时同步旋转。
        _syncRotation();
        final song = widget.player.currentSong;
        final hasSong = song != null;

        Widget disc = SizedBox.square(
          dimension: widget.ringSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 1. 液态玻璃盘（封面下）：模糊透出身后的页面，透明渐变 +
              //    超细透明描边 + 描边内一圈折射，无实色盘、无阴影、无高光。
              SizedBox.square(
                dimension: glassSize,
                child: const _LiquidGlassDisc(),
              ),
              // 2. 外圈环形进度：只随 positionListenable 更新，不跑逐帧动画。
              ValueListenableBuilder<Duration>(
                valueListenable: widget.player.positionListenable,
                builder: (context, position, _) {
                  final durationMs = widget.player.duration.inMilliseconds;
                  final positionMs = position.inMilliseconds;
                  final progress = (durationMs > 0 && hasSong
                          ? positionMs / durationMs
                          : 0.0)
                      .clamp(0.0, 1.0);
                  // 播放失败时进度环转成错误色：圆盘没有文字槽位，红色环
                  // 是唯一不撑大布局的错误反馈（详情/短文案沿用此约定）。
                  final ringColor = widget.player.errorMessage != null
                      ? colorScheme.error
                      : discRingColor(colorScheme);
                  return SizedBox.square(
                    dimension: widget.ringSize,
                    child: CircularProgressIndicator(
                      value: hasSong ? progress : 0.0,
                      strokeWidth: widget.strokeWidth,
                      strokeCap: StrokeCap.round,
                      valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                      backgroundColor: widget.ringBackgroundColor ??
                          discRingTrackColor(colorScheme),
                    ),
                  );
                },
              ),
              // 3. 唱片封面（播放中旋转，RepaintBoundary 隔离重绘）。
              SizedBox.square(
                dimension: coverSize,
                child: ClipOval(
                  child: hasSong
                      ? RepaintBoundary(
                          child: RotationTransition(
                            turns: _rotation,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                // Artwork 内部按 cover 铺满正方形并圆形裁切，
                                // 16:9 横图只裁不拉伸。
                                Artwork(
                                  url: song.coverUrl,
                                  size: coverSize,
                                  borderRadius: coverSize / 2,
                                ),
                                if (widget.showVinylDetail) ...[
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: .25,
                                        ),
                                        width: .8,
                                      ),
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        )
                      : CqDefaultCover(
                          size: coverSize,
                          iconSize: coverSize * .45,
                        ),
                ),
              ),
              // 4. 可选播放/暂停小图标（首页底栏唱片）。
              if (widget.showTransportIcon && hasSong)
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: .45),
                    shape: BoxShape.circle,
                  ),
                  child: CqIcon(
                    widget.player.isPlaying
                        ? CqIconKind.pause
                        : CqIconKind.play,
                    icon: widget.player.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        );

        if (widget.includeSemantics) {
          disc = Semantics(
            container: true,
            label: hasSong
                ? '正在播放：${song.title} - ${song.artist}'
                : '暂无播放歌曲',
            child: disc,
          );
        }
        return disc;
      },
    );
  }
}

/// 液态玻璃圆盘：模糊背后内容 + 超透明渐变 + 0.6px 透明细描边 +
/// 描边内一圈折射。刻意不加 boxShadow / 高光，避免又变回白色实色盘。
class _LiquidGlassDisc extends StatelessWidget {
  const _LiquidGlassDisc();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return ClipOval(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9),
        child: CustomPaint(
          painter: _GlassRefractionPainter(
            primary: scheme.primary,
            light: Colors.white.withValues(alpha: isDark ? .26 : .46),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: isDark ? .12 : .20),
                  Colors.white.withValues(alpha: isDark ? .02 : .06),
                  scheme.primary.withValues(alpha: isDark ? .12 : .05),
                ],
                stops: const [0.0, 0.55, 1.0],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? .30 : .55),
                width: .6,
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// 玻璃盘描边内的一圈折射：细描边用扫掠渐变在高光与主题色之间过渡，
/// 只在圆环上出现很淡的明暗变化，不是高光斑。
class _GlassRefractionPainter extends CustomPainter {
  const _GlassRefractionPainter({required this.primary, required this.light});

  final Color primary;
  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 3.0;
    final side = size.shortestSide - inset * 2;
    if (side <= 0) return;
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          light,
          Colors.transparent,
          primary.withValues(alpha: .18),
          Colors.transparent,
        ],
        stops: const [0.0, 0.28, 0.55, 0.80, 1.0],
        transform: const GradientRotation(0.6),
      ).createShader(rect);
    canvas.drawCircle(rect.center, rect.width / 2, paint);
  }

  @override
  bool shouldRepaint(covariant _GlassRefractionPainter old) =>
      old.primary != primary || old.light != light;
}
