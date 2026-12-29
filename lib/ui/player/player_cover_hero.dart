import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../widgets/artwork.dart';

/// 播放页封面与 CQ 底栏胶囊封面共用的 Hero tag。
const String kPlayerCoverHeroTag = 'player_cover';

/// 播放页封面 Hero 的飞行外壳（两处 Hero 共用，保证 push/pop 一致）。
///
/// 为什么需要自定义：
/// - 默认 Hero 飞行取「目标端」的 child：收起时目标端是 CQ 底栏胶囊的
///   46px 缩略封面，被放大到整屏封面尺寸再切回原图，会糊一帧再恢复
///   清晰，看起来像「抽搐」；现在飞行期间始终按当前飞行尺寸渲染高清
///   封面（`Artwork(size: infinity, highRes: true)`）。
/// - 底栏端是圆形裁切、播放页端是 8px 圆角方形，默认飞行会在一开始/结束
///   突变形变；这里按飞行进度在两种圆角之间插值，形状过渡连续。
Widget buildPlayerCoverFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromContext,
  BuildContext toContext,
  String? coverUrl,
) {
  // 底栏胶囊的圆形封面直径 46 → 半径 23；播放页封面圆角 8。
  const capsuleRadius = 23.0;
  const posterRadius = 8.0;
  final radius = direction == HeroFlightDirection.push
      ? lerpDouble(capsuleRadius, posterRadius, animation.value) ?? posterRadius
      : lerpDouble(posterRadius, capsuleRadius, animation.value) ?? capsuleRadius;
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Artwork(
      url: coverUrl,
      size: double.infinity,
      borderRadius: radius,
      highRes: true,
    ),
  );
}
