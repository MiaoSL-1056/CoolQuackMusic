import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../theme/squircle.dart';
import 'm3_home_bottom_search.dart';

class M3FloatingNavBar extends StatefulWidget {
  const M3FloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.player,
    required this.onOpenPlayer,
    this.onDragStateChanged,
    this.onPageProgress,
    this.pageProgress,
    this.pageDragging = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final PlayerController player;
  final VoidCallback onOpenPlayer;

  final ValueChanged<bool>? onDragStateChanged;

  final ValueChanged<double>? onPageProgress;

  final ValueListenable<double>? pageProgress;

  final bool pageDragging;

  static const double height = 64;
  static const double containerRadius = 32;

  static const double borderWidth = 3;
  static const double innerPadding = 4;
  static const double horizontalInset = 24;

  @override
  State<M3FloatingNavBar> createState() => _M3FloatingNavBarState();
}

class _M3FloatingNavBarState extends State<M3FloatingNavBar> {
  bool _dragging = false;

  double _dragStartProgress = 0;

  double _dragProgress = 0;

  double _startX = 0;
  double _half = 1;

  double get _selectedProgress => widget.selectedIndex.toDouble();

  double _fallbackProgress() {
    if (widget.pageProgress != null) return widget.pageProgress!.value;
    if (_dragging) return _dragProgress;
    return _selectedProgress;
  }

  void _onDragStart(DragStartDetails d) {
    _startX = d.localPosition.dx;

    final start = (widget.pageProgress?.value ?? _selectedProgress)
        .clamp(0.0, 1.0)
        .toDouble();
    setState(() {
      _dragging = true;
      _dragStartProgress = start;
      _dragProgress = start;
    });
    widget.onDragStateChanged?.call(true);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final dx = d.localPosition.dx - _startX;

    final p = (_dragStartProgress + dx / _half).clamp(0.0, 1.0).toDouble();
    setState(() => _dragProgress = p);
    widget.onPageProgress?.call(p);
  }

  void _onDragEnd() {
    if (!_dragging) return;
    final p = _dragProgress;
    final moved = (p - _dragStartProgress).abs();

    final target = moved > .12 ? (p >= .5 ? 1 : 0) : _selectedProgress.round();
    setState(() => _dragging = false);
    widget.onDragStateChanged?.call(false);

    widget.onSelected(target);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        M3FloatingNavBar.horizontalInset,
        0,
        M3FloatingNavBar.horizontalInset,
        26 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _half = constraints.maxWidth / 2;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: (_) => _onDragEnd(),
                  onHorizontalDragCancel: _onDragEnd,
                  onTapUp: (d) {
                    final i = d.localPosition.dx < _half ? 0 : 1;
                    widget.onSelected(i);
                  },
                  child: _NavBarSurface(
                    scheme: scheme,
                    child: _buildTrack(scheme),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 16),

          M3DiscWithProgress(
            player: widget.player,
            onTap: widget.onOpenPlayer,
            size: M3FloatingNavBar.height,
          ),
        ],
      ),
    );
  }

  Widget _buildTrack(ColorScheme scheme) {
    final listener = widget.pageProgress;
    if (listener != null) {
      return ValueListenableBuilder<double>(
        valueListenable: listener,
        builder: (context, progress, _) => _buildTrackContent(scheme, progress),
      );
    }
    return _buildTrackContent(scheme, _fallbackProgress());
  }

  Widget _buildTrackContent(ColorScheme scheme, double progress) {
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: _SelectedPill(
              progress: progress,
              dragging: _dragging || widget.pageDragging,
              color: scheme.primary,
              radius:
                  M3FloatingNavBar.containerRadius -
                  M3FloatingNavBar.borderWidth -
                  M3FloatingNavBar.innerPadding,
            ),
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < 2; i++)
              Expanded(
                child: _NavItem(
                  label: i == 0 ? '首页' : '我的',
                  icon: ThemeController.instance.isCoolQuack
                      ? (i == 0 ? LucideIcons.home : LucideIcons.user)
                      : (i == 0 ? Icons.home_outlined : Icons.person_outline),

                  weight: i == 0
                      ? (1 - progress).clamp(0.0, 1.0).toDouble()
                      : progress.clamp(0.0, 1.0).toDouble(),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _NavBarSurface extends StatelessWidget {
  const _NavBarSurface({required this.scheme, required this.child});

  final ColorScheme scheme;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cool = ThemeController.instance.isCoolQuack;
    final isDark = scheme.brightness == Brightness.dark;
    final innerRadius = BorderRadius.circular(
      M3FloatingNavBar.containerRadius -
          M3FloatingNavBar.borderWidth -
          M3FloatingNavBar.innerPadding,
    );

    if (cool) {
      return GlassContainer(
        useOwnLayer: true,
        allowElevation: true,
        glowIntensity: .35,
        height: M3FloatingNavBar.height,
        padding: EdgeInsets.zero,
        shape: const LiquidRoundedSuperellipse(
          borderRadius: M3FloatingNavBar.containerRadius,
        ),
        color: isDark
            ? Colors.white.withValues(alpha: .10)
            : Colors.white.withValues(alpha: .14),
        settings: const LiquidGlassSettings(
          thickness: 24,
          blur: 10,
          saturation: 1.6,
          chromaticAberration: .01,
          lightIntensity: .5,
          shadowElevation: 1.0,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(M3FloatingNavBar.innerPadding),

          child: ClipPath(
            clipper: ShapeBorderClipper(
              shape: RoundedSuperellipseBorder(borderRadius: innerRadius),
            ),
            child: child,
          ),
        ),
      );
    }
    return Container(
      height: M3FloatingNavBar.height,
      padding: const EdgeInsets.all(M3FloatingNavBar.innerPadding),
      decoration: ShapeDecoration(
        color: scheme.surface,
        shape: squircle(
          M3FloatingNavBar.containerRadius,
          side: BorderSide(
            color: scheme.outlineVariant,
            width: M3FloatingNavBar.borderWidth,
          ),
        ),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(
          shape: squircle(
            M3FloatingNavBar.containerRadius -
                M3FloatingNavBar.borderWidth -
                M3FloatingNavBar.innerPadding,
          ),
        ),
        child: child,
      ),
    );
  }
}

class _SelectedPill extends StatelessWidget {
  const _SelectedPill({
    required this.progress,
    required this.dragging,
    required this.color,
    required this.radius,
  });

  final double progress;

  final bool dragging;

  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final half = c.maxWidth / 2;
        final t = progress.clamp(0.0, 1.0).toDouble();

        final stretch = (dragging ? .18 : .22) * math.sin(math.pi * t);
        final width = half * (1 + stretch);
        final center = (progress + .5) * half;
        final left = center - width / 2;
        return Stack(
          children: [
            Positioned(
              left: left,
              top: 0,
              width: width,
              height: c.maxHeight,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: color,
                  shape: squircle(radius),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.weight,
  });

  final String label;
  final IconData icon;

  final double weight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final w = weight.clamp(0.0, 1.0).toDouble();
    final fg = Color.lerp(scheme.primary, scheme.onPrimary, w)!;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24 + 2 * w, color: fg),
          if (w > 0.001)
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.white,
                  Colors.white,
                  w >= 0.999 ? Colors.white : Colors.transparent,
                ],
                stops: [0.0, w >= 0.999 ? 1.0 : 0.82, 1.0],
              ).createShader(bounds),
              child: ClipRect(
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: w,
                  child: Opacity(
                    opacity: w,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: textTheme.titleMedium?.copyWith(
                          fontSize: 18 + 2 * w,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
