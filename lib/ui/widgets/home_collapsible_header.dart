import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show FloatingHeaderSnapConfiguration;

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/home_identify_icon.dart';
import '../../services/identify_service.dart';
import '../../services/music_api.dart';
import '../pages/identify_page.dart';
import '../pages/search_page.dart';
import 'app_search_field.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class HomeCollapsibleHeaderView extends StatelessWidget {
  const HomeCollapsibleHeaderView({
    super.key,
    required this.delegate,
    required this.shrinkOffset,
  });

  final HomeCollapsibleHeaderDelegate delegate;
  final double shrinkOffset;

  @override
  Widget build(BuildContext context) {
    final collapseRange = delegate.maxExtent - delegate.minExtent;
    final effective = shrinkOffset.clamp(0.0, collapseRange);
    return SizedBox(
      height: delegate.maxExtent - effective,
      child: delegate.build(context, effective, false),
    );
  }
}

class HomeCollapsibleHeaderDelegate extends SliverPersistentHeaderDelegate {
  HomeCollapsibleHeaderDelegate({
    required this.api,
    required this.auth,
    required this.player,
    required this.sectionIndex,
    required this.onSectionChanged,
    this.pageTracker,
    this.onRefresh,
    this.onIdentifyTap,
    this.identifyIconStyle = HomeIdentifyIconStyle.waveform,
    this.vsync,
    this.topPadding = 0.0,
    this.topMargin = 8.0,
    this.searchBarHeight = 36.0,
    this.tabBarHeight = 36.0,
    this.bottomPadding = 6.0,
    this.spacing = 8.0,
    this.pinnedTopOffset = 4.0,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final int sectionIndex;
  final ValueChanged<int> onSectionChanged;
  final VoidCallback? onIdentifyTap;

  final HomeIdentifyIconStyle identifyIconStyle;

  final PageController? pageTracker;
  final Future<void> Function()? onRefresh;

  void _openIdentify(BuildContext context) {
    if (!IdentifyService.tryConsumeEntry()) return;
    if (onIdentifyTap != null) {
      onIdentifyTap!();
      return;
    }
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => IdentifyPage(player: player, auth: auth, musicApi: api),
      ),
    );
  }

  @override
  final TickerProvider? vsync;

  final double topPadding;
  final double topMargin;
  final double searchBarHeight;
  final double tabBarHeight;
  final double bottomPadding;
  final double spacing;
  final double pinnedTopOffset;

  @override
  double get minExtent =>
      topPadding + pinnedTopOffset + tabBarHeight + bottomPadding;

  @override
  double get maxExtent =>
      topPadding +
      topMargin +
      searchBarHeight +
      spacing +
      tabBarHeight +
      bottomPadding;

  @override
  FloatingHeaderSnapConfiguration? get snapConfiguration => vsync == null
      ? null
      : FloatingHeaderSnapConfiguration(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );

  @override
  bool shouldRebuild(covariant HomeCollapsibleHeaderDelegate oldDelegate) {
    return oldDelegate.sectionIndex != sectionIndex ||
        oldDelegate.pageTracker != pageTracker ||
        oldDelegate.vsync != vsync ||
        oldDelegate.topPadding != topPadding ||
        oldDelegate.topMargin != topMargin ||
        oldDelegate.pinnedTopOffset != pinnedTopOffset ||
        oldDelegate.onRefresh != onRefresh ||
        oldDelegate.onIdentifyTap != onIdentifyTap ||
        oldDelegate.identifyIconStyle != identifyIconStyle ||
        oldDelegate.searchBarHeight != searchBarHeight ||
        oldDelegate.tabBarHeight != tabBarHeight ||
        oldDelegate.bottomPadding != bottomPadding ||
        oldDelegate.spacing != spacing ||
        oldDelegate.api != api ||
        oldDelegate.auth != auth ||
        oldDelegate.player != player ||
        oldDelegate.onSectionChanged != onSectionChanged;
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final progress = (maxExtent > minExtent)
        ? (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0)
        : 0.0;

    final opacity = (1.0 - progress * 1.5).clamp(0.0, 1.0);
    final scaffoldBg = theme.scaffoldBackgroundColor;
    final isTransparent = scaffoldBg == Colors.transparent || scaffoldBg.a == 0;
    final effectiveBgColor = isTransparent
        ? (isDark ? const Color(0xFF06070A) : Colors.white).withValues(
            alpha: 0.85 * progress,
          )
        : scaffoldBg;

    final effectiveOffset = shrinkOffset.clamp(0.0, maxExtent - minExtent);

    return GestureDetector(
      onHorizontalDragStart: (_) {},
      child: ClipRect(
        child: Container(
          decoration: CqSquircleDecoration(
            color: effectiveBgColor,
            border: Border(
              bottom: progress > 0
                  ? BorderSide(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.3 * progress,
                      ),
                      width: 0.5,
                    )
                  : BorderSide.none,
            ),
            boxShadow: progress > 0
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05 * progress),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Stack(
            children: [
              Positioned(
                top: topPadding + topMargin - effectiveOffset,
                left: 16,
                right: 16,
                height: searchBarHeight,
                child: Opacity(
                  opacity: opacity,
                  child: IgnorePointer(
                    ignoring: progress >= 0.75,
                    child: Row(
                      children: [
                        Expanded(
                          child: HomeSearchBar(
                            api: api,
                            auth: auth,
                            player: player,
                            height: searchBarHeight,
                          ),
                        ),
                        const SizedBox(width: 14),
                        HomeIdentifyButton(
                          style: identifyIconStyle,
                          onTap: IdentifyService.isSupported
                              ? () => _openIdentify(context)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              Positioned(
                top:
                    topPadding +
                    topMargin +
                    searchBarHeight +
                    spacing -
                    effectiveOffset,
                left: 0,
                right: 0,
                height: tabBarHeight,
                child: HomeCapsuleTabBar(
                  selectedIndex: sectionIndex,
                  pageTracker: pageTracker,
                  onTabSelected: onSectionChanged,
                  onRefresh: onRefresh,
                  height: tabBarHeight,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class HomeIdentifyButton extends StatelessWidget {
  const HomeIdentifyButton({
    super.key,
    this.size = 26.0,
    this.style = HomeIdentifyIconStyle.waveform,
    this.onTap,
  });

  final double size;
  final HomeIdentifyIconStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colorScheme = theme.colorScheme;

    final color = isDark
        ? Colors.white.withValues(alpha: 0.92)
        : colorScheme.onSurface.withValues(alpha: 0.82);

    final Widget icon = switch (style) {
      HomeIdentifyIconStyle.waveform => Icon(
        Icons.graphic_eq_rounded,
        size: size,
        color: color,
      ),
      HomeIdentifyIconStyle.brandLogo => ClipOval(
        child: Image.asset(
          'lib/assets/logo_light.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          semanticLabel: 'CoolQuack',
          errorBuilder: (_, _, _) =>
              Icon(Icons.music_note_rounded, size: size, color: color),
        ),
      ),
    };

    if (onTap != null) {
      return InkResponse(
        radius: size - 2,
        onTap: onTap,
        child: Tooltip(message: '听歌识曲', child: icon),
      );
    }

    return icon;
  }
}

class HomeSearchBar extends StatelessWidget {
  const HomeSearchBar({
    super.key,
    this.api,
    this.auth,
    this.player,
    this.onTap,
    this.onIdentifyTap,
    this.height = 36.0,
    this.hintText = '搜索歌曲、歌手、专辑',
    this.margin,
  });

  final MusicApi? api;
  final AuthController? auth;
  final PlayerController? player;
  final VoidCallback? onTap;
  final VoidCallback? onIdentifyTap;
  final double height;
  final String hintText;
  final EdgeInsetsGeometry? margin;

  void _handleTap(BuildContext context) {
    if (onTap != null) {
      onTap!();
      return;
    }
    if (api != null && auth != null && player != null) {
      Navigator.of(context).push(
        searchPageRoute(
          builder: (_) => SearchPage(api: api!, auth: auth!, player: player!),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content = AppSearchField.tap(
      onTap: () => _handleTap(context),
      hintText: hintText,
      height: height,
    );

    if (margin != null) {
      content = Padding(padding: margin!, child: content);
    }

    return content;
  }
}

class HomeCapsuleTabBar extends StatelessWidget {
  const HomeCapsuleTabBar({
    super.key,
    required this.selectedIndex,
    this.pageTracker,
    required this.onTabSelected,
    this.tabs = const ['推荐', '排行榜', '电台'],
    this.onRefresh,
    this.height = 36.0,
  });

  final int selectedIndex;

  final PageController? pageTracker;
  final ValueChanged<int> onTabSelected;
  final List<String> tabs;
  final Future<void> Function()? onRefresh;
  final double height;

  static const _labelFontSize = 14.5;

  static const _labelHPadding = 13.5;
  static const _tabGap = 6.0;

  double _resolvePage() {
    final controller = pageTracker;
    if (controller != null &&
        controller.hasClients &&
        controller.position.haveDimensions) {
      return (controller.page ?? selectedIndex.toDouble()).clamp(
        0.0,
        (tabs.length - 1).toDouble(),
      );
    }
    return selectedIndex.toDouble();
  }

  double _measureLabel(String label, TextScaler textScaler) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          fontSize: _labelFontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
      textScaler: textScaler,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final textScaler = MediaQuery.textScalerOf(context);
    final tabWidths = <double>[
      for (final label in tabs)
        _measureLabel(label, textScaler) + _labelHPadding * 2,
    ];
    final tabOffsets = <double>[0.0];
    for (var i = 0; i < tabWidths.length - 1; i++) {
      tabOffsets.add(tabOffsets[i] + tabWidths[i] + _tabGap);
    }
    final totalWidth = tabOffsets.last + tabWidths.last;

    const capsuleHeight = 30.0;
    final topOffset = (height - capsuleHeight) / 2;

    Widget buildBar(double p) {
      final i = p.floor().clamp(0, tabs.length - 1);
      final next = (i + 1).clamp(0, tabs.length - 1);
      final t = (p - i).clamp(0.0, 1.0);
      final currentLeft =
          tabOffsets[i] + (tabOffsets[next] - tabOffsets[i]) * t;
      final currentWidth = tabWidths[i] + (tabWidths[next] - tabWidths[i]) * t;

      return SizedBox(
        width: totalWidth,
        height: height,
        child: Stack(
          children: [
            Positioned(
              left: currentLeft,
              top: topOffset,
              width: currentWidth,
              height: capsuleHeight,
              child: Container(
                decoration: CqSquircleDecoration(
                  color: colorScheme.primary.withValues(
                    alpha: isDark ? 0.22 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(capsuleHeight / 2),
                  border: Border.all(
                    color: colorScheme.primary.withValues(alpha: 0.22),
                    width: 1.0,
                  ),
                ),
              ),
            ),

            Row(
              children: [
                for (var i = 0; i < tabs.length; i++) ...[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTabSelected(i),
                    child: SizedBox(
                      width: tabWidths[i],
                      height: height,
                      child: Center(
                        child: Text(
                          tabs[i],
                          style: TextStyle(
                            fontSize: _labelFontSize,
                            fontWeight: (p - i).abs() < 0.5
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: Color.lerp(
                              colorScheme.onSurfaceVariant.withValues(
                                alpha: 0.85,
                              ),
                              colorScheme.primary,
                              (1.0 - (p - i).abs()).clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (i < tabs.length - 1) const SizedBox(width: _tabGap),
                ],
              ],
            ),
          ],
        ),
      );
    }

    final tracker = pageTracker;
    final Widget tabBar = tracker != null
        ? ListenableBuilder(
            listenable: tracker,
            builder: (context, _) => buildBar(_resolvePage()),
          )
        : buildBar(selectedIndex.toDouble());

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: tabBar),
            ),
            if (onRefresh != null)
              IconButton(
                tooltip: '刷新',
                icon: const Icon(Icons.refresh_rounded),
                iconSize: 20,
                color: colorScheme.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
                onPressed: onRefresh,
              ),
          ],
        ),
      ),
    );
  }
}
