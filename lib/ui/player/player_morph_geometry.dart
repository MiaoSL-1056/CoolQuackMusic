import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// CoolQuack 迷你播放胶囊 → 播放页封面 morph 的共享几何。
///
/// 壳层与 [PosterPlayerPage] 必须使用同一套尺寸/位置计算，展开到 100% 时
/// 两边封面才能无缝交接，不会在 push 路由的瞬间跳位。
@immutable
class PlayerMorphGeometry {
  const PlayerMorphGeometry({
    required this.coverRect,
    required this.coverRadius,
  });

  final Rect coverRect;
  final double coverRadius;

  static const double topBarHeight = 64;
  static const double pageIndicatorHeight = 18;
  static const double compactBreakpoint = 650;
  static const double shortBreakpoint = 560;

  static PlayerMorphGeometry resolve({
    required Size screenSize,
    required EdgeInsets padding,
  }) {
    final contentWidth = math.max(
      0.0,
      screenSize.width - padding.left - padding.right,
    );
    final posterHeight = math.max(
      0.0,
      screenSize.height -
          padding.top -
          padding.bottom -
          topBarHeight -
          pageIndicatorHeight,
    );
    final compact = posterHeight < compactBreakpoint;
    final horizontalPadding = compact ? 20.0 : 28.0;
    final maxArtworkHeight = (posterHeight * (compact ? .34 : .42)).clamp(
      130.0,
      330.0,
    );
    final coverSize = math.max(
      0.0,
      math.min(contentWidth - horizontalPadding * 2, maxArtworkHeight),
    );
    final topGap = posterHeight >= 600 ? 8.0 : 0.0;
    final coverLeft = padding.left + (contentWidth - coverSize) / 2;
    final coverTop =
        padding.top + topBarHeight + (compact ? 0.0 : 2.0) + topGap;
    return PlayerMorphGeometry(
      coverRect: Rect.fromLTWH(coverLeft, coverTop, coverSize, coverSize),
      coverRadius: 36,
    );
  }
}
