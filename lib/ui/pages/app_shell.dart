import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/services.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../models/startup_page.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../widgets/car_left_player_panel.dart';
import '../m3/m3_navigation.dart';
import '../m3/m3_page_switcher.dart';
import '../player/player_route.dart';
import '../player/player_backdrops.dart';
import '../widgets/lazy_indexed_stack.dart';
import '../desktop/desktop_shell.dart';
import '../keyboard_focus_guard.dart';
import '../keyboard_shortcuts.dart';
import '../form_factor.dart';
import 'home_page.dart';
import 'library_page.dart';
import 'search_page.dart';
import 'settings_page.dart';
import '../theme/coolquack_ui.dart';
import '../cool/cool_shell.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
    required this.downloads,
    required this.theme,
    required this.localMusic,
    this.startupPage = StartupPage.recommended,
    this.guestMode = false,
    this.onRequestLogin,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;
  final DownloadController downloads;
  final ThemeController theme;
  final LocalMusicController localMusic;

  final StartupPage startupPage;

  final bool guestMode;
  final VoidCallback? onRequestLogin;

  @override
  State<AppShell> createState() => _AppShellState();
}

@visibleForTesting
DateTime Function() appShellNow = DateTime.now;

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  final GlobalKey<HomePageState> _homeKey = GlobalKey<HomePageState>();
  final GlobalKey<LibraryPageState> _libraryKey = GlobalKey<LibraryPageState>();
  late int _index;
  late int _lastHomeTab;
  final _navigatorKey = GlobalKey<NavigatorState>();
  DateTime? _lastDoubleTapExecutedTime;

  DateTime? _lastDestTapTime;

  @override
  void initState() {
    super.initState();
    _index = widget.startupPage.shellIndex;

    _lastHomeTab = _index >= 1 && _index <= 3 ? _index : 1;
    _pageProgress = ValueNotifier<double>(_index == 0 ? 1 : 0);
  }

  void _handleCarTabReselect(int index) {
    if (index == 0) {
      unawaited(_libraryKey.currentState?.scrollToTop());
    } else {
      unawaited(_homeKey.currentState?.scrollToTopAndRefresh());
    }
  }

  late final ValueNotifier<double> _pageProgress;
  double _dragStartProgress = 0;
  double _dragAccum = 0;

  int _dragBaseTarget = 0;

  bool _pageDragging = false;

  void _onPageDragStart(DragStartDetails d) {
    _pageSpring?.stop();
    final current = _pageProgress.value.clamp(0.0, 1.0).toDouble();
    _dragBaseTarget = _index == 0 ? 1 : 0;
    _dragStartProgress = current;
    _dragAccum = 0;
    _pageProgress.value = current;

    setState(() => _pageDragging = true);
  }

  void _onPageDragUpdate(DragUpdateDetails d) {
    _dragAccum += d.delta.dx;
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;

    final p = (_dragStartProgress - _dragAccum / width).clamp(0.0, 1.0);
    _pageProgress.value = p;
  }

  void _onPageDragEnd() {
    final p = _pageProgress.value;
    final moved = (p - _dragStartProgress).abs();

    final target = moved > .12
        ? (p > _dragStartProgress ? 1 : 0)
        : _dragBaseTarget;

    setState(() => _pageDragging = false);
    _animatePageTo(target);
  }

  AnimationController? _pageSpring;

  AnimationController get _pageSpringController =>
      _pageSpring ??= AnimationController.unbounded(vsync: this)
        ..addListener(_onPageSpringTick);

  void _onPageSpringTick() {
    _pageProgress.value = _pageSpringController.value.clamp(-.08, 1.08);
  }

  void _finishPageSwitch(double target) {
    _pageProgress.value = target;
    final targetIndex = target >= .5 ? 1 : 0;
    final wantShell = targetIndex == 1 ? 0 : _lastHomeTab;
    if (_index != wantShell) _setShellIndex(wantShell);
  }

  void _animatePageTo(int target) {
    _animateProgressTo(target.toDouble());
  }

  void _animateProgressTo(double target) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _pageSpring?.stop();
      _finishPageSwitch(target);
      return;
    }
    final simulation = SpringSimulation(
      GlassSpring.snappy(),
      _pageProgress.value,
      target,
      0,
    );
    _pageSpringController
        .animateWith(simulation)
        .orCancel
        .then((_) {
          if (mounted) _finishPageSwitch(target);
        })
        .catchError((Object _) {});
  }

  void _setShellIndex(int shellIndex) {
    final target = shellIndex == 0 ? 1.0 : 0.0;

    if ((_pageProgress.value - target).abs() > 0.001) {
      _animateProgressTo(target);
    } else {
      _pageProgress.value = target;
    }
    setState(() {
      _index = shellIndex;
      if (shellIndex >= 1 && shellIndex <= 3) {
        _lastHomeTab = shellIndex;
      }
    });
  }

  @override
  void dispose() {
    _pageSpring?.dispose();
    _pageProgress.dispose();
    super.dispose();
  }

  void _handleHomeDoubleTap() {
    final now = appShellNow();
    if (_lastDoubleTapExecutedTime != null &&
        now.difference(_lastDoubleTapExecutedTime!) <
            const Duration(milliseconds: 350)) {
      return;
    }
    _lastDoubleTapExecutedTime = now;

    if (_index == 0) {
      unawaited(_libraryKey.currentState?.scrollToTop());
      return;
    }
    unawaited(_homeKey.currentState?.scrollToTopAndRefresh());
  }

  @override
  Widget build(BuildContext context) {
    return _buildShell(context);
  }

  Widget _buildShell(BuildContext context) {
    if (isDesktopFormFactor) {
      return DesktopShell(
        api: widget.api,
        auth: widget.auth,
        player: widget.player,
        cache: widget.cache,
        downloads: widget.downloads,
        theme: widget.theme,
        localMusic: widget.localMusic,
        initialPage: widget.startupPage,
      );
    }

    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;

    if (isLandscape && widget.theme.carModeEnabled) {
      final baseTextScaler = MediaQuery.textScalerOf(context);
      final scaledTextScaler = _RelativeTextScaler(
        base: baseTextScaler,
        multiplier: ThemeController.carModeFontScaleFactor,
      );
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: scaledTextScaler),
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final nav = _navigatorKey.currentState;
            if (nav != null && nav.canPop()) {
              nav.pop();
            } else {
              SystemNavigator.pop();
            }
          },
          child: Scaffold(
            body: Row(
              children: [
                ExcludeSemantics(
                  excluding: isDesktopPlatform,
                  child: CarLeftPlayerPanel(
                    player: widget.player,
                    auth: widget.auth,
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(
                  child: Navigator(
                    key: _navigatorKey,
                    onGenerateRoute: (settings) {
                      return MaterialPageRoute(
                        builder: (navContext) {
                          final homePage = HomePage(
                            key: _homeKey,
                            api: widget.api,
                            auth: widget.auth,
                            player: widget.player,
                            cache: widget.cache,
                            theme: widget.theme,
                            downloads: widget.downloads,
                            localMusic: widget.localMusic,

                            sectionIndex: _index > 0
                                ? _index - 1
                                : _lastHomeTab - 1,
                            onTabSwitch: (index) {
                              setState(() {
                                _index = index;
                                if (index >= 1 && index <= 3) {
                                  _lastHomeTab = index;
                                }
                              });
                            },
                          );

                          final libraryPage = LibraryPage(
                            key: _libraryKey,
                            api: widget.api,
                            auth: widget.auth,
                            player: widget.player,
                            downloads: widget.downloads,
                            theme: widget.theme,
                            localMusic: widget.localMusic,
                          );

                          final pages = [homePage, libraryPage];
                          final activePageIndex = _index == 0 ? 1 : 0;

                          return Scaffold(
                            body: Column(
                              children: [
                                _buildCarTopNavBar(navContext),
                                const Divider(height: 1),
                                Expanded(
                                  child: MediaQuery.removePadding(
                                    context: navContext,
                                    removeTop: true,
                                    child: LazyIndexedStack(
                                      index: activePageIndex,
                                      children: pages,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (ThemeController.instance.isCoolQuack) {
      return CoolShell(
        api: widget.api,
        auth: widget.auth,
        player: widget.player,
        cache: widget.cache,
        downloads: widget.downloads,
        theme: widget.theme,
        localMusic: widget.localMusic,
        startupPage: widget.startupPage,
        guestMode: widget.guestMode,
        onRequestLogin: widget.onRequestLogin,
      );
    }

    final scheme = Theme.of(context).colorScheme;

    final homePage = HomePage(
      key: _homeKey,
      api: widget.api,
      auth: widget.auth,
      player: widget.player,
      cache: widget.cache,
      theme: widget.theme,
      downloads: widget.downloads,
      localMusic: widget.localMusic,
      fixedHeaderInShell: true,

      sectionIndex: _index == 0 ? 0 : _index,
      onTabSwitch: (index) {
        setState(() {
          _index = index;
          if (index >= 1 && index <= 3) {
            _lastHomeTab = index;
          }
        });
      },
    );

    final libraryPage = LibraryPage(
      key: _libraryKey,
      api: widget.api,
      auth: widget.auth,
      player: widget.player,
      downloads: widget.downloads,
      theme: widget.theme,
      localMusic: widget.localMusic,
      fixedHeaderInShell: true,
    );

    final navIndex = _navIndexFromShellIndex(_index);

    final body = Stack(
      children: [
        if (ThemeController.instance.isCoolQuack)
          Positioned.fill(child: _CoolCoverBackdrop(player: widget.player)),
        Positioned.fill(
          child: GestureDetector(
            onHorizontalDragStart: _onPageDragStart,
            onHorizontalDragUpdate: _onPageDragUpdate,
            onHorizontalDragEnd: (_) => _onPageDragEnd(),
            onHorizontalDragCancel: _onPageDragEnd,
            child: M3PageSwitcher(
              index: _index == 0 ? 1 : 0,
              progress: _pageProgress,
              children: [homePage, libraryPage],
            ),
          ),
        ),

        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 8, 12),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: IgnorePointer(
                        child: ValueListenableBuilder<double>(
                          valueListenable: _pageProgress,
                          builder: (context, p, _) => _FixedShellTitle(
                            homeTitle: _homeTitle,
                            progress: p,
                          ),
                        ),
                      ),
                    ),
                    if (ThemeController.instance.isCoolQuack)
                      Tooltip(
                        message: '设置',
                        child: GlassIconButton(
                          icon: const Icon(LucideIcons.settings),
                          onPressed: _openSettings,
                          size: 44,
                          iconSize: 22,
                          useOwnLayer: true,
                          semanticLabel: '设置',
                          color: Colors.white.withValues(alpha: .14),
                          interactionScale: .92,
                        ),
                      )
                    else
                      IconButton(
                        tooltip: '设置',
                        onPressed: _openSettings,
                        icon: const CqIcon(
                          CqIconKind.settings,
                          icon: Icons.settings_outlined,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final hasGlobalBackground =
        ThemeController.instance.backgroundEnabled &&
        ThemeController.instance.backgroundImagePath != null;
    return Scaffold(
      backgroundColor: hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      body: M3NavigationScaffold(
        selectedIndex: navIndex,
        onPageProgress: (p) => _pageProgress.value = p,
        pageProgress: _pageProgress,
        pageDragging: _pageDragging,

        onDragStateChanged: (dragging) {
          if (dragging) _pageSpring?.stop();
        },
        onDestinationSelected: (i) {
          final shellIndex = _shellIndexFromNavIndex(i);
          if (shellIndex == _index) {
            final targetProgress = i == 0 ? 0.0 : 1.0;
            if ((_pageProgress.value - targetProgress).abs() > .001) {
              _animateProgressTo(targetProgress);
              return;
            }

            final now = appShellNow();
            final last = _lastDestTapTime;
            if (last != null &&
                now.difference(last) < const Duration(milliseconds: 350)) {
              _lastDestTapTime = null;
              _handleHomeDoubleTap();
              return;
            }
            _lastDestTapTime = now;
            return;
          }

          _setShellIndex(shellIndex);
          _lastDestTapTime = appShellNow();
        },
        onOpenPlayer: () => PlayerPageRoute.open(
          context,
          player: widget.player,
          auth: widget.auth,
        ),
        onSearch: () => Navigator.of(context).push(
          searchPageRoute(
            builder: (_) => SearchPage(
              api: widget.api,
              auth: widget.auth,
              player: widget.player,
            ),
          ),
        ),
        body: body,
        player: widget.player,
      ),
    );
  }

  String get _homeTitle => switch (_lastHomeTab) {
    2 => '排行榜',
    3 => '电台',
    _ => '推荐',
  };

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          theme: widget.theme,
          downloads: widget.downloads,
          cache: widget.cache,
          localMusic: widget.localMusic,
        ),
      ),
    );
  }

  int _navIndexFromShellIndex(int shellIndex) => shellIndex == 0 ? 1 : 0;

  int _shellIndexFromNavIndex(int navIndex) => navIndex == 0 ? _lastHomeTab : 0;

  Widget _buildCarTopNavBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tabs = ['我的', '推荐', '排行榜', '电台'];
    final topInset = MediaQuery.paddingOf(context).top;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.fromLTRB(16, topInset, 16, 0),
      height: 72 + topInset,
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).push(
              searchPageRoute(
                builder: (_) => SearchPage(
                  api: widget.api,
                  auth: widget.auth,
                  player: widget.player,
                ),
              ),
            ),
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: CqSquircleDecoration(
                color: isDark
                    ? colorScheme.surfaceContainerHighest
                    : colorScheme.surfaceContainerHighest.withValues(
                        alpha: .54,
                      ),
                borderRadius: BorderRadius.circular(23),
                border: Border.all(
                  color: isDark
                      ? colorScheme.outlineVariant.withValues(alpha: .85)
                      : colorScheme.outlineVariant.withValues(alpha: .45),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CqIcon(
                    CqIconKind.search,
                    icon: Icons.search_rounded,
                    color: isDark
                        ? colorScheme.onSurface.withValues(alpha: .92)
                        : colorScheme.onSurfaceVariant,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '搜索',
                    style: TextStyle(
                      color: isDark
                          ? colorScheme.onSurface.withValues(alpha: .92)
                          : colorScheme.onSurfaceVariant,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 24),

          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in tabs.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Text(
                          entry.$2,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: _index == entry.$1
                                ? FontWeight.w900
                                : FontWeight.w600,
                          ),
                        ),
                        selected: _index == entry.$1,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() {
                              _index = entry.$1;
                              if (entry.$1 >= 1 && entry.$1 <= 3) {
                                _lastHomeTab = entry.$1;
                              }
                            });
                          } else {
                            _handleCarTabReselect(entry.$1);
                          }
                        },
                        selectedColor: colorScheme.primary.withValues(
                          alpha: 0.18,
                        ),
                        labelStyle: TextStyle(
                          color: _index == entry.$1
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        backgroundColor: Colors.transparent,
                        side: BorderSide.none,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        shape: RoundedSuperellipseBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          IconButton(
            tooltip: '设置',
            iconSize: 28,
            icon: CqIcon(
              CqIconKind.settings,
              icon: Icons.settings_rounded,
              size: 28,
              color: colorScheme.onSurface,
            ),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SettingsPage(
                    api: widget.api,
                    auth: widget.auth,
                    player: widget.player,
                    theme: widget.theme,
                    downloads: widget.downloads,
                    cache: widget.cache,
                    localMusic: widget.localMusic,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RelativeTextScaler extends TextScaler {
  const _RelativeTextScaler({required this.base, required this.multiplier});

  final TextScaler base;
  final double multiplier;

  @override
  double scale(double fontSize) => base.scale(fontSize) * multiplier;

  @override
  double get textScaleFactor {
    // ignore: deprecated_member_use
    final baseFactor = base.textScaleFactor;
    return baseFactor * multiplier;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _RelativeTextScaler &&
          base == other.base &&
          multiplier == other.multiplier;

  @override
  int get hashCode => Object.hash(base, multiplier);

  @override
  String toString() => '$base × $multiplier';
}

class AppShortcutScope extends StatelessWidget {
  const AppShortcutScope({
    super.key,
    required this.player,
    required this.child,
  });

  final PlayerController player;
  final Widget child;

  Map<ShortcutActivator, Intent> _buildShortcutTable({required bool desktop}) {
    Intent bindingsFor(AppShortcutAction action) => switch (action) {
      AppShortcutAction.playPause => const _PlayPauseIntent(),
      AppShortcutAction.previousTrack => const _PreviousIntent(),
      AppShortcutAction.nextTrack => const _NextIntent(),
      AppShortcutAction.seekBackward => const _SeekIntent(backward: true),
      AppShortcutAction.seekForward => const _SeekIntent(backward: false),
      AppShortcutAction.volumeUp => const _VolumeUpIntent(),
      AppShortcutAction.volumeDown => const _VolumeDownIntent(),
    };
    return {
      for (final action in AppShortcutAction.values)
        for (final activator
            in (desktop
                ? ShortcutController.instance.activatorsOf(action)
                : appShortcutActivators(action, desktop: false)))
          activator: bindingsFor(action),
    };
  }

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopFormFactor;
    return AnimatedBuilder(
      animation: ShortcutController.instance,

      builder: (context, _) => Shortcuts(
        shortcuts: _buildShortcutTable(desktop: desktop),
        child: Actions(
          actions: {
            _PlayPauseIntent: GuardedCallbackAction<_PlayPauseIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (_) {
                if (desktop && isFocusInsideScrollableRegion()) {
                  scrollFocusedRegionByPage(forward: true);
                } else {
                  player.togglePlay();
                }
                return null;
              },
            ),
            _NextIntent: GuardedCallbackAction<_NextIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (_) {
                unawaited(player.next());
                return null;
              },
            ),
            _PreviousIntent: GuardedCallbackAction<_PreviousIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (_) {
                unawaited(player.previous());
                return null;
              },
            ),
            _SeekIntent: GuardedCallbackAction<_SeekIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (intent) {
                final target = computeSeekTarget(
                  position: player.position,
                  duration: player.duration,
                  forward: !intent.backward,
                );
                if (target != null) {
                  unawaited(
                    player.seek(target).catchError((Object error) {
                      debugPrint('[KGGM][shortcut] seek 失败已忽略: $error');
                    }),
                  );
                }
                return null;
              },
            ),
            _VolumeUpIntent: GuardedCallbackAction<_VolumeUpIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (_) {
                player.setVolume((player.volume + 0.05).clamp(0.0, 1.0));
                return null;
              },
            ),
            _VolumeDownIntent: GuardedCallbackAction<_VolumeDownIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (_) {
                player.setVolume((player.volume - 0.05).clamp(0.0, 1.0));
                return null;
              },
            ),
          },
          child: Focus(autofocus: true, child: child),
        ),
      ),
    );
  }
}

class _PlayPauseIntent extends Intent {
  const _PlayPauseIntent();
}

class _NextIntent extends Intent {
  const _NextIntent();
}

class _PreviousIntent extends Intent {
  const _PreviousIntent();
}

class _SeekIntent extends Intent {
  const _SeekIntent({required this.backward});
  final bool backward;
}

class _VolumeUpIntent extends Intent {
  const _VolumeUpIntent();
}

class _VolumeDownIntent extends Intent {
  const _VolumeDownIntent();
}

class _CoolCoverBackdrop extends StatelessWidget {
  const _CoolCoverBackdrop({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final song = player.currentSong;
        if (song == null) return const SizedBox.shrink();
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Stack(
          fit: StackFit.expand,
          children: [
            ArtworkBackground(
              song: song,
              playing: player.isPlaying,
              pageVisible: true,
            ),
            ColoredBox(
              color: isDark
                  ? Colors.black.withValues(alpha: .42)
                  : Colors.white.withValues(alpha: .44),
            ),
          ],
        );
      },
    );
  }
}

class _FixedShellTitle extends StatelessWidget {
  const _FixedShellTitle({required this.homeTitle, required this.progress});

  final String homeTitle;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.headlineMedium?.copyWith(
      fontSize: 30,
      fontWeight: FontWeight.w500,
      color: scheme.onSurface,
    );
    final p = progress.clamp(0.0, 1.0).toDouble();
    return ClipRect(
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (p < 1)
            Opacity(
              opacity: 1 - p,
              child: Transform.translate(
                offset: Offset(-36 * p, 0),
                child: AnimatedSwitcher(
                  duration:
                      (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, .12),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: Text(
                    homeTitle,
                    key: ValueKey(homeTitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
              ),
            ),
          if (p > 0)
            Opacity(
              opacity: p,
              child: Transform.translate(
                offset: Offset(36 * (1 - p), 0),
                child: Text('我的', maxLines: 1, style: style),
              ),
            ),
        ],
      ),
    );
  }
}
