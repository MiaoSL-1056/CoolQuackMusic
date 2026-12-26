import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import '../widgets/background_crop_view.dart';

/// CoolQuack 根视口背景（默认纯色，不画装饰色团）。
///
/// 该层只在 MaterialApp 根 builder 安装一次，页面路由本身保持透明且不重复
/// 包装，因此侧栏位移、路由转场和二级页面都不会带动或遮挡背景。背景层不随
/// 玻璃开关变化：关闭折射后仍然需要浅色底来显示磨砂玻璃。
/// 全局背景图的压暗/压亮层。白天用浅色底，夜间用黑色底；不能像播放页
/// 那样白天也盖黑色，否则整页文字会脏成一片。
Color coolBackdropScrimColor(Brightness brightness, double imageOpacity) {
  final base = brightness == Brightness.dark
      ? Colors.black
      : const Color(0xFFF4F6FB);
  return base.withValues(alpha: 1.0 - imageOpacity.clamp(0.0, 1.0));
}

class CoolBackdrop extends StatelessWidget {
  const CoolBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        final theme = Theme.of(context);
        final tc = ThemeController.instance;
        final dark = theme.brightness == Brightness.dark;
        final imagePath = tc.backgroundImagePath;
        final showImage =
            tc.backgroundEnabled && imagePath != null && imagePath.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: dark ? Colors.black : const Color(0xFFF4F6FB),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (showImage) ...[
                Positioned.fill(
                  child: BackgroundCropView(
                    image: buildBackgroundImageProvider(imagePath),
                    crop: tc.backgroundCrop,
                    errorBuilder: (_) => const SizedBox.shrink(),
                  ),
                ),
                Positioned.fill(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    color: coolBackdropScrimColor(
                      Theme.of(context).brightness,
                      tc.backgroundOpacity,
                    ),
                  ),
                ),
              ],
              child,
            ],
          ),
        );
      },
    );
  }
}
