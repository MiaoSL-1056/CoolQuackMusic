import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';
import '../../core/utils/app_haptics.dart';
import 'm3_home_search_header.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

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

  final VoidCallback? onIdentify;

  final ValueChanged<String>? onSearchWithQuery;

  final Widget? pinnedUnderTabs;

  final bool showTitleRow;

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
      backgroundColor:
          ThemeController.instance.isCoolQuack || hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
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
              ?pinnedUnderTabs,
            ];
            final content = Padding(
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
