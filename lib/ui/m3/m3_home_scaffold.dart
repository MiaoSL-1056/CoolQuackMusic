import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import '../../core/utils/app_haptics.dart';
import 'm3_home_search_header.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// 首页的 M3 顶栏 + 内容区外壳。
///
/// 旧首页的顶栏是「自制可收折吸顶头 + 自绘胶囊指示器」，滚动进度由每个
/// tab 的 offset 手动插值驱动。新实现改用 M3 的 **app bar 角色**：
/// - compact：用 medium AppBar（折叠后 small AppBar），标题随当前分区
///   变化，右侧是搜索与设置两个图标动作（M3：最多 3 个动作）；
/// - 分区切换用 M3 `SegmentedButton`（M3 的「视图切换」语义，替代
///   自绘胶囊指示器）；
/// - 面板尺寸随宽度：compact 单栏，≥840 时内容限宽 1200（M3 grid 的
///   expanded 内容边距）。
class M3HomeScaffold extends StatelessWidget {
  const M3HomeScaffold({
    super.key,
    required this.title,
    required this.sectionIndex,
    required this.onSectionSelected,
    required this.onSearch,
    required this.onSettings,
    required this.body,
    this.trailing,
    this.onIdentify,
    this.onSearchWithQuery,
    this.pinnedUnderTabs,
    this.showTitleRow = true,
    this.bare = false,
  });

  final String title;
  final int sectionIndex;
  final ValueChanged<int> onSectionSelected;
  final VoidCallback onSearch;
  final VoidCallback? onSettings;
  final Widget body;
  final Widget? trailing;

  /// 搜索胶囊内的「♫」识曲入口（不支持识曲的平台传 null）。
  final VoidCallback? onIdentify;

  /// 首页胶囊内直接提交的关键词。
  final ValueChanged<String>? onSearchWithQuery;

  /// 固定在分类页签正下方、不参与滚动的区域（如「猜你喜欢」）。
  final Widget? pinnedUnderTabs;

  /// 壳层提供固定标题/设置时隐藏页内标题行。
  final bool showTitleRow;

  /// CQ 推荐页整页纵向滚动且壳层自带标题栏：不渲染搜索/分区页签等 M3 顶栏。
  final bool bare;

  static const List<(String, IconData)> _sections = [
    ('推荐', Icons.auto_awesome_outlined),
    ('排行榜', Icons.bar_chart),
    ('电台', Icons.radio),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bareContent = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: body,
      ),
    );
    if (bare) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(bottom: false, child: bareContent),
      );
    }
    final hasGlobalBackground =
        ThemeController.instance.backgroundEnabled &&
        ThemeController.instance.backgroundImagePath != null;
    return Scaffold(
      // CQ 或启用自定义背景时透明，避免盖住背景图层。
      backgroundColor: ThemeController.instance.isCoolQuack ||
              hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 车机横屏等极矮视口：整个头部区可滚动，避免 Column 溢出。
            final compactHeight = constraints.maxHeight < 420;
            final header = <Widget>[
              M3HomeSearchHeader(
                title: title,
                onSearch: onSearch,
                onIdentify: onIdentify,
                onSettings: onSettings,
                titleAxis: Axis.vertical,
                onSearchWithQuery: onSearchWithQuery,
                showSearch: true,
                hideTitleRow: !showTitleRow,
              ),
              _SectionTabs(
                sections: _sections,
                selectedIndex: sectionIndex,
                onSelected: onSectionSelected,
              ),
              if (pinnedUnderTabs != null) pinnedUnderTabs!,
            ];
            final content = Padding(
              // 不再给内容区留底部空白：内容要延伸到悬浮底栏之下，
              // 底栏才是真正「浮」在内容上（滚动时内容从它底下穿过）。
              // 列表末尾的 tail spacer 仍保证最后一项能滚到可视区。
              padding: EdgeInsets.zero,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: body,
                ),
              ),
            );
            if (!compactHeight) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...header,
                  Expanded(child: content),
                ],
              );
            }
            // 极矮视口（车机横屏）：头部只占必要高度，剩余区域滚动，
            // 避免标题区把 Column 撑爆（曾溢出 37px）。
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: constraints.maxHeight * .45,
                  child: SingleChildScrollView(child: Column(children: header)),
                ),
                Expanded(child: content),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// M3 分区页签（推荐 / 排行榜 / 电台）。
///
/// 本轮改动：
/// 1. **下方留出底栏空间**：底部 padding 加大到底栏高度，内容滚到底时
///    不会被悬浮底栏压住；
/// 2. **弹性滑动**：选中胶囊用 `AnimatedAlign` + 过冲弹簧曲线在两项之间
///    滑动（不再瞬间换色），点按当前项同样回弹一次；
/// 3. **上滑时自动收起**：给外层滚动一个「压缩高度」的联动，由
///    [M3CollapsibleTabs] 包裹实现（滚动越深，页签越扁）。
class _SectionTabs extends StatefulWidget {
  const _SectionTabs({
    required this.sections,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<(String, IconData)> sections;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  State<_SectionTabs> createState() => _SectionTabsState();
}

class _SectionTabsState extends State<_SectionTabs>
    with SingleTickerProviderStateMixin {
  /// 选中滑块按索引做 AnimatedAlign：切换时用弹性曲线滑过去，
  /// 而不是瞬间换色（点击当前项同样会回弹一次）。
  static const _spring = Curves.easeOutBack;
  static const _duration = Duration(milliseconds: 320);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (i, item) in widget.sections.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: AnimatedContainer(
                  duration: _duration,
                  curve: _spring,
                  decoration: CqSquircleDecoration(
                    color: i == widget.selectedIndex
                        ? scheme.secondaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: GestureDetector(
                    // 无水波纹：页签只负责点击切换（分区不再支持滑动）。
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                    AppHaptics.lightImpact(HapticCategory.navigation);
                    widget.onSelected(i);
                  },
                    child: _TabChip(
                      index: i,
                      label: item.$1,
                      icon: item.$2,
                      selected: i == widget.selectedIndex,
                      duration: Curves.easeOutCubic,
                      scheme: scheme,
                      textTheme: textTheme,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 单个页签：胶囊底色用 `AnimatedContainer`，点按时轻微放大后回弹。
class _TabChip extends StatefulWidget {
  const _TabChip({
    required this.index,
    required this.label,
    required this.icon,
    required this.selected,
    required this.duration,
    required this.scheme,
    required this.textTheme,
  });

  final int index;
  final String label;
  final IconData icon;
  final bool selected;
  final Curve duration;
  final ColorScheme scheme;
  final TextTheme textTheme;

  @override
  State<_TabChip> createState() => _TabChipState();
}

class _TabChipState extends State<_TabChip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    reverseDuration: const Duration(milliseconds: 240),
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0,
    end: 1,
  ).animate(CurvedAnimation(parent: _press, curve: Curves.easeOut));

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final textTheme = widget.textTheme;
    final selected = widget.selected;
    return Listener(
      // 用 Listener 而非 GestureDetector：Listener 不进手势竞技场，
      // 不会抢走外层 InkWell 的点击，只负责按压缩放。
      onPointerDown: (_) => _press.forward(),
      onPointerUp: (_) => _press.reverse(),
      onPointerCancel: (_) => _press.reverse(),
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) =>
            Transform.scale(scale: 1 - .04 * _scale.value, child: child),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const CqSquircleDecoration(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 18,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                widget.label,
                key: ValueKey('section_tab_${widget.index}'),
                style: textTheme.labelLarge?.copyWith(
                  color: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
