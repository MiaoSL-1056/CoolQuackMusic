import 'package:flutter/material.dart';

import '../../models/music_models.dart';

/// 音乐模式进度条：不依赖 Material Slider，完全自绘。
///
/// - 头部是**很小的实心圆点**，不是 Slider 的半透明大圆 thumb；
/// - 点击播放后小圆点淡入，随后随进度向右移动，已播轨道同步伸长；
/// - 拖动时只本地预览，松手才 seek；
/// - 保留高潮起始标记与时间行。
class MusicProgressBar extends StatefulWidget {
  const MusicProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.bright = false,
    this.compact = false,
    this.showHead = true,
    this.climaxStart,
    this.activeColor,
    this.inactiveColor,
    this.headColor,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final bool bright;
  final bool compact;
  final bool showHead;

  /// 高潮起始比例 0..1；null 不显示标记。
  final double? climaxStart;
  final Color? activeColor;
  final Color? inactiveColor;
  final Color? headColor;

  @override
  State<MusicProgressBar> createState() => _MusicProgressBarState();
}

class _MusicProgressBarState extends State<MusicProgressBar> {
  /// 拖动中的比例（0..1）；null 表示跟随播放位置。
  double? _dragRatio;

  double _ratioAt(double dx, double width) {
    const hPad = _horizontalPadding;
    if (width <= hPad * 2) return 0;
    return ((dx - hPad) / (width - hPad * 2)).clamp(0.0, 1.0);
  }

  void _commit(double ratio) {
    final ms = widget.duration.inMilliseconds;
    if (ms > 0) {
      widget.onSeek(Duration(milliseconds: (ratio * ms).round()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bright = widget.bright;
    final active =
        widget.activeColor ??
        (bright ? Colors.white.withValues(alpha: .86) : scheme.primary);
    final inactive =
        widget.inactiveColor ??
        (bright
            ? Colors.white.withValues(alpha: .25)
            : scheme.surfaceContainerHighest);
    final headColor = widget.headColor ?? (bright ? Colors.white : scheme.primary);
    final textColor = bright
        ? Colors.white.withValues(alpha: .64)
        : scheme.onSurfaceVariant;
    final durationMs = widget.duration.inMilliseconds;
    final enabled = durationMs > 0;
    final liveRatio = !enabled
        ? 0.0
        : (widget.position.inMilliseconds / durationMs).clamp(0.0, 1.0);
    final ratio = (_dragRatio ?? liveRatio).clamp(0.0, 1.0);
    final shownPosition = _dragRatio != null
        ? Duration(milliseconds: (_dragRatio! * durationMs).round())
        : widget.position;
    final showHead = widget.showHead || _dragRatio != null;
    final climax = widget.climaxStart?.clamp(0.0, 1.0);

    return Column(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final trackWidth = width - _horizontalPadding * 2;
            final headCenterX = _horizontalPadding + ratio * trackWidth;
            void startDrag(Offset local) {
              if (!enabled) return;
              setState(() => _dragRatio = _ratioAt(local.dx, width));
            }

            return Semantics(
              slider: true,
              label: '播放进度',
              value: formatDuration(shownPosition),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => startDrag(d.localPosition),
                onTapUp: (_) {
                  final r = _dragRatio;
                  if (r == null) return;
                  setState(() => _dragRatio = null);
                  _commit(r);
                },
                onTapCancel: () => setState(() => _dragRatio = null),
                onHorizontalDragStart: enabled
                    ? (d) => startDrag(d.localPosition)
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (d) => setState(
                        () => _dragRatio = _ratioAt(d.localPosition.dx, width),
                      )
                    : null,
                onHorizontalDragEnd: enabled
                    ? (_) {
                        final r = _dragRatio;
                        setState(() => _dragRatio = null);
                        if (r != null) _commit(r);
                      }
                    : null,
                onHorizontalDragCancel: () =>
                    setState(() => _dragRatio = null),
                child: SizedBox(
                  height: 34,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: _horizontalPadding,
                        right: _horizontalPadding,
                        top: 14,
                        height: 6,
                        child: CustomPaint(
                          painter: _MusicProgressPainter(
                            ratio: ratio,
                            active: active,
                            inactive: inactive,
                            climaxStart: climax,
                          ),
                        ),
                      ),
                      // 圆头始终挂载，用透明度淡入/淡出（切播放时从 0→1）。
                      Positioned(
                        left: headCenterX - _headRadius,
                        top: 17 - _headRadius,
                        child: AnimatedOpacity(
                          opacity: showHead ? 1 : 0,
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                          child: Container(
                            width: _headRadius * 2,
                            height: _headRadius * 2,
                            decoration: BoxDecoration(
                              color: headColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 2 : 4),
          child: Row(
            children: [
              Text(
                formatDuration(shownPosition),
                style: TextStyle(
                  color: textColor,
                  fontSize: widget.compact ? 12 : null,
                ),
              ),
              const Spacer(),
              Text(
                formatDuration(widget.duration),
                style: TextStyle(
                  color: textColor,
                  fontSize: widget.compact ? 12 : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

const double _horizontalPadding = 8;
const double _headRadius = 4;

class _MusicProgressPainter extends CustomPainter {
  const _MusicProgressPainter({
    required this.ratio,
    required this.active,
    required this.inactive,
    required this.climaxStart,
  });

  final double ratio;
  final Color active;
  final Color inactive;
  final double? climaxStart;

  @override
  void paint(Canvas canvas, Size size) {
    final track = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(track, Paint()..color = inactive);
    if (ratio > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width * ratio, size.height),
          Radius.circular(size.height / 2),
        ),
        Paint()..color = active,
      );
    }
    final c = climaxStart;
    if (c != null && c > 0 && c < 1) {
      final x = size.width * c;
      final paint = Paint()
        ..color = active.withValues(alpha: .55)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(x, -2),
        Offset(x, size.height + 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MusicProgressPainter old) =>
      old.ratio != ratio ||
      old.active != active ||
      old.inactive != inactive ||
      old.climaxStart != climaxStart;
}
