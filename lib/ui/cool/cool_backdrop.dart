import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import '../widgets/background_crop_view.dart';

/// CoolQuack 全局底色与柔和光斑。
///
/// 页面路由会各自包一层 [CoolBackdrop]，这样透明页面在推入/推出时也有
/// 自己的不透明底，不会把上一层页面透出来造成“两个界面重合”。背景层
/// 不随玻璃开关变化：关闭折射后仍然需要浅色底来显示磨砂玻璃。
///
/// 自定义背景图现在在这里全局绘制；所有 CQ 路由的页面都是透明 Scaffold，
/// 因此首页、我的、设置、关于等页面都会持续看到同一张图。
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
        return DecoratedBox(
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
                  child: ColoredBox(
                    color: coolBackdropScrimColor(
                      Theme.of(context).brightness,
                      tc.backgroundOpacity,
                    ),
                  ),
                ),
              ] else ...[
                // 用户要的白色背景光斑：不再用主题色染色，统一为白色。
                Positioned(
                  top: -120,
                  right: -90,
                  child: _CoolBlob(
                    size: 300,
                    color: Colors.white.withValues(alpha: dark ? .10 : .65),
                  ),
                ),
                Positioned(
                  top: 260,
                  left: -140,
                  child: _CoolBlob(
                    size: 340,
                    color: Colors.white.withValues(alpha: dark ? .08 : .55),
                  ),
                ),
                Positioned(
                  bottom: -160,
                  right: -120,
                  child: _CoolBlob(
                    size: 380,
                    color: Colors.white.withValues(alpha: dark ? .07 : .50),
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

class _CoolBlob extends StatelessWidget {
  const _CoolBlob({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
        child: SizedBox.square(dimension: size),
      ),
    );
  }
}
