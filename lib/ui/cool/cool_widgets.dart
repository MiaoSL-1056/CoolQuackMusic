import 'package:flutter/material.dart';
import '../../services/screen_corner_service.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/utils/app_haptics.dart';
import 'cool_glass_scope.dart';
import '../../models/music_models.dart' show Song;
import '../theme/squircle.dart';
import '../widgets/artwork.dart';
import 'cool_theme.dart';

class CoolPress extends StatefulWidget {
  const CoolPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = .96,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<CoolPress> createState() => _CoolPressState();
}

class _CoolPressState extends State<CoolPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  void _to(double v) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.value = v;
      return;
    }
    _c.animateWith(SpringSimulation(GlassSpring.snappy(), _c.value, v, 0));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _to(widget.scale),
      onPointerUp: (_) => _to(1),
      onPointerCancel: (_) => _to(1),
      child: ScaleTransition(
        scale: _c,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap == null
              ? null
              : () {
                  AppHaptics.lightImpact(HapticCategory.control);
                  widget.onTap!.call();
                },
          onLongPress: widget.onLongPress == null
              ? null
              : () {
                  AppHaptics.mediumImpact(HapticCategory.control);
                  widget.onLongPress!.call();
                },
          child: widget.child,
        ),
      ),
    );
  }
}

class CoolCard extends StatelessWidget {
  const CoolCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 26,
    this.color,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final card = Container(
      decoration: ShapeDecoration(
        color:
            color ??
            (dark ? CoolPalette.darkSurface : CoolPalette.lightSurface),
        shape: squircle(
          radius,
          side: BorderSide(color: scheme.onSurface.withValues(alpha: .05)),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .34 : .06),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: padding,
      child: child,
    );
    if (onTap == null && onLongPress == null) return card;
    return CoolPress(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: .97,
      child: card,
    );
  }
}

LiquidGlassSettings coolGlassSettings(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return LiquidGlassSettings(
    thickness: 15,
    blur: .45,

    frost: 1.0,
    frostOpacity: dark ? .26 : .19,
    frostClamp: 0,
    glassColor: Colors.white.withValues(alpha: dark ? .07 : .12),
    refractiveIndex: 1.17,
    saturation: 2.1,
    chromaticAberration: 0,
    fresnelStrength: 0,
    lightIntensity: 0,
    rimLight: 0,
    rimShade: 0,
    edgeAbsorption: 0,
    glowIntensity: 0,
    shadowElevation: 0,
    shadow: const [],
  );
}

LiquidGlassSettings coolGlassSmallSettings(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return LiquidGlassSettings(
    thickness: 11,
    blur: .35,
    frost: .3,
    frostOpacity: dark ? .10 : .06,
    frostClamp: 0,
    glassColor: Colors.white.withValues(alpha: dark ? .07 : .12),
    refractiveIndex: 1.13,
    saturation: 1.9,
    chromaticAberration: 0,
    fresnelStrength: 0,
    lightIntensity: 0,
    rimLight: 0,
    rimShade: 0,
    edgeAbsorption: 0,
    glowIntensity: 0,
    shadowElevation: 0,
    shadow: const [],
  );
}

LiquidGlassSettings coolGlassSheetSettings(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  return LiquidGlassSettings(
    thickness: 17,
    blur: 1.0,
    frost: 1.4,
    frostOpacity: dark ? .40 : .30,
    frostClamp: 0,
    glassColor: scheme.surface.withValues(alpha: dark ? .60 : .68),
    refractiveIndex: 1.19,
    saturation: 2.1,
    chromaticAberration: 0,
    fresnelStrength: 0,
    lightIntensity: 0,
    rimLight: 0,
    rimShade: 0,
    edgeAbsorption: 0,
    glowIntensity: 0,
    shadowElevation: 0,
    shadow: const [],
  );
}

LiquidGlassSettings coolFrostedSettings(
  BuildContext context, {
  bool sheet = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  return LiquidGlassSettings(
    thickness: 0,
    blur: sheet ? 14 : 9,
    frost: 0,
    frostOpacity: 0,
    frostClamp: 0,
    glassColor: scheme.surface.withValues(alpha: dark ? .44 : .62),
    refractiveIndex: 1.2,
    saturation: 1.15,
    chromaticAberration: 0,
    fresnelStrength: 0,
    lightIntensity: 0,
    rimLight: 0,
    rimShade: 0,
    edgeAbsorption: 0,
    glowIntensity: 0,
    shadowElevation: 0,
    shadow: const [],
  );
}

LiquidGlassSettings coolGlassScrollSettings(
  BuildContext context, {
  bool bar = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final dark = scheme.brightness == Brightness.dark;
  return LiquidGlassSettings(
    thickness: 0,
    blur: bar ? 14 : 9,
    frost: 0,
    frostOpacity: 0,
    frostClamp: 0,
    glassColor: scheme.surface.withValues(
      alpha: bar ? (dark ? .52 : .68) : (dark ? .36 : .54),
    ),
    refractiveIndex: 1.0,
    saturation: 1.2,
    chromaticAberration: 0,
    fresnelStrength: 0,
    lightIntensity: 0,
    rimLight: 0,
    rimShade: 0,
    edgeAbsorption: 0,
    glowIntensity: 0,
    shadowElevation: 0,
    shadow: const [],
  );
}

class CoolGlassPanel extends StatelessWidget {
  const CoolGlassPanel({
    super.key,
    required this.child,
    this.height,
    this.radius = 28,
    this.padding = EdgeInsets.zero,
    this.scrollSafe = false,
  });

  final Widget child;
  final double? height;
  final double radius;
  final EdgeInsetsGeometry padding;

  final bool scrollSafe;

  @override
  Widget build(BuildContext context) {
    final glass = CqGlassScope.glassEnabledOf(context);
    final premium = glass && !scrollSafe;
    return GlassContainer(
      useOwnLayer: true,
      allowElevation: false,
      glowIntensity: 0,
      quality: premium ? coolGlassQuality : GlassQuality.minimal,
      settings: premium
          ? coolGlassSettings(context)
          : glass
          ? coolGlassScrollSettings(context)
          : coolFrostedSettings(context),
      height: height,
      padding: EdgeInsets.zero,
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class CoolGlassSheet extends StatelessWidget {
  const CoolGlassSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.only(top: 22),
      child: child,
    );
    final glass = CqGlassScope.glassEnabledOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: ValueListenableBuilder<double>(
        valueListenable: ScreenCornerService.instance.sheetRadius,
        builder: (context, radius, _) => GlassContainer(
          useOwnLayer: true,
          quality: glass ? coolGlassQuality : GlassQuality.minimal,
          glowIntensity: 0,
          settings: glass
              ? coolGlassSheetSettings(context)
              : coolFrostedSettings(context, sheet: true),
          shape: LiquidRoundedSuperellipse(borderRadius: radius),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );
  }
}

class CoolFrostedBar extends StatelessWidget {
  const CoolFrostedBar({super.key, required this.child, this.radius = 0});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final glass = CqGlassScope.glassEnabledOf(context);

    return GlassContainer(
      useOwnLayer: true,
      allowElevation: false,
      glowIntensity: 0,
      quality: GlassQuality.minimal,
      settings: glass
          ? coolGlassScrollSettings(context, bar: true)
          : coolFrostedSettings(context, sheet: true),
      shape: LiquidRoundedRectangle(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class CoolGlassIconButton extends StatelessWidget {
  const CoolGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.semanticLabel,
    this.size = 44,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (!CqGlassScope.glassEnabledOf(context)) {
      return Semantics(
        label: semanticLabel,
        button: true,
        child: GlassContainer(
          useOwnLayer: true,
          allowElevation: false,
          quality: GlassQuality.minimal,
          settings: coolFrostedSettings(context),
          width: size,
          height: size,
          shape: const LiquidOval(),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed == null
                  ? null
                  : () {
                      AppHaptics.lightImpact(HapticCategory.control);
                      onPressed!.call();
                    },
              child: Icon(icon, size: 21, color: scheme.onSurface),
            ),
          ),
        ),
      );
    }
    return GlassIconButton(
      icon: Icon(icon, size: 21),
      onPressed: onPressed == null
          ? null
          : () {
              AppHaptics.lightImpact(HapticCategory.control);
              onPressed!.call();
            },
      size: size,
      useOwnLayer: true,
      semanticLabel: semanticLabel,
      iconColor: scheme.onSurface,
      color: Colors.transparent,
      settings: coolGlassSmallSettings(context),
      quality: coolGlassButtonQuality,
      interactionScale: .92,
    );
  }
}

class CoolSectionTitle extends StatelessWidget {
  const CoolSectionTitle({
    super.key,
    required this.title,
    this.trailing,
    this.subtitle,
  });

  final String title;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    letterSpacing: -.2,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class CoolSongRow extends StatelessWidget {
  const CoolSongRow({
    super.key,
    required this.song,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.coverSize = 48,
    this.showCover = true,
    this.active = false,
  });

  final Song song;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;
  final double coverSize;
  final bool showCover;

  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CoolPress(
      onTap: onTap,
      onLongPress: onLongPress,
      scale: .98,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
        child: Row(
          children: [
            if (showCover) ...[
              ClipPath(
                clipper: ShapeBorderClipper(shape: squircle(coverSize * .36)),
                child: Artwork(
                  url: song.coverUrl,
                  size: coverSize,
                  borderRadius: 0,
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: active ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class CoolPill extends StatelessWidget {
  const CoolPill({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? Colors.white : scheme.onSurface;
    return CoolPress(
      onTap: onTap,
      scale: .94,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: ShapeDecoration(
          color: selected
              ? scheme.primary
              : scheme.onSurface.withValues(alpha: .07),
          shape: squircle(20, side: BorderSide.none),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CoolEmpty extends StatelessWidget {
  const CoolEmpty({super.key, required this.message, this.icon});

  final String message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon ?? Icons.music_note_rounded,
              size: 38,
              color: scheme.onSurfaceVariant.withValues(alpha: .5),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class CqSearchGlyph extends StatelessWidget {
  const CqSearchGlyph({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _CqSearchPainter(color),
    );
  }
}

class _CqSearchPainter extends CustomPainter {
  _CqSearchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.088;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final radius = size.width * 0.29;
    final center = Offset(size.width * 0.425, size.height * 0.425);
    canvas.drawCircle(center, radius, paint);
    final start = center + Offset(radius * .70, radius * .70);
    canvas.drawLine(
      start,
      Offset(size.width * .865, size.height * .865),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CqSearchPainter oldDelegate) =>
      oldDelegate.color != color;
}
