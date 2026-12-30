import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/utils/app_haptics.dart';

import '../../config/app_config.dart';

import '../../controllers/player_controller.dart';
import 'm3_floating_nav_bar.dart';
import 'window_class.dart';

class M3Destination {
  const M3Destination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const List<M3Destination> kM3Destinations = <M3Destination>[
  M3Destination(
    label: '首页',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
  ),
  M3Destination(
    label: '我的',
    icon: Icons.person_outline,
    selectedIcon: Icons.person,
  ),
];

const M3Destination kM3SearchDestination = M3Destination(
  label: '搜索',
  icon: Icons.search,
  selectedIcon: Icons.search,
);

class M3NavigationScaffold extends StatelessWidget {
  const M3NavigationScaffold({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onSearch,
    required this.body,
    required this.player,
    required this.onOpenPlayer,
    this.railExtended = false,
    this.onPageProgress,
    this.pageProgress,
    this.pageDragging = false,
    this.onDragStateChanged,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onSearch;
  final Widget body;
  final PlayerController player;

  final VoidCallback onOpenPlayer;

  final bool railExtended;

  final ValueChanged<double>? onPageProgress;

  final ValueListenable<double>? pageProgress;

  final bool pageDragging;

  final ValueChanged<bool>? onDragStateChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    void selectDestination(int index) {
      AppHaptics.lightImpact(HapticCategory.navigation);
      onDestinationSelected(index);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        if (M3WindowClass.usesDrawer(width)) {
          return _DrawerLayout(
            scheme: scheme,
            selectedIndex: selectedIndex,
            onDestinationSelected: selectDestination,
            onSearch: onSearch,
            body: body,
            player: player,
            onOpenPlayer: onOpenPlayer,
            railExtended: railExtended,
          );
        }
        if (M3WindowClass.usesRail(width)) {
          return _RailLayout(
            selectedIndex: selectedIndex,
            onDestinationSelected: selectDestination,
            onSearch: onSearch,
            body: body,
            player: player,
            onOpenPlayer: onOpenPlayer,
          );
        }
        return _BarLayout(
          selectedIndex: selectedIndex,
          onDestinationSelected: selectDestination,
          body: body,
          player: player,
          onOpenPlayer: onOpenPlayer,
          onPageProgress: onPageProgress,
          pageProgress: pageProgress,
          pageDragging: pageDragging,
          onDragStateChanged: onDragStateChanged,
        );
      },
    );
  }
}

class _BarLayout extends StatelessWidget {
  const _BarLayout({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.body,
    required this.player,
    required this.onOpenPlayer,
    this.onPageProgress,
    this.pageProgress,
    this.pageDragging = false,
    this.onDragStateChanged,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget body;
  final PlayerController player;
  final VoidCallback onOpenPlayer;
  final ValueChanged<double>? onPageProgress;

  final ValueListenable<double>? pageProgress;

  final bool pageDragging;

  final ValueChanged<bool>? onDragStateChanged;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: body),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: M3FloatingNavBar(
              selectedIndex: selectedIndex,
              onSelected: onDestinationSelected,
              player: player,
              onOpenPlayer: onOpenPlayer,
              onPageProgress: onPageProgress,
              pageProgress: pageProgress,
              pageDragging: pageDragging,
              onDragStateChanged: onDragStateChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _RailLayout extends StatelessWidget {
  const _RailLayout({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onSearch,
    required this.body,
    required this.player,
    required this.onOpenPlayer,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onSearch;
  final Widget body;
  final PlayerController player;
  final VoidCallback onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;

    final extended = M3WindowClass.isExpanded(width);
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: extended,
            labelType: extended ? null : NavigationRailLabelType.all,
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: extended
                  ? const SizedBox.shrink()
                  : IconButton.filledTonal(
                      tooltip: kM3SearchDestination.label,

                      onPressed: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        onSearch();
                      },
                      icon: const Icon(Icons.search),
                    ),
            ),
            trailing: Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _RailMiniPlayer(
                    player: player,
                    extended: extended,
                    onOpenPlayer: onOpenPlayer,
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            destinations: [
              for (final d in kM3Destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: Text(d.label),
                ),
            ],
          ),
          VerticalDivider(width: 1, color: scheme.outlineVariant),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _DrawerLayout extends StatelessWidget {
  const _DrawerLayout({
    required this.scheme,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onSearch,
    required this.body,
    required this.player,
    required this.onOpenPlayer,
    required this.railExtended,
  });

  final ColorScheme scheme;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onSearch;
  final Widget body;
  final PlayerController player;
  final VoidCallback onOpenPlayer;
  final bool railExtended;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationDrawer(
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                child: Text(
                  AppConfig.appName,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: SearchBar(
                  hintText: '搜索歌曲、歌手、专辑',
                  leading: const Icon(Icons.search),
                  elevation: const WidgetStatePropertyAll<double>(0),
                  onTap: () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    onSearch();
                  },
                  onSubmitted: (_) => onSearch(),
                ),
              ),
              for (final d in kM3Destinations)
                NavigationDrawerDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: Text(d.label),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                child: _RailMiniPlayer(
                  player: player,
                  extended: true,
                  onOpenPlayer: onOpenPlayer,
                ),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _RailMiniPlayer extends StatelessWidget {
  const _RailMiniPlayer({
    required this.player,
    required this.extended,
    required this.onOpenPlayer,
  });

  final PlayerController player;
  final bool extended;
  final VoidCallback onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final song = player.currentSong;
        if (song == null) return const SizedBox.shrink();
        if (!extended) {
          return IconButton(
            tooltip: '正在播放：${song.title}',
            onPressed: onOpenPlayer,
            icon: const Icon(Icons.album_outlined),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Card(
            color: scheme.secondaryContainer,
            child: InkWell(
              onTap: onOpenPlayer,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: scheme.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSecondaryContainer.withValues(
                          alpha: .8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        IconButton(
                          tooltip: '上一首',
                          onPressed: () {
                            AppHaptics.lightImpact(HapticCategory.transport);
                            player.previous();
                          },
                          icon: const Icon(Icons.skip_previous),
                        ),
                        IconButton.filled(
                          tooltip: player.isPlaying ? '暂停' : '播放',
                          onPressed: () {
                            AppHaptics.lightImpact(HapticCategory.transport);
                            player.togglePlay();
                          },
                          icon: Icon(
                            player.isPlaying ? Icons.pause : Icons.play_arrow,
                          ),
                        ),
                        IconButton(
                          tooltip: '下一首',
                          onPressed: () {
                            AppHaptics.lightImpact(HapticCategory.transport);
                            player.next();
                          },
                          icon: const Icon(Icons.skip_next),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
