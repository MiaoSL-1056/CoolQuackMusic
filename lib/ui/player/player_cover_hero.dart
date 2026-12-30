import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../widgets/artwork.dart';

const String kPlayerCoverHeroTag = 'player_cover';

Widget buildPlayerCoverFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromContext,
  BuildContext toContext,
  String? coverUrl,
) {
  const capsuleRadius = 23.0;
  const posterRadius = 8.0;
  final radius = direction == HeroFlightDirection.push
      ? lerpDouble(capsuleRadius, posterRadius, animation.value) ?? posterRadius
      : lerpDouble(posterRadius, capsuleRadius, animation.value) ??
            capsuleRadius;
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
