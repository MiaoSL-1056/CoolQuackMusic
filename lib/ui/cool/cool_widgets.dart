import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../controllers/theme_controller.dart';
import '../../core/utils/app_haptics.dart';
import 'cool_glass_scope.dart';
import '../../models/music_models.dart' show Song;
import '../theme/squircle.dart';
import '../widgets/artwork.dart';
import 'cool_theme.dart';

/// 弹簧按压：按下缩小、松手按 snappy 弹簧回弹（与触摸绑定）。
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
    // 系统「减弱动效」：不做弹簧，直接落位。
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

/// 实心 squircle 卡片（内容层，不用玻璃）。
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

/// CQ 玻璃光学参数：不要白色边缘高光/灰色暗边，靠高饱和折射下方
/// 物体颜色产生层次；加一点磨砂避免完全透明。
LiquidGlassSettings coolGlassSettings(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return LiquidGlassSettings(
    // 背景文字在边缘被拉得太夸张会显得不自然；保留折射但降低厚度/折射率。
    thickness: 15,
    blur: .45,
    // 只留很薄的一层磨砂云，避免下方文字被拉出大块灰边。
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

/// 悬浮顶栏专用玻璃：不铺白色填充（glassColor 透明、frost 关闭），只保留
/// 折射与轻微饱和。设置/关于等页面的顶栏下方是浅色背景时，白色填充会
/// 像一块白板挡在玻璃下；顶栏应该只透出下方内容。
LiquidGlassSettings coolGlassTopBarSettings(BuildContext context) {
  return LiquidGlassSettings(
    thickness: 14,
    // 顶栏整体保持通透；文字区域的渐进模糊由 ProgressiveBlur 负责。
    blur: .45,
    frost: 0,
    frostOpacity: 0,
    frostClamp: 0,
    glassColor: Colors.transparent,
    refractiveIndex: 1.17,
    saturation: 1.8,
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

/// 小型玻璃按钮参数：折射更克制、frost 更薄，避免小按钮下方文字出现
/// 灰色光晕（定位按钮和图标按钮共用）。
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

/// 弹出详情窗口（底部弹层）：更不透明 + 更强磨砂以防透出下方文字，
/// 但仍保留高饱和折射色彩。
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

/// 关闭液态玻璃（关闭折射）时使用的磨砂玻璃参数。
///
/// minimal 路径只做 BackdropFilter + 饱和度 + surface 染色，不做折射，
/// 但仍是磨砂玻璃；开关关闭不等于变成实色块。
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

/// 滚动内容里的玻璃：premium 折射在滚动重排/合成时会出现整块发黑，
/// 这里改用 minimal 实时磨砂（无折射），仍然透出并虚化背景。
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

/// 导航层玻璃面板（内容层不要用）。
class CoolGlassPanel extends StatelessWidget {
  const CoolGlassPanel({
    super.key,
    required this.child,
    this.height,
    this.radius = 28,
    this.padding = EdgeInsets.zero,
    this.scrollSafe = false,
    this.topBar = false,
  });

  final Widget child;
  final double? height;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// 放在可滚动内容里时传 true：避开 premium 折射在滚动时的黑块。
  final bool scrollSafe;

  /// 悬浮顶栏：不铺白色填充，避免设置顶栏下出现白色底。
  final bool topBar;

  @override
  Widget build(BuildContext context) {
    final glass = CqGlassScope.glassEnabledOf(context);
    final premium = glass && !scrollSafe;
    final panel = GlassContainer(
      useOwnLayer: true,
      allowElevation: false,
      glowIntensity: 0,
      quality: premium ? coolGlassQuality : GlassQuality.minimal,
      settings: topBar
          ? coolGlassTopBarSettings(context)
          : premium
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
    if (!topBar) return panel;
    // 仅顶栏文字区做上重下轻的渐进模糊，下缘自然过渡回清晰内容；
    // 纯模糊、不叠白色/黑色染色。
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: const ProgressiveBlur(
              maxSigma: 12,
              direction: ProgressiveBlurDirection.topToBottom,
              falloff: 1.3,
            ),
          ),
        ),
        panel,
      ],
    );
  }
}

/// CQ 二级页悬浮顶栏：与壳层收藏页顶栏同尺寸、同玻璃语言。
class CoolFloatingTopBar extends StatelessWidget {
  const CoolFloatingTopBar({
    super.key,
    required this.title,
    required this.onBack,
    this.trailing,
  });

  final String title;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final topInset = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, topInset + 12, 12, 0),
      child: CoolGlassPanel(
        height: 54,
        radius: 27,
        topBar: true,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: onBack,
              icon: Icon(
                Icons.arrow_back_rounded,
                size: 24,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.2,
                  color: scheme.onSurface,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// CQ 底部弹层玻璃底板：悬浮圆角玻璃片，统一三点菜单/播放列表等弹层。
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
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: GlassContainer(
              useOwnLayer: true,
              quality: glass ? coolGlassQuality : GlassQuality.minimal,
              glowIntensity: 0,
              settings: glass
                  ? coolGlassSheetSettings(context)
                  : coolFrostedSettings(context, sheet: true),
              shape: const LiquidRoundedSuperellipse(borderRadius: 28),
              clipBehavior: Clip.antiAlias,
              child: content,
            ),
          ),
          // 底部按钮区下方的边距做一层虚化过渡，避免玻璃片底边生硬切断。
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 18,
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          scheme.surface.withValues(alpha: 0),
                          scheme.surface.withValues(alpha: .18),
                        ],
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

/// CQ 顶栏/吸顶栏：与大面积玻璃同一套折射参数（关闭玻璃开关时退回磨砂）。
class CoolFrostedBar extends StatelessWidget {
  const CoolFrostedBar({super.key, required this.child, this.radius = 0});

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final glass = CqGlassScope.glassEnabledOf(context);
    // 吸顶栏/歌单横幅位于滚动区域，premium 折射在滚动时会出现黑块；
    // 这里固定用实时磨砂（minimal），保留模糊/染色但不做折射。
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

/// 玻璃圆形图标按钮。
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

/// 分区标题：小号大写感 + 胶囊计数。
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
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// 歌曲行：封面 squircle + 歌名/歌手 + 右侧序号或自定义尾部。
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

  /// 当前播放：歌名与歌手用主题色标记（与其余歌曲列表一致）。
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
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// 胶囊标签。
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

/// 空状态占位（新风格）。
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


/// CQ 设置/二级页统一骨架：液态玻璃悬浮顶栏 + 透明背景 + 内容顶部避让。
/// MD3 下退化为普通 AppBar，保持原行为。
class CoolSettingsScaffold extends StatelessWidget {
  const CoolSettingsScaffold({
    super.key,
    required this.title,
    required this.body,
    this.onBack,
    this.trailing,
    this.backgroundColor,
  });

  final String title;
  final Widget body;
  final VoidCallback? onBack;
  final Widget? trailing;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final cool = ThemeController.instance.isCoolQuack;
    return Scaffold(
      backgroundColor: cool ? (backgroundColor ?? Colors.transparent) : backgroundColor,
      appBar: cool
          ? null
          : AppBar(title: Text(title), actions: trailing == null ? null : [trailing!]),
      body: Stack(
        children: [
          Positioned.fill(
            // CQ 顶栏是悬浮玻璃：内容一直滚到顶栏下方，透过玻璃显示。
            child: cool
                ? body
                : Padding(
                    padding: const EdgeInsets.only(top: 0),
                    child: body,
                  ),
          ),
          if (cool)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: CoolFloatingTopBar(
                title: title,
                onBack: onBack ?? () => Navigator.of(context).maybePop(),
                trailing: trailing,
              ),
            ),
        ],
      ),
    );
  }
}
