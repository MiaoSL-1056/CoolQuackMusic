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
  final curved = Curves.easeOutCubic.transform(animation.value);
  final radius = direction == HeroFlightDirection.push
      ? lerpDouble(capsuleRadius, posterRadius, curved) ?? posterRadius
      : lerpDouble(posterRadius, capsuleRadius, curved) ?? capsuleRadius;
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
