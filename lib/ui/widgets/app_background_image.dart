import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import 'background_crop_view.dart';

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
            Positioned.fill(child: ColoredBox(color: scheme.surface)),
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
