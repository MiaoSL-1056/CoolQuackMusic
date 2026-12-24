import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import 'background_crop_view.dart';

/// MD3 页面级全局背景图：由页面转场 Builder 包在每个路由外，避免把背景
/// 放在 Navigator 外层时透明页面互相透出。无图时只提供当前主题的表面底。
class AppBackgroundImage extends StatelessWidget {
  const AppBackgroundImage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final tc = ThemeController.instance;
        final path = tc.backgroundImagePath;
        final showImage =
            tc.backgroundEnabled && path != null && path.isNotEmpty;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: ColoredBox(color: scheme.surface),
            ),
            if (showImage) ...[
              Positioned.fill(
                child: BackgroundCropView(
                  image: buildBackgroundImageProvider(path),
                  crop: tc.backgroundCrop,
                  errorBuilder: (_) => const SizedBox.shrink(),
                ),
              ),
              Positioned.fill(
                child: ColoredBox(
                  color: scheme.surface.withValues(
                    alpha: 1.0 - tc.backgroundOpacity,
                  ),
                ),
              ),
            ],
            child,
          ],
        );
      },
    );
  }
}

/// 把任意原生页面转场包一层 [AppBackgroundImage]，并在图片开启时保证
/// MD3 各路由自带不透明背景，避免新页面透明时露出旧页面。
class AppBackgroundPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppBackgroundPageTransitionsBuilder(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      AppBackgroundImage(child: child),
    );
  }
}

/// 与 Flutter 各平台默认转场一致，唯一差异是包了全局背景图。
const PageTransitionsTheme appBackgroundPageTransitionsTheme =
    PageTransitionsTheme(
      builders: {
        TargetPlatform.android: AppBackgroundPageTransitionsBuilder(
          PredictiveBackPageTransitionsBuilder(),
        ),
        TargetPlatform.iOS: AppBackgroundPageTransitionsBuilder(
          CupertinoPageTransitionsBuilder(),
        ),
        TargetPlatform.macOS: AppBackgroundPageTransitionsBuilder(
          CupertinoPageTransitionsBuilder(),
        ),
        TargetPlatform.windows: AppBackgroundPageTransitionsBuilder(
          ZoomPageTransitionsBuilder(),
        ),
        TargetPlatform.linux: AppBackgroundPageTransitionsBuilder(
          ZoomPageTransitionsBuilder(),
        ),
      },
    );
