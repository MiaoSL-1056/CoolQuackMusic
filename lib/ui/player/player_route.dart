import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../form_factor.dart';
import '../pages/player_page.dart';

class PlayerPageRoute<T> extends PageRouteBuilder<T> {
  PlayerPageRoute({required WidgetBuilder builder, this.origin, super.settings})
    : super(
        opaque: false,
        barrierColor: Colors.black45,
        barrierDismissible: false,
        pageBuilder: (context, animation, secondaryAnimation) =>
            builder(context),
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 220),
      );

  final Rect? origin;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      return child;
    }
    final isCq = ThemeController.instance.isCoolQuack;
    final screen = MediaQuery.sizeOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final from =
        origin ??
        Rect.fromLTWH(
          12,
          screen.height - bottomInset - 12 - 64,
          screen.width - 24,
          64,
        );
    final to = Offset.zero & screen;
    final position = PlayerSlidePosition(animation, revealOnForward: isCq);

    return AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final reveal =
            isCq && animation.status != AnimationStatus.reverse && t < 0.999;
        CustomClipper<Path>? clipper;
        if (reveal) {
          final eased = Curves.easeOutCubic.transform(t);
          final rect = Rect.lerp(from, to, eased)!;
          clipper = _CqCapsuleRevealClipper(
            rect: rect,
            radius: 32 * (1 - eased),
          );
        }
        return ClipPath(
          clipper: clipper,
          child: SlideTransition(
            key: const ValueKey('player-route-slide'),
            position: position,
            child: child,
          ),
        );
      },
    );
  }

  void primeDismissFromDrag(double progress) {
    final c = controller;
    if (c == null) return;
    final value = PlayerSlidePosition.valueForDismissProgress(progress);

    c.value = value <= 0.0 ? 0.001 : value;
  }

  static Future<T?> open<T>(
    BuildContext context, {
    required PlayerController player,
    required AuthController auth,
    Rect? origin,
  }) {
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final isCarMode = ThemeController.instance.carModeEnabled;

    final navigator = ThemeController.instance.isCoolQuack
        ? Navigator.of(context, rootNavigator: true)
        : Navigator.of(context);

    if (isDesktopFormFactor || (landscape && isCarMode)) {
      return navigator.push<T>(
        DesktopPlayerPageRoute<T>(
          builder: (_) => PlayerPage(player: player, auth: auth),
        ),
      );
    }
    return navigator.push<T>(
      PlayerPageRoute(
        origin: origin,
        builder: (_) => PlayerPage(player: player, auth: auth),
      ),
    );
  }
}

class PlayerSlidePosition extends Animation<Offset>
    with AnimationWithParentMixin<double> {
  PlayerSlidePosition(this.parent, {this.revealOnForward = false});

  @override
  final Animation<double> parent;

  final bool revealOnForward;

  static double dismissOffsetForValue(double t) {
    final clamped = t.clamp(0.0, 1.0);
    return 1.0 - clamped * clamped;
  }

  static double valueForDismissProgress(double progress) {
    final target = progress.clamp(0.0, 1.0);

    return math.sqrt((1.0 - target).clamp(0.0, 1.0));
  }

  @override
  Offset get value {
    final t = parent.value.clamp(0.0, 1.0);
    final reverse = parent.status == AnimationStatus.reverse;
    if (revealOnForward && !reverse) return Offset.zero;
    final dy = reverse
        ? dismissOffsetForValue(t)
        : 1.0 - Curves.easeOutCubic.transform(t);
    return Offset(0, dy);
  }
}

class _CqCapsuleRevealClipper extends CustomClipper<Path> {
  const _CqCapsuleRevealClipper({required this.rect, required this.radius});

  final Rect rect;
  final double radius;

  @override
  Path getClip(Size size) {
    final rounded = rect.shift(Offset.zero);
    return Path()..addRRect(
      RRect.fromRectAndRadius(
        rounded,
        Radius.circular(radius.clamp(0.0, 32.0)),
      ),
    );
  }

  @override
  bool shouldReclip(_CqCapsuleRevealClipper oldClipper) =>
      oldClipper.rect != rect || oldClipper.radius != radius;
}

class DesktopPlayerPageRoute<T> extends MaterialPageRoute<T> {
  DesktopPlayerPageRoute({required super.builder});

  void primeDismissFromDrag(double progress) {
    final c = controller;
    if (c == null) return;
    final value = 1.0 - progress.clamp(0.0, 1.0);
    c.value = value <= 0.0 ? 0.001 : value;
  }
}

bool popPlayerRouteIfTop(BuildContext context) {
  final rootNav = Navigator.of(context, rootNavigator: true);
  var topIsPlayer = false;

  rootNav.popUntil((route) {
    topIsPlayer = route is PlayerPageRoute || route is DesktopPlayerPageRoute;
    return true;
  });
  if (topIsPlayer) {
    rootNav.pop();
  }
  return topIsPlayer;
}
