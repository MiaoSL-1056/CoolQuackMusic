import 'package:flutter/material.dart';

import 'marquee_text.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.focusNode,
    this.autofocus = false,
    this.textInputAction = TextInputAction.search,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.enabled = true,
    this.height = 36.0,
  }) : onTap = null;

  const AppSearchField.tap({
    super.key,
    required this.onTap,
    this.hintText = '搜索歌曲、歌手、专辑',
    this.height = 36.0,
  }) : controller = null,
       focusNode = null,
       autofocus = false,
       textInputAction = TextInputAction.search,
       onChanged = null,
       onSubmitted = null,
       onEditingComplete = null,
       enabled = true;

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final VoidCallback? onTap;
  final bool autofocus;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  final VoidCallback? onEditingComplete;

  final bool enabled;
  final double height;

  bool get isTapMode => controller == null;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  static const double _suffixSlotWidth = 32;

  FocusNode? _internalFocusNode;
  bool _focused = false;
  bool _hasText = false;

  FocusNode get _effectiveFocusNode => widget.focusNode ?? _internalFocusNode!;

  TextEditingController? get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null && !widget.isTapMode) {
      _internalFocusNode = FocusNode();
    }
    if (!widget.isTapMode) {
      _effectiveFocusNode.addListener(_handleFocusChanged);
      _hasText = _controller!.text.isNotEmpty;
      _controller!.addListener(_handleTextChanged);
    }
  }

  @override
  void didUpdateWidget(covariant AppSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isTapMode) return;
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode?.removeListener(_handleFocusChanged);
      if (oldWidget.focusNode == null) {
        _internalFocusNode?.removeListener(_handleFocusChanged);
        _internalFocusNode?.dispose();
        _internalFocusNode = null;
      }
      if (widget.focusNode == null && _internalFocusNode == null) {
        _internalFocusNode = FocusNode();
      }
      _effectiveFocusNode.addListener(_handleFocusChanged);
      _focused = _effectiveFocusNode.hasFocus;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_handleTextChanged);
      _controller?.addListener(_handleTextChanged);
      _handleTextChanged();
    }
  }

  @override
  void dispose() {
    if (!widget.isTapMode) {
      _effectiveFocusNode.removeListener(_handleFocusChanged);
      _controller?.removeListener(_handleTextChanged);
    }
    _internalFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    final focused = _effectiveFocusNode.hasFocus;
    if (focused != _focused && mounted) {
      setState(() => _focused = focused);
    }
  }

  void _handleTextChanged() {
    final hasText = (_controller?.text.isNotEmpty ?? false);
    if (hasText != _hasText && mounted) {
      setState(() => _hasText = hasText);
    }
  }

  void _handleClear() {
    _controller?.clear();

    widget.onChanged?.call('');
    if (_effectiveFocusNode.canRequestFocus) {
      _effectiveFocusNode.requestFocus();
    }
    if (mounted) setState(() => _hasText = false);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bg = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : const Color(0xFFF3F4F6);
    final iconColor = colorScheme.onSurfaceVariant.withValues(
      alpha: isDark ? 0.65 : 0.5,
    );
    final hintColor = colorScheme.onSurfaceVariant.withValues(
      alpha: isDark ? 0.7 : 0.6,
    );
    final textStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: isDark
          ? colorScheme.onSurface.withValues(alpha: 0.92)
          : colorScheme.onSurface,
      fontWeight: FontWeight.w400,
      fontSize: 14,
    );
    final hintStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: hintColor,
      fontWeight: FontWeight.w400,
      fontSize: 14,
    );

    final borderRadius = BorderRadius.circular(widget.height / 2);

    if (widget.isTapMode) {
      return Container(
        height: widget.height,
        decoration: CqSquircleDecoration(color: bg, borderRadius: borderRadius),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: borderRadius,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.search_rounded, size: 16.5, color: iconColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      widget.hintText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hintStyle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: widget.height,
      decoration: CqSquircleDecoration(
        color: bg,
        borderRadius: borderRadius,
        border: _focused
            ? Border.all(
                color: colorScheme.primary.withValues(alpha: 0.65),
                width: 1.3,
              )
            : Border.all(color: Colors.transparent, width: 1),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Icon(Icons.search_rounded, size: 16.5, color: iconColor),
          const SizedBox(width: 6),
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                TextField(
                  controller: _controller,
                  focusNode: _effectiveFocusNode,
                  autofocus: widget.autofocus,
                  enabled: widget.enabled,
                  textInputAction: widget.textInputAction,
                  onChanged: widget.onChanged,
                  onEditingComplete: widget.onEditingComplete,
                  onSubmitted: widget.onSubmitted,
                  textAlignVertical: TextAlignVertical.center,

                  style: (!_focused && _hasText)
                      ? (textStyle ?? const TextStyle()).copyWith(
                          color: Colors.transparent,
                        )
                      : textStyle,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    suffixIcon: _hasText
                        ? IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 28,
                              height: 28,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: isDark
                                  ? colorScheme.onSurface.withValues(
                                      alpha: 0.86,
                                    )
                                  : colorScheme.onSurfaceVariant,
                            ),
                            onPressed: _handleClear,
                          )
                        : const SizedBox(
                            width: _suffixSlotWidth,
                            height: _suffixSlotWidth,
                          ),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: _suffixSlotWidth,
                      minHeight: _suffixSlotWidth,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                if (!_hasText)
                  Positioned.fill(
                    right: _suffixSlotWidth,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          widget.hintText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hintStyle,
                        ),
                      ),
                    ),
                  ),

                if (!_focused)
                  Positioned.fill(
                    right: _suffixSlotWidth,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _controller!,
                          builder: (context, value, _) {
                            if (value.text.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return MarqueeText.text(
                              value.text,
                              style: textStyle,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          if (!_hasText) const SizedBox(width: 12),
        ],
      ),
    );
  }
}
