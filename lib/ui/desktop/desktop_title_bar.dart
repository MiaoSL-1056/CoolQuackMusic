import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../keyboard_focus_guard.dart';
import 'desktop_window_controls.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

const double kDesktopTitleBarHeight = 40;

class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({
    super.key,
    this.player,
    this.onSearch,
    this.controller,
    this.focusNode,
    this.onQueryChanged,
    this.onSubmitted,
    this.onFocusChanged,
    this.onEscape,
    this.onChromeTap,
    this.onOpenIdentify,
  });

  final Object? player;

  final VoidCallback? onSearch;

  final TextEditingController? controller;

  final FocusNode? focusNode;

  final ValueChanged<String>? onQueryChanged;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<bool>? onFocusChanged;

  final VoidCallback? onEscape;

  final VoidCallback? onChromeTap;

  final VoidCallback? onOpenIdentify;

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar> with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _checkMaximized();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _checkMaximized() async {
    try {
      final maximized = await windowManager.isMaximized();
      if (mounted) {
        setState(() => _isMaximized = maximized);
      }
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: kDesktopTitleBarHeight,
      color: colorScheme.surface,
      child: Row(
        children: [
          SizedBox(
            width: 208,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => widget.onChromeTap?.call(),
              child: DragToMoveArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      CqClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.asset(
                          'lib/assets/logo_light.png',
                          width: 24,
                          height: 24,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'CoolQuack',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: _TitleBarDragSpacer(
                    key: const ValueKey('desktop_title_bar_drag_left'),
                    onTap: widget.onChromeTap,
                  ),
                ),
                if (widget.onSearch != null || widget.controller != null)
                  SizedBox(
                    width: 420,
                    child: _TitleBarSearchField(
                      onTapLegacy: widget.onSearch,
                      controller: widget.controller,
                      focusNode: widget.focusNode,
                      onQueryChanged: widget.onQueryChanged,
                      onSubmitted: widget.onSubmitted,
                      onFocusChanged: widget.onFocusChanged,
                      onEscape: widget.onEscape,
                      onOpenIdentify: widget.onOpenIdentify,
                    ),
                  )
                else
                  Expanded(
                    child: _TitleBarDragSpacer(
                      key: const ValueKey('desktop_title_bar_middle'),
                      onTap: widget.onChromeTap,
                    ),
                  ),
                Expanded(
                  child: _TitleBarDragSpacer(
                    key: const ValueKey('desktop_title_bar_drag_right'),
                    onTap: widget.onChromeTap,
                  ),
                ),
              ],
            ),
          ),

          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DesktopWindowCaptionButton(
                icon: Icons.remove_rounded,
                tooltip: '最小化',
                height: kDesktopTitleBarHeight,
                onTap: () async {
                  widget.onChromeTap?.call();
                  try {
                    await windowManager.minimize();
                  } catch (_) {}
                },
              ),
              DesktopWindowCaptionButton(
                icon: _isMaximized
                    ? Icons.filter_none_rounded
                    : Icons.crop_square_rounded,
                tooltip: _isMaximized ? '还原' : '最大化',
                height: kDesktopTitleBarHeight,
                onTap: () async {
                  widget.onChromeTap?.call();
                  try {
                    if (await windowManager.isMaximized()) {
                      await windowManager.unmaximize();
                    } else {
                      await windowManager.maximize();
                    }
                  } catch (_) {}
                },
              ),
              DesktopWindowCaptionButton(
                icon: Icons.close_rounded,
                tooltip: '关闭',
                height: kDesktopTitleBarHeight,
                hoverColor: const Color(0xFFE81123),
                hoverIconColor: Colors.white,
                onTap: () async {
                  try {
                    await windowManager.close();
                  } catch (_) {}
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TitleBarDragSpacer extends StatelessWidget {
  const _TitleBarDragSpacer({super.key, this.onTap});

  final VoidCallback? onTap;

  Future<void> _toggleMaximize() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => onTap?.call(),
      child: DragToMoveArea(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onDoubleTap: _toggleMaximize,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _TitleBarSearchField extends StatefulWidget {
  const _TitleBarSearchField({
    this.onTapLegacy,
    this.controller,
    this.focusNode,
    this.onQueryChanged,
    this.onSubmitted,
    this.onFocusChanged,
    this.onEscape,
    this.onOpenIdentify,
  });

  final VoidCallback? onTapLegacy;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onQueryChanged;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<bool>? onFocusChanged;
  final VoidCallback? onEscape;
  final VoidCallback? onOpenIdentify;

  @override
  State<_TitleBarSearchField> createState() => _TitleBarSearchFieldState();
}

class _TitleBarSearchFieldState extends State<_TitleBarSearchField> {
  var _hovering = false;
  var _focused = false;

  var _imeComposingAtEditingComplete = false;

  bool get _interactive => widget.controller != null;

  @override
  void initState() {
    super.initState();
    widget.focusNode?.addListener(_handleFocus);
  }

  @override
  void didUpdateWidget(covariant _TitleBarSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_handleFocus);
      widget.focusNode?.addListener(_handleFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode?.removeListener(_handleFocus);
    super.dispose();
  }

  void _handleFocus() {
    final focused = widget.focusNode?.hasFocus ?? false;
    if (focused != _focused) {
      setState(() => _focused = focused);
      widget.onFocusChanged?.call(focused);
    }
  }

  void _handleEditingComplete() {
    final composing = isImeComposingActive(
      widget.controller?.value ?? TextEditingValue.empty,
    );
    _imeComposingAtEditingComplete = composing;
    if (!composing) {
      widget.controller?.clearComposing();
      widget.focusNode?.unfocus();
    }
  }

  void _handleSubmitted(String value) {
    if (_imeComposingAtEditingComplete) {
      _imeComposingAtEditingComplete = false;
      return;
    }
    widget.onSubmitted?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final borderColor = _focused
        ? colorScheme.onSurface.withValues(alpha: isDark ? .55 : .38)
        : colorScheme.outlineVariant.withValues(alpha: isDark ? .55 : .40);

    final bg = isDark
        ? colorScheme.surfaceContainerHighest
        : (_hovering ? const Color(0xFFECEEF1) : const Color(0xFFF3F4F6));
    final hintColor = colorScheme.onSurfaceVariant.withValues(
      alpha: isDark ? .7 : .6,
    );

    return SizedBox(
      width: double.infinity,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 30,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: CqSquircleDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 16.5,
                color: colorScheme.onSurfaceVariant.withValues(
                  alpha: isDark ? .65 : .5,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _interactive
                    ? Focus(
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey == LogicalKeyboardKey.escape) {
                            widget.onEscape?.call();
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          key: const ValueKey('desktop_title_bar_search'),
                          controller: widget.controller,
                          focusNode: widget.focusNode,
                          textInputAction: TextInputAction.search,
                          onChanged: widget.onQueryChanged,
                          onEditingComplete: _handleEditingComplete,
                          onSubmitted: _handleSubmitted,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: colorScheme.onSurface,
                          ),
                          decoration: InputDecoration(
                            isDense: true,

                            filled: false,
                            fillColor: Colors.transparent,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: '搜索歌曲、歌手、专辑',
                            hintStyle: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w400,
                              color: hintColor,
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      )
                    : Semantics(
                        button: true,
                        label: '搜索音乐',
                        onTap: widget.onTapLegacy,
                        child: InkWell(
                          key: const ValueKey('desktop_title_bar_search'),
                          onTap: widget.onTapLegacy,
                          excludeFromSemantics: true,
                          borderRadius: BorderRadius.circular(12),
                          splashColor: Colors.transparent,
                          highlightColor: Colors.transparent,
                          hoverColor: Colors.transparent,
                          mouseCursor: SystemMouseCursors.click,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '搜索音乐',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: hintColor,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
              if (!_interactive) ...[
                const SizedBox(width: 6),
                Text(
                  'Ctrl+F',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: .45),
                  ),
                ),
              ],
              if (widget.onOpenIdentify != null) ...[
                const SizedBox(width: 4),
                _DesktopIdentifyButton(onTap: widget.onOpenIdentify!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopIdentifyButton extends StatefulWidget {
  const _DesktopIdentifyButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_DesktopIdentifyButton> createState() => _DesktopIdentifyButtonState();
}

class _DesktopIdentifyButtonState extends State<_DesktopIdentifyButton> {
  var _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Tooltip(
          message: '听歌识曲',
          child: Container(
            width: 22,
            height: 22,
            decoration: CqSquircleDecoration(
              color: _hovering
                  ? colorScheme.onSurface.withValues(alpha: isDark ? .12 : .08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.graphic_eq_rounded,
              size: 15.5,
              color: _hovering
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant.withValues(
                      alpha: isDark ? .8 : .65,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
