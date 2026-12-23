import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../controllers/theme_controller.dart';
import '../cool/cool_glass_scope.dart';
import '../cool/cool_theme.dart';
import '../cool/cool_widgets.dart';

/// 「定位到当前播放」圆形悬浮按钮（歌单/列表页右下角）。
///
/// 纯外观组件：可见性与点击行为由宿主页面控制。圆形（[CircleBorder]），
/// 配色走主题 token（surfaceContainerHigh + 阴影），悬停/长按显示
/// Tooltip，语义标签「定位到当前播放」（桌面 hover 与读屏均可感知）。
class LocateCurrentSongButton extends StatelessWidget {
  const LocateCurrentSongButton({
    super.key,
    required this.onPressed,
    this.size = 52,
  });

  /// 定位按钮尺寸（比唱片略小，默认 52）。
  final double size;

  /// 定位到当前播放歌曲；进行中时宿主可传 null 禁用。
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (ThemeController.instance.isCoolQuack) {
      final glass = CqGlassScope.glassEnabledOf(context);
      return Semantics(
        label: '定位到当前播放',
        button: true,
        child: Tooltip(
          message: '定位到当前播放',
          child: GlassContainer(
            useOwnLayer: true,
            quality: glass ? coolGlassButtonQuality : GlassQuality.minimal,
            glowIntensity: 0,
            settings: glass
                ? coolGlassSmallSettings(context)
                : coolFrostedSettings(context),
            shape: const LiquidOval(),
            clipBehavior: Clip.antiAlias,
            width: size,
            height: size,
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPressed,
                mouseCursor: SystemMouseCursors.click,
                child: Icon(
                  Icons.my_location_rounded,
                  size: size * .44,
                  color: colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: '定位到当前播放',
      button: true,
      child: Tooltip(
        message: '定位到当前播放',
        child: Material(
          color: colorScheme.surfaceContainerHigh,
          shape: const CircleBorder(),
          elevation: 3,
          shadowColor: Colors.black.withValues(alpha: .25),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            mouseCursor: SystemMouseCursors.click,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                Icons.my_location_rounded,
                size: size * .46,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
