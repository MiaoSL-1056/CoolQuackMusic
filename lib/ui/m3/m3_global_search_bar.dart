import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'm3_floating_nav_bar.dart';
import '../../controllers/theme_controller.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// 全局搜索框（唯一实现，全站复用）。
///
/// 视觉与首页完全一致（设计稿）：
/// - 胶囊 48 高，`surface` 底 + `primary` 3px 描边，圆角 full；
/// - 占位文案 20px / w400 / `primary`（如「你所寻找的……」）；
/// - 左侧 38dp 圆形「♫」入口（可选，需要识曲）；
/// - 右侧 61×38 实心「搜索」胶囊，16px/w600。
///
/// 交互：
/// - [M3GlobalSearchBar.tap] 只做「点击入口」：点按触发 [onTap]，并把自身
///   向上抬起 24dp 再淡出（见 [M3SearchLaunchOverlay]），返回时复位；
/// - [M3GlobalSearchBar.input] 是可输入形态（搜索页内使用）。
class M3GlobalSearchBar extends StatefulWidget {
  const M3GlobalSearchBar.tap({
    super.key,
    this.hintText = '你所寻找的……',
    required this.onTap,
    this.onIdentify,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  })  : controller = null,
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
  })  : onTap = null,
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
  /// 点击上移的位移（负值=向上）。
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

  bool _ownsController = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget._input && widget.controller == null;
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
    // 先上移淡出，动画结束后再进搜索页，避免「闪一下才跳」。
    await _lift.forward();
    if (!mounted) return;
    handler();
    // 返回后复位（下一帧起恢复原位）。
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
                  // 圆形主题色底 + 内部音符与弯声波（听歌识曲，非搜索按钮）。
                  GestureDetector(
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
                ] else
                  const SizedBox(width: 18),

                Expanded(
                  child: GestureDetector(
                    // 无水波纹：入口形态点按只做上移动画 + 跳转。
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
                                // 文字在输入区内垂直居中（修「输入文字偏上」）。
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
                                  // 文字垂直居中：交给 textAlignVertical，
                                  // 不再用固定 contentPadding（会因字高不同偏上）。
                                  contentPadding: EdgeInsets.zero,
                                  hintText: widget.hintText,
                                  hintStyle: textTheme.bodyLarge?.copyWith(
                                    fontSize: 20,
                                    color: scheme.primary,
                                  ),
                                  suffixIcon: _hasText
                                      ? SizedBox.square(
                                          dimension: 36,
                                          child: IconButton(
                                            tooltip: '清除',
                                            padding: EdgeInsets.zero,
                                            onPressed: () =>
                                                widget.controller?.clear(),
                                            icon: Icon(
                                              Icons.close,
                                              size: 18,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        )
                                      : null,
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
                  // CoolQuack：与左侧识曲按钮对称的 38px 圆形搜索按钮，
                  // 主题色圆边框，离边框留 5px，不压住输入框。
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget._input ? _submit : _handleTap,
                      child: Container(
                        width: 38,
                        height: 38,
                        padding: const EdgeInsets.all(2),
                        decoration: CqSquircleDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.primary, width: 2),
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            'lib/assets/coolquack/search.png',
                            fit: BoxFit.cover,
                          ),
                        ),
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

/// 搜索框表面：CoolQuack 为主题色/白色半透明液态玻璃 + 背景模糊，
/// 默认主题保持透明底 + 描边。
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
    final isDark = scheme.brightness == Brightness.dark;
    return GlassContainer(
      useOwnLayer: true,
      allowElevation: true,
      glowIntensity: .35,
      height: 48,
      padding: EdgeInsets.zero,
      shape: const LiquidRoundedSuperellipse(borderRadius: 24),
      color: isDark
          ? Colors.white.withValues(alpha: .10)
          : Colors.white.withValues(alpha: .14),
      settings: const LiquidGlassSettings(
        thickness: 20,
        blur: 10,
        saturation: 1.6,
        chromaticAberration: .01,
        lightIntensity: .5,
        shadowElevation: 1.0,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// 3px 主色胶囊描边（随主题重绘）。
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

/// 全局间距规范（8dp 基准）。
///
/// 全站间距只从这里取值，避免「贴边 / 太挤 / 左右不对称」：
/// - [xs] 8：同一组内元素之间；
/// - [md] 16：页面左右边距、区块之间；
/// - [lg] 24：大区块之间、页面顶部。
/// 全局间距规范：8dp 基准（8 / 16 / 24），左右对称。
abstract final class M3Spacing {
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;

  /// 页面左右统一内边距（左右对称）。
  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: md);

  /// 页面左右 + 顶部。
  static const EdgeInsets pageTop = EdgeInsets.fromLTRB(md, lg, md, 0);

  /// 内容区块之间。
  static const EdgeInsets block = EdgeInsets.fromLTRB(md, md, md, 0);
}
