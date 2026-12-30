import 'package:flutter/material.dart';
import '../../core/utils/app_haptics.dart';

import '../../controllers/player_controller.dart';
import '../../services/identify_service.dart';
import 'm3_search_capsule.dart';
import '../theme/coolquack_ui.dart';
import '../widgets/artwork.dart';
import '../widgets/now_playing_disc.dart';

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

  final VoidCallback? onIdentify;

  final TextEditingController? controller;
  final FocusNode? focusNode;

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

class M3DiscWithProgress extends StatelessWidget {
  const M3DiscWithProgress({
    super.key,
    required this.player,
    required this.onTap,
    this.size = 64,
  });

  final PlayerController player;
  final VoidCallback onTap;
  final double size;

  static const double coverInset = 14;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final song = player.currentSong;
        return Semantics(
          button: true,
          label: song == null ? '打开播放器' : '正在播放：${song.title}',
          excludeSemantics: true,
          onTap: onTap,
          onLongPress: song == null ? null : player.togglePlay,
          child: GestureDetector(
            onTap: onTap,
            onLongPress: song == null
                ? null
                : () {
                    AppHaptics.lightImpact(HapticCategory.transport);
                    player.togglePlay();
                  },
            child: SizedBox.square(
              dimension: size,
              child: Hero(
                tag: 'coolquack_now_playing_disc',
                child: NowPlayingDisc(
                  player: player,
                  ringSize: size,
                  coverSize: size - coverInset,
                  strokeWidth: 3,
                  includeSemantics: false,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class CoverWidget extends StatelessWidget {
  const CoverWidget({super.key, required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = CqDefaultCover(size: size, iconSize: size * .4);
    final Widget image;
    if (url == null || url!.isEmpty) {
      image = fallback;
    } else {
      image = RetryableNetworkImage(
        url: url!,
        fit: BoxFit.cover,

        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return ClipOval(
      child: SizedBox.square(dimension: size, child: image),
    );
  }
}

bool get identifyEntryAvailable => IdentifyService.isSupported;
