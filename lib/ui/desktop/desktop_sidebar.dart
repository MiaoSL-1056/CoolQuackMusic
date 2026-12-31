import 'package:flutter/material.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class DesktopNavItem {
  const DesktopNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.showDividerAbove = false,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool showDividerAbove;
}

class DesktopSidebar extends StatelessWidget {
  const DesktopSidebar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<DesktopNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: 208,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final (index, item) in items.indexed) ...[
                  if (item.showDividerAbove)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: colorScheme.outlineVariant.withValues(alpha: .4),
                      ),
                    ),
                  _NavItemTile(
                    item: item,
                    selected: index == selectedIndex,
                    colorScheme: colorScheme,
                    onTap: () => onSelect(index),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItemTile extends StatefulWidget {
  const _NavItemTile({
    required this.item,
    required this.selected,
    required this.colorScheme,
    required this.onTap,
  });

  final DesktopNavItem item;
  final bool selected;
  final ColorScheme colorScheme;
  final VoidCallback onTap;

  @override
  State<_NavItemTile> createState() => _NavItemTileState();
}

class _NavItemTileState extends State<_NavItemTile> {
  var _hovering = false;
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final foreground = selected
        ? widget.colorScheme.primary
        : widget.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      onTap: widget.onTap,
      child: InkWell(
        onTap: widget.onTap,
        excludeFromSemantics: true,
        borderRadius: BorderRadius.circular(12),

        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        mouseCursor: SystemMouseCursors.click,
        onHover: (hovering) => setState(() => _hovering = hovering),
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 44,
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: CqSquircleDecoration(
            color: selected
                ? widget.colorScheme.primary.withValues(alpha: .12)
                : _hovering
                ? widget.colorScheme.surfaceContainerHigh
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),

          foregroundDecoration: CqSquircleDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _focused
                  ? widget.colorScheme.primary.withValues(alpha: .75)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected ? widget.item.activeIcon : widget.item.icon,
                size: 22,
                color: foreground,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
