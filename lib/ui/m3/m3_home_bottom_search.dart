import 'package:flutter/material.dart';
import '../../core/utils/app_haptics.dart';

import '../../controllers/player_controller.dart';
import '../../services/identify_service.dart';
import 'm3_search_capsule.dart';
import '../theme/coolquack_ui.dart';
import '../widgets/artwork.dart';
import '../widgets/now_playing_disc.dart';

/// 首页底部（悬浮底栏之上）的操作区：搜索胶囊。
///
/// 设计稿：搜索胶囊 304×48 位于底栏正上方（y=672，底栏 y=734）。
/// 只在首页出现；「我的」页不显示。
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

  /// 听歌识曲：圆形按钮放在「搜索」按钮左侧（设计稿要求）。
  final VoidCallback? onIdentify;

  final TextEditingController? controller;
  final FocusNode? focusNode;

  /// 需要额外抬高的距离（例如键盘弹出）。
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

/// 右下角圆形唱片：首页底栏与其他页面的悬浮唱片共用同一实现。
///
/// 64px 外圈环形播放进度（主题色加亮）+ 液态玻璃盘 + 旋转封面；
/// 点击进播放器、长按播放/暂停。视觉与交互统一走 [NowPlayingDisc]，
/// 其他页面由 `MiniPlayer` 以同样的 64/64/50 参数挂载，两处不再有差异。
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

  /// 封面直径 = 外径 - 14（64 → 50），与 MiniPlayer.coverSize 一致。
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

/// 封面（圆形裁切，按 cover 铺满正方形）；无封面时给默认封面。
///
/// 注意必须给 Image 一个正方形紧约束：只写 `fit: BoxFit.cover` 但让 Image
/// 自己按原始宽高比布局时，B 站 16:9 横图会先变成一条横带，再被外层
/// ClipOval 裁掉上下，视觉上像被压扁/缺一块。这里固定 `SizedBox.square`
/// 并同时设置 width/height，`BoxFit.cover` 才会真正执行「等比放大铺满 +
/// 居中裁掉两侧」。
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
        // 只指定宽度：高度按原图比例解码，横图不会被拉成正方形。
        cacheWidth: (size * 3).round(),
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return ClipOval(
      child: SizedBox.square(dimension: size, child: image),
    );
  }
}

/// 识曲入口可用性（供首页布局判断）。
bool get identifyEntryAvailable => IdentifyService.isSupported;
