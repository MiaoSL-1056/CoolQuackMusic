import 'package:flutter/material.dart';
import '../../core/utils/app_haptics.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../form_factor.dart';
import '../player/player_route.dart';
import 'now_playing_disc.dart';

/// 详情页等页面右下角的悬浮唱片（与首页底栏唱片同款 64px）。
///
/// 只保留一个圆盘：外圈环形播放进度 + 内嵌液态玻璃盘与旋转封面；点击进
/// 播放页、长按播放/暂停。
///
/// 与首页底栏 [M3DiscWithProgress] 共用 [NowPlayingDisc]：尺寸、进度环颜色、
/// 液态玻璃底与封面裁切完全一致。定位在右下角，右侧留 16px（底部间距由
/// 各页面按安全区传入的 `bottom` 决定）。
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.player, required this.auth});

  final PlayerController player;
  final AuthController auth;

  /// 悬浮唱片外径（与首页底栏唱片一致 64）。
  static const double podSize = 64;

  /// 外圈进度环直径（与盘体同宽，贴合外缘）。
  static const double ringSize = 64;

  /// 内部旋转封面直径（64 盘体 → 58 玻璃盘 → 50 封面）。
  static const double coverSize = 50;

  void _openPlayer(BuildContext context) {
    PlayerPageRoute.open(context, player: player, auth: auth);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    // 仅车机模式隐藏（由左侧播放面板替代）；普通横屏仍显示。
    if (isLandscape && ThemeController.instance.carModeEnabled) {
      return const SizedBox.shrink();
    }
    // CQ 使用壳层常驻的播放控制框，不再在二级页面右下角悬挂圆唱片。
    if (ThemeController.instance.isCoolQuack) {
      return const SizedBox.shrink();
    }

    // 高频响应 player 更新，仅桌面 Windows 排除语义树
    // （AXTree 竞态）；移动端保留 TalkBack 可读。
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
            // heightFactor: 1 —— 调用方常把它放进 Positioned 的宽松高度
            // 约束里；不收缩的话本组件会撑满整屏，点击热区与定位都会错。
            heightFactor: 1,
            // 右边距 = 下边距（挂载页统一 bottomInset + 10），唱片向左收。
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

/// 悬浮唱片的挂载点：统一门控「桌面形态不挂载」。
///
/// 桌面形态（Windows/macOS/Linux）内容区底部常驻 `DesktopPlayerBar`，
/// 详情页再挂 [MiniPlayer] 会在同一竖排叠出上下两条播放栏，而 PC 上只应
/// 保留底部那一条。判定收敛到本组件，页面只管挂载、无需各自重复写
/// `if (!isDesktopFormFactor)`（散落判断易漏改，正是本次问题的成因）。
///
/// 移动端/车机形态（`isDesktopFormFactor == false`）渲染结果与直接挂
/// [MiniPlayer] 完全一致，行为零变化。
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
