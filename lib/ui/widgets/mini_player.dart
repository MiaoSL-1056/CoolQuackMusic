import 'package:flutter/material.dart';
import '../../core/utils/app_haptics.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../form_factor.dart';
import '../player/player_route.dart';
import 'now_playing_disc.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.player, required this.auth});

  final PlayerController player;
  final AuthController auth;

  static const double podSize = 64;

  static const double ringSize = 64;

  static const double coverSize = 50;

  void _openPlayer(BuildContext context) {
    PlayerPageRoute.open(context, player: player, auth: auth);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;

    if (isLandscape && ThemeController.instance.carModeEnabled) {
      return const SizedBox.shrink();
    }

    if (ThemeController.instance.isCoolQuack) {
      return const SizedBox.shrink();
    }

    return ExcludeSemantics(
      excluding: isDesktopPlatform,
      child: AnimatedBuilder(
        animation: player,
        builder: (context, _) {
          final song = player.currentSong;
          if (song == null) {
            return const SizedBox.shrink();
          }
          return Align(
            alignment: Alignment.bottomRight,

            heightFactor: 1,

            child: Padding(
              padding: EdgeInsets.only(
                right: MediaQuery.paddingOf(context).bottom + 10,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openPlayer(context),
                onLongPress: () {
                  AppHaptics.lightImpact(HapticCategory.transport);
                  player.togglePlay();
                },
                child: Hero(
                  tag: 'coolquack_now_playing_disc',
                  child: NowPlayingDisc(
                    player: player,
                    ringSize: ringSize,
                    coverSize: coverSize,
                    strokeWidth: 3,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class MiniPlayerSlot extends StatelessWidget {
  const MiniPlayerSlot({super.key, required this.player, required this.auth});

  final PlayerController player;
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    if (isDesktopFormFactor) {
      return const SizedBox.shrink();
    }
    return MiniPlayer(player: player, auth: auth);
  }
}
