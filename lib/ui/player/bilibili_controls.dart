import 'package:flutter/material.dart';
import '../theme/coolquack_ui.dart';

/// B站播放页专用进度条（视频/音频共用）：
/// - 缓冲条 + 已播条 + 圆形拖柄，视觉与 B站播放器一致；
/// - 拖动时只在本组件内预览时间，松手才真正 seek（避免拖一下触发一串 seek）；
/// - 时间显示支持超过 1 小时。
class BiliProgressBar extends StatefulWidget {
  const BiliProgressBar({
    super.key,
    required this.position,
    required this.duration,
    this.buffered,
    required this.onSeek,
    this.playedColor = Colors.white,
    this.trackColor = const Color(0x47FFFFFF),
    this.bufferedColor = const Color(0x73FFFFFF),
    this.timeStyle,
  });

  final Duration position;
  final Duration duration;

  /// 已缓冲到的位置（视频模式有效；音频模式为空）。
  final Duration? buffered;

  final ValueChanged<Duration> onSeek;

  final Color playedColor;
  final Color trackColor;
  final Color bufferedColor;
  final TextStyle? timeStyle;

  @override
  State<BiliProgressBar> createState() => _BiliProgressBarState();
}

class _BiliProgressBarState extends State<BiliProgressBar> {
  /// 拖动中的比例（0~1）；为 null 表示未在拖动，跟随外部 position。
  double? _dragRatio;

  double get _durationMs => widget.duration.inMilliseconds.toDouble();

  double get _liveRatio {
    final durationMs = _durationMs;
    if (durationMs <= 0) return 0;
    final ms = widget.position.inMilliseconds.toDouble().clamp(0.0, durationMs);
    return ms / durationMs;
  }

  void _updateDrag(double localDx, double width) {
    if (width <= 0) return;
    final ratio = (localDx / width).clamp(0.0, 1.0);
    setState(() => _dragRatio = ratio);
  }

  void _finishDrag() {
    final ratio = _dragRatio;
    if (ratio == null) return;
    setState(() => _dragRatio = null);
    if (_durationMs > 0) {
      widget.onSeek(Duration(milliseconds: (ratio * _durationMs).round()));
    }
  }

  void _cancelDrag() {
    if (_dragRatio != null) setState(() => _dragRatio = null);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _durationMs > 0;
    final ratio = (_dragRatio ?? _liveRatio).clamp(0.0, 1.0);
    final bufferedRatio = enabled && widget.buffered != null
        ? (widget.buffered!.inMilliseconds / _durationMs).clamp(0.0, 1.0)
        : 0.0;
    final previewPosition = _dragRatio == null
        ? widget.position
        : Duration(milliseconds: (ratio * _durationMs).round());
    final timeStyle =
        widget.timeStyle ??
        const TextStyle(color: Color(0xB3FFFFFF), fontSize: 11);

    return Row(
      children: [
        SizedBox(
          width: 42,
          child: Text(
            formatBiliDuration(previewPosition),
            style: timeStyle,
            maxLines: 1,
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return Semantics(
                slider: true,
                label: '播放进度',
                value: formatBiliDuration(previewPosition),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: enabled
                      ? (d) {
                          final r = width <= 0
                              ? 0.0
                              : (d.localPosition.dx / width).clamp(0.0, 1.0);
                          widget.onSeek(
                            Duration(milliseconds: (r * _durationMs).round()),
                          );
                        }
                      : null,
                  onHorizontalDragStart: enabled
                      ? (d) => _updateDrag(d.localPosition.dx, width)
                      : null,
                  onHorizontalDragUpdate: enabled
                      ? (d) => _updateDrag(d.localPosition.dx, width)
                      : null,
                  onHorizontalDragEnd: enabled ? (_) => _finishDrag() : null,
                  onHorizontalDragCancel: enabled ? _cancelDrag : null,
                  child: SizedBox(
                    height: 34,
                    child: CustomPaint(
                      painter: _SeekBarPainter(
                        ratio: ratio,
                        bufferedRatio: bufferedRatio,
                        playedColor: widget.playedColor,
                        trackColor: widget.trackColor,
                        bufferedColor: widget.bufferedColor,
                        enabled: enabled,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            formatBiliDuration(widget.duration),
            style: timeStyle,
            textAlign: TextAlign.right,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}

class _SeekBarPainter extends CustomPainter {
  const _SeekBarPainter({
    required this.ratio,
    required this.bufferedRatio,
    required this.playedColor,
    required this.trackColor,
    required this.bufferedColor,
    required this.enabled,
  });

  final double ratio;
  final double bufferedRatio;
  final Color playedColor;
  final Color trackColor;
  final Color bufferedColor;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const trackHeight = 3.0;
    final radius = Radius.circular(trackHeight / 2);
    final trackRect = Rect.fromLTWH(
      0,
      cy - trackHeight / 2,
      size.width,
      trackHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      Paint()..color = trackColor,
    );
    if (bufferedRatio > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0,
            cy - trackHeight / 2,
            size.width * bufferedRatio,
            trackHeight,
          ),
          radius,
        ),
        Paint()..color = bufferedColor,
      );
    }
    if (ratio > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0,
            cy - trackHeight / 2,
            size.width * ratio,
            trackHeight,
          ),
          radius,
        ),
        Paint()..color = playedColor,
      );
    }
    if (!enabled || size.width <= 0) return;
    final thumbX = (size.width * ratio).clamp(0.0, size.width);
    // 拖柄：白点 + 半透明光圈，手指更容易看清位置。
    canvas.drawCircle(
      Offset(thumbX, cy),
      8,
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );
    canvas.drawCircle(Offset(thumbX, cy), 5.5, Paint()..color = playedColor);
  }

  @override
  bool shouldRepaint(covariant _SeekBarPainter old) =>
      old.ratio != ratio ||
      old.bufferedRatio != bufferedRatio ||
      old.playedColor != playedColor ||
      old.trackColor != trackColor ||
      old.bufferedColor != bufferedColor ||
      old.enabled != enabled;
}

/// 播放/暂停圆钮（B站风格：白色实心圆 + 黑色图标）。
class BiliPlayButton extends StatelessWidget {
  const BiliPlayButton({
    super.key,
    required this.playing,
    required this.onPressed,
    this.size = 56,
    this.loading = false,
  });

  final bool playing;
  final VoidCallback? onPressed;
  final double size;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: playing ? '暂停' : '播放',
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: size,
            height: size,
            child: loading
                ? Padding(
                    padding: EdgeInsets.all(size * 0.28),
                    child: const CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: Colors.black,
                    ),
                  )
                : Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: Colors.black,
                    size: size * 0.58,
                  ),
          ),
        ),
      ),
    );
  }
}

/// B站播放页操作栏按钮（图标 + 文案 + 可选当前值）。
class BiliActionButton extends StatelessWidget {
  const BiliActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
    this.active = false,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// 当前值（清晰度名 / 选集进度），无则不显示。
  final String? value;

  /// 开关类按钮当前是否开启。
  final bool active;

  /// 主要操作（如封面态“看视频”）用主题色强调。
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final foreground = active || emphasized
        ? Colors.white
        : Colors.white.withValues(alpha: 0.86);
    final decoration = emphasized
        ? BoxDecoration(
            color: Colors.white.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(14),
          )
        : (active
              ? BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                )
              : null);
    return Semantics(
      button: true,
      enabled: enabled,
      label: value == null ? label : '$label，$value',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: decoration,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Builder(
                  builder: (_) {
                    final kind = cqKindForIcon(icon);
                    if (kind == null) {
                      return Icon(
                        icon,
                        size: 23,
                        color: enabled ? foreground : Colors.white38,
                      );
                    }
                    return CqIcon(
                      kind,
                      icon: icon,
                      size: 26,
                      color: enabled ? foreground : Colors.white38,
                    );
                  },
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.1,
                    fontWeight: emphasized ? FontWeight.w700 : FontWeight.w600,
                    color: enabled ? foreground : Colors.white38,
                  ),
                ),
                if (value != null && value!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      height: 1.1,
                      color: Colors.white.withValues(alpha: 0.62),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 把时长格式化成 `mm:ss` 或 `h:mm:ss`。
String formatBiliDuration(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}
