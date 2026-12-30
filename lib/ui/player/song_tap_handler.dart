import 'dart:async';

import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../form_factor.dart';
import 'player_route.dart';

bool openPlayerIfSameSong(
  BuildContext context, {
  required PlayerController player,
  AuthController? auth,
  required Song song,
}) {
  if (isDesktopFormFactor) return false;
  if (!isSameSong(player.currentSong, song)) return false;
  if (!player.isPlaying) {
    unawaited(player.togglePlay());
  }
  final a = auth;
  if (a != null && context.mounted) {
    PlayerPageRoute.open(context, player: player, auth: a);
  }
  return true;
}

bool isSameSong(Song? current, Song song) {
  if (current == null) return false;
  if (song.hash.isNotEmpty && current.hash.isNotEmpty) {
    return current.hash == song.hash;
  }
  return song.id.isNotEmpty && current.id == song.id;
}
