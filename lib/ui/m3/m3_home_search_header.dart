import 'package:flutter/material.dart';

import 'm3_global_search_bar.dart';

class M3HomeSearchHeader extends StatelessWidget {
  const M3HomeSearchHeader({
    super.key,
    required this.title,
    this.searchHint = '你所寻找的……',
    required this.onSearch,
    this.onIdentify,
    this.onSearchWithQuery,
    this.onSettings,
    this.titleAxis = Axis.vertical,
    this.showSearch = true,
    this.showTitle = true,
    this.hideTitleRow = false,
  });

  final String title;
  final String searchHint;
  final VoidCallback onSearch;

  final ValueChanged<String>? onSearchWithQuery;

  final VoidCallback? onSettings;

  final Axis titleAxis;
  final VoidCallback? onIdentify;
  final bool showSearch;
  final bool showTitle;

  final bool hideTitleRow;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hideTitleRow)
            const SizedBox(height: 48)
          else
            Row(
              children: [
                if (showTitle)
                  M3SectionTitle(title: title, axis: titleAxis)
                else
                  const Spacer(),
                const Spacer(),

                if (onSettings != null)
                  IconButton(
                    tooltip: '设置',
                    onPressed: onSettings,
                    icon: const Icon(Icons.settings_outlined),
                  ),
              ],
            ),
          if (showSearch) ...[
            const SizedBox(height: 18),

            M3GlobalSearchBar.tap(
              hintText: searchHint,
              onTap: onSearch,
              onIdentify: onIdentify,

              padding: const EdgeInsets.only(right: 4),
            ),
          ],
        ],
      ),
    );
  }
}

class M3SectionTitle extends StatelessWidget {
  const M3SectionTitle({
    super.key,
    required this.title,
    this.axis = Axis.vertical,
  });

  final String title;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SizedBox(
      height: 40,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.headlineMedium?.copyWith(
            fontSize: 30,
            fontWeight: FontWeight.w500,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
