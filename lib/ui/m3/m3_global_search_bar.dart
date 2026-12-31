import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'm3_floating_nav_bar.dart';
import '../../controllers/theme_controller.dart';
import '../cool/cool_glass_scope.dart';
import '../cool/cool_theme.dart';
import '../cool/cool_widgets.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class M3GlobalSearchBar extends StatefulWidget {
  const M3GlobalSearchBar.tap({
    super.key,
    this.hintText = '你所寻找的……',
    required this.onTap,
    this.onIdentify,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  }) : controller = null,
       focusNode = null,
       onSubmitted = null,
       onChanged = null,
       autofocus = false,
       _input = false;

  const M3GlobalSearchBar.input({
    super.key,
    this.hintText = '你所寻找的……',
    required this.controller,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
    this.onIdentify,
    this.autofocus = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  }) : onTap = null,
       _input = true;

  final String hintText;
  final VoidCallback? onTap;
  final VoidCallback? onIdentify;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final EdgeInsetsGeometry padding;
  final bool _input;

  @override
  State<M3GlobalSearchBar> createState() => _M3GlobalSearchBarState();
}

class _M3GlobalSearchBarState extends State<M3GlobalSearchBar>
    with SingleTickerProviderStateMixin {
  static const double _liftDistance = 24;

  late final AnimationController _lift = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 260),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _lift,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInOutCubic,
  );

  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_syncText);
    _hasText = widget.controller?.text.isNotEmpty ?? false;
  }

  @override
  void didUpdateWidget(M3GlobalSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_syncText);
      widget.controller?.addListener(_syncText);
    }
    _syncText();
  }

  void _syncText() {
    final has = widget.controller?.text.isNotEmpty ?? false;
    if (has != _hasText && mounted) setState(() => _hasText = has);
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_syncText);
    _lift.dispose();
    super.dispose();
  }

  Future<void> _handleTap() async {
    final handler = widget.onTap;
    if (handler == null) return;

    await _lift.forward();
    if (!mounted) return;
    handler();

    _lift.reverse();
  }

  void _submit() {
    final text = widget.controller?.text.trim() ?? '';
    if (text.isEmpty) return;
    widget.focusNode?.unfocus();
    widget.onSubmitted?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: widget.padding,
      child: AnimatedBuilder(
        animation: _curve,
        builder: (context, child) => Opacity(
          opacity: 1 - .35 * _curve.value,
          child: Transform.translate(
            offset: Offset(0, -_liftDistance * _curve.value),
            child: child,
          ),
        ),
        child: SizedBox(
          height: 48,
          child: _SearchCapsuleSurface(
            scheme: scheme,
            borderPainter: _CapsuleOutlinePainter(
              color: scheme.outlineVariant,
              width: M3FloatingNavBar.borderWidth,
            ),
            child: Row(
              children: [
                if (widget.onIdentify != null) ...[
                  const SizedBox(width: 5),

                  Tooltip(
                    message: '听歌识曲',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onIdentify,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: CqSquircleDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.music_note,
                          size: 22,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ] else
                  const SizedBox(width: 18),

                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget._input ? null : _handleTap,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8, right: 2),
                      child: Align(
                        alignment: Alignment.center,
                        child: widget._input
                            ? TextField(
                                controller: widget.controller,
                                focusNode: widget.focusNode,
                                autofocus: widget.autofocus,
                                textInputAction: TextInputAction.search,

                                textAlignVertical: TextAlignVertical.center,
                                onChanged: widget.onChanged,
                                onSubmitted: (_) => _submit(),
                                cursorColor: scheme.primary,
                                style: textTheme.bodyLarge?.copyWith(
                                  fontSize: 20,
                                  color: scheme.onSurface,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,

                                  contentPadding: EdgeInsets.zero,
                                  hintText: widget.hintText,
                                  hintStyle: textTheme.bodyLarge?.copyWith(
                                    fontSize: 20,
                                    color: scheme.primary,
                                  ),

                                  suffixIcon: SizedBox.square(
                                    dimension: 36,
                                    child: _hasText
                                        ? IconButton(
                                            tooltip: '清除',
                                            padding: EdgeInsets.zero,
                                            onPressed: () =>
                                                widget.controller?.clear(),
                                            icon: Icon(
                                              Icons.close,
                                              size: 18,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              )
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  widget.hintText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodyLarge?.copyWith(
                                    fontSize: 20,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                if (ThemeController.instance.isCoolQuack)
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: IconButton(
                      tooltip: '搜索',
                      padding: EdgeInsets.zero,
                      onPressed: widget._input ? _submit : _handleTap,
                      icon: Icon(
                        Icons.search_rounded,
                        size: 26,
                        color: scheme.primary,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: SizedBox(
                      height: 38,
                      child: FilledButton(
                        onPressed: widget._input ? _submit : _handleTap,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(61, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          shape: const StadiumBorder(),
                          textStyle: textTheme.titleSmall?.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('搜索'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchCapsuleSurface extends StatelessWidget {
  const _SearchCapsuleSurface({
    required this.scheme,
    required this.borderPainter,
    required this.child,
  });

  final ColorScheme scheme;
  final CustomPainter borderPainter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cool = ThemeController.instance.isCoolQuack;
    if (!cool) {
      return CustomPaint(painter: borderPainter, child: child);
    }
    final glass = CqGlassScope.glassEnabledOf(context);
    return GlassContainer(
      useOwnLayer: true,
      allowElevation: false,
      glowIntensity: 0,
      quality: glass ? coolGlassQuality : GlassQuality.minimal,
      height: 48,
      padding: EdgeInsets.zero,
      shape: const LiquidRoundedSuperellipse(borderRadius: 28),
      settings: glass
          ? coolGlassSettings(context)
          : coolFrostedSettings(context),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _CapsuleOutlinePainter extends CustomPainter {
  _CapsuleOutlinePainter({required this.color, required this.width});

  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          width / 2,
          width / 2,
          size.width - width,
          size.height - width,
        ),
        Radius.circular(size.height / 2),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _CapsuleOutlinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.width != width;
}

abstract final class M3Spacing {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;

  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: md);

  static const EdgeInsets pageTop = EdgeInsets.fromLTRB(md, lg, md, 0);

  static const EdgeInsets block = EdgeInsets.fromLTRB(md, md, md, 0);
}
