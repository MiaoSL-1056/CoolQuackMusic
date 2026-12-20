import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../../controllers/theme_controller.dart';
import '../theme/salt_tokens.dart';

/// 设计稿的搜索胶囊（自带输入能力）。
///
/// 设计稿参数（390×844 画板）：
/// - 胶囊 304×48，`surface` 底、`primary` 3px 描边、圆角 full；
/// - 占位文案「你所寻找的……」20px / w400 / `primary`，左内边距 18；
/// - 左侧 38×38 圆形「♫」入口（在胶囊内部左端）；
/// - 右侧 61×38 实心「搜索」胶囊，`primary` 底 / `onPrimary` 字，16px/w600。
///
/// 行为：未聚焦时整条胶囊是一个「输入框外观」——点任意位置即聚焦并弹出键盘；
/// 输入后左侧出现清除键。回车与「搜索」按钮都提交。
class M3SearchCapsule extends StatefulWidget {
  const M3SearchCapsule({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText = '你所寻找的……',
    required this.onSearch,
    this.onIdentify,
    this.autofocus = false,
    this.margin = const EdgeInsets.only(bottom: 8),
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String> onSearch;
  final VoidCallback? onIdentify;
  final bool autofocus;
  final EdgeInsetsGeometry margin;

  @override
  State<M3SearchCapsule> createState() => M3SearchCapsuleState();
}

class M3SearchCapsuleState extends State<M3SearchCapsule> {
  late TextEditingController _controller;
  late FocusNode _focusNode;
  bool _ownsController = false;
  bool _ownsFocusNode = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? (TextEditingController());
    _ownsController = widget.controller == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _ownsFocusNode = widget.focusNode == null;
    _controller.addListener(_syncText);
    _syncText();
  }

  @override
  void didUpdateWidget(M3SearchCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_syncText);
      if (_ownsController) _controller.dispose();
      _controller = widget.controller ?? TextEditingController();
      _ownsController = widget.controller == null;
      _controller.addListener(_syncText);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      if (_ownsFocusNode) _focusNode.dispose();
      _focusNode = widget.focusNode ?? FocusNode();
      _ownsFocusNode = widget.focusNode == null;
    }
    _syncText();
  }

  void _syncText() {
    final hasText = _controller.text.isNotEmpty;
    if (hasText != _hasText && mounted) setState(() => _hasText = hasText);
  }

  @override
  void dispose() {
    _controller.removeListener(_syncText);
    if (_ownsController) _controller.dispose();
    if (_ownsFocusNode) _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      _focusNode.requestFocus();
      return;
    }
    _focusNode.unfocus();
    widget.onSearch(text);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: widget.margin,
      child: SizedBox(
        height: 48,
        child: Builder(
          builder: (context) {
            final cool = ThemeController.instance.isCoolQuack;
            if (!cool) {
              return CustomPaint(
                painter: _CapsuleBorderPainter(color: scheme.primary, width: 3),
                child: _buildRow(context, scheme),
              );
            }
            final isDark = scheme.brightness == Brightness.dark;
            final radius = BorderRadius.circular(24);
            return ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: SaltTokens.glassBlur, sigmaY: SaltTokens.glassBlur),
                child: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? SaltTokens.glassDarkTint
                        : SaltTokens.glassLightTint,
                    borderRadius: radius,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: isDark ? .16 : .5),
                      width: 1,
                    ),
                  ),
                  child: _buildRow(context, scheme),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context, ColorScheme scheme) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
            children: [
              if (widget.onIdentify != null) ...[
                const SizedBox(width: 5),
                SizedBox.square(
                  dimension: 38,
                  child: IconButton(
                    tooltip: '听歌识曲',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 38,
                      height: 38,
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onIdentify,
                    icon: Icon(
                      Icons.music_note,
                      size: 20,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ] else
                const SizedBox(width: 18),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _focusNode.requestFocus(),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: widget.autofocus,
                      textInputAction: TextInputAction.search,
                      onEditingComplete: _submit,
                      onSubmitted: (_) => _submit(),
                      cursorColor: scheme.primary,
                      style: textTheme.bodyLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w400,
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
                          fontWeight: FontWeight.w400,
                          color: scheme.primary,
                        ),
                        suffixIcon: _hasText
                            ? SizedBox.square(
                                dimension: 36,
                                child: IconButton(
                                  tooltip: '清除',
                                  padding: EdgeInsets.zero,
                                  onPressed: () => _controller.clear(),
                                  icon: Icon(
                                    Icons.close,
                                    size: 18,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              // 设计稿 z2：61×38 实心「搜索」胶囊。
              if (ThemeController.instance.isCoolQuack)
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Image.asset(
                    'lib/assets/coolquack/search.png',
                    width: 48,
                    height: 48,
                    fit: BoxFit.contain,
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: SizedBox(
                    height: 38,
                    child: FilledButton(
                      onPressed: _submit,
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
    );
  }
}

/// 3px 主色胶囊描边（随主题重绘）。
class _CapsuleBorderPainter extends CustomPainter {
  _CapsuleBorderPainter({required this.color, required this.width});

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
  bool shouldRepaint(covariant _CapsuleBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.width != width;
}
