import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../core/utils/app_haptics.dart';
import '../../models/startup_page.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../pages/about_page.dart';
import '../pages/home_page.dart';
import 'cool_local_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../player/player_cover_hero.dart';
import '../player/player_route.dart';
import '../widgets/locate_current_song_button.dart';
import '../widgets/artwork.dart';
import '../widgets/queue_sheet.dart';
import 'cool_collection_page.dart';
import 'cool_downloads_page.dart';
import 'cool_guest_page.dart';
import 'cool_library_page.dart';
import 'cool_widgets.dart';

class CoolShell extends StatefulWidget {
  const CoolShell({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
    required this.downloads,
    required this.theme,
    required this.localMusic,
    this.startupPage = StartupPage.favorite,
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
  State<CoolShell> createState() => _CoolShellState();
}

class _CoolShellState extends State<CoolShell> with TickerProviderStateMixin {
  late int _tab = widget.startupPage.coolTab;
  late bool _homeDownloads = widget.startupPage.coolDownload;
  bool _homeLocal = false;

  bool _guestShowLocal = true;
  final GlobalKey<CoolCollectionPageState> _collectionKey =
      GlobalKey<CoolCollectionPageState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final _CoolNavigatorObserver _routeObserver = _CoolNavigatorObserver(
    _onNestedRouteDepthChanged,
  );
  int _nestedRouteDepth = 1;
  final ValueNotifier<int> _rootRevision = ValueNotifier(0);
  final GlobalKey _miniOriginKey = GlobalKey();
  final ValueNotifier<double> _miniLift = ValueNotifier(0.0);
  bool _miniDragging = false;

  static const double _sideW = 182;

  late final AnimationController _side = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  late final AnimationController _tabSwitch = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  void _playTabSwitch() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _tabSwitch.forward(from: 0);
  }

  double _dragStartValue = 0;
  double _dragAccum = 0;
  bool _overscrollOpenGuard = false;

  void _animateSide(double target, {bool bouncy = false}) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _side.value = target;
      return;
    }
    _side.animateTo(
      target,
      duration: Duration(milliseconds: target > _side.value ? 220 : 170),
      curve: Curves.easeOutCubic,
    );
  }

  void _openSidebar() {
    AppHaptics.lightImpact(HapticCategory.navigation);
    _animateSide(1, bouncy: true);
  }

  void _closeSidebar() => _animateSide(0);

  void _onEdgeUpdate(DragUpdateDetails d) {
    final delta = d.primaryDelta ?? 0;
    _dragAccum += delta;
    _side.value = (_side.value + delta / _sideW).clamp(0.0, 1.0);
  }

  void _onEdgeStart(DragStartDetails d) {
    _dragStartValue = _side.value;
    _dragAccum = 0;
  }

  void _onEdgeEnd(DragEndDetails d) {
    final v = _side.value;
    final velocity = d.velocity.pixelsPerSecond.dx;
    final leftSwipe = _dragAccum < -24 || velocity < -300;
    final rightSwipe = _dragAccum > 24 || velocity > 300;
    if (_dragStartValue > .01 && leftSwipe) {
      _animateSide(0);
    } else if (rightSwipe && v > .15) {
      AppHaptics.lightImpact(HapticCategory.navigation);
      _animateSide(1, bouncy: true);
    } else if (v > .45) {
      AppHaptics.lightImpact(HapticCategory.navigation);
      _animateSide(1, bouncy: true);
    } else {
      _animateSide(0);
    }
    _dragAccum = 0;
  }

  Widget _closeLayer() {
    return AnimatedBuilder(
      animation: _side,
      builder: (context, _) {
        if (_side.value <= .01) return const SizedBox.shrink();
        return Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeSidebar,
            onHorizontalDragStart: _onEdgeStart,
            onHorizontalDragUpdate: _onEdgeUpdate,
            onHorizontalDragEnd: _onEdgeEnd,
            child: const SizedBox.expand(),
          ),
        );
      },
    );
  }

  void _goTab(int t) {
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    _playTabSwitch();
    setState(() {
      _tab = t;

      if (t == 0) {
        _homeDownloads = false;
        _homeLocal = false;
      }
    });
    _rootRevision.value++;
    _closeSidebar();
  }

  void _openSearch() {
    _navigatorKey.currentState?.push(
      searchPageRoute(
        builder: (_) => SearchPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          initialSourceId: widget.guestMode ? 'netease' : null,
        ),
      ),
    );
  }

  void _openSettings() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          theme: widget.theme,
          downloads: widget.downloads,
          cache: widget.cache,
          localMusic: widget.localMusic,
          lockUiStyle: widget.guestMode,
        ),
      ),
    );
  }

  void _openAbout() {
    _navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => AboutPage(api: widget.api)),
    );
  }

  void _onNestedRouteDepthChanged(int depth) {
    if (!mounted || _nestedRouteDepth == depth) return;
    setState(() => _nestedRouteDepth = depth);
  }

  @override
  void dispose() {
    _side.dispose();
    _tabSwitch.dispose();
    _miniLift.dispose();
    _rootRevision.dispose();
    super.dispose();
  }

  Rect? _miniOrigin() {
    final box = _miniOriginKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _openPlayerFromMini() {
    PlayerPageRoute.open(
      context,
      player: widget.player,
      auth: widget.auth,
      origin: _miniOrigin(),
    );
  }

  void _onMiniDragStart(DragStartDetails details) {
    _miniDragging = true;
    _miniLift.value = 0;
  }

  void _onMiniDragUpdate(DragUpdateDetails details) {
    final next = (_miniLift.value - (details.primaryDelta ?? 0) * .35).clamp(
      0.0,
      36.0,
    );
    _miniLift.value = next;
  }

  void _onMiniDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;

    final shouldOpen = velocity < -650;
    _miniDragging = false;
    if (shouldOpen) {
      _miniLift.value = 0;
      _openPlayerFromMini();
      return;
    }

    if (velocity >= 0) {
      _miniLift.value = 0;
      return;
    }

    _miniLift.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          AnimatedBuilder(
            animation: _side,
            builder: (context, child) => Transform.translate(
              offset: Offset(_sideW * _side.value, 0),
              child: child,
            ),
            child: RepaintBoundary(child: _main(context)),
          ),
          _closeLayer(),
          _sidebar(context),
          _edge(),
        ],
      ),
    );
  }

  String get _title {
    if (widget.guestMode) return _guestShowLocal ? '本地' : '首页';
    if (_tab == 1) return '我的';
    if (_tab == 2) return '推荐';
    if (_homeLocal) return '本地';
    return _homeDownloads ? '下载' : '收藏';
  }

  bool _onEdgeScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.horizontal) return false;
    double beyondStart;
    if (notification is OverscrollNotification) {
      if (metrics.pixels > metrics.minScrollExtent + 0.5) return false;
      beyondStart = -notification.overscroll;
    } else if (notification is ScrollUpdateNotification) {
      beyondStart = metrics.minScrollExtent - metrics.pixels;
    } else {
      return false;
    }
    if (beyondStart <= 24) return false;
    if (_overscrollOpenGuard || _side.value > .01) return false;
    _overscrollOpenGuard = true;
    AppHaptics.lightImpact(HapticCategory.navigation);
    _animateSide(1, bouncy: true);
    return false;
  }

  void _onContentPointerDown(PointerDownEvent event) {
    _overscrollOpenGuard = false;
  }

  Widget _wrapContentSwipe(Widget child) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onContentPointerDown,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onEdgeScroll,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _onEdgeStart,
          onHorizontalDragUpdate: _onEdgeUpdate,
          onHorizontalDragEnd: _onEdgeEnd,
          child: child,
        ),
      ),
    );
  }

  Widget _main(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          key: const ValueKey('cq-main-content'),
          child: _wrapContentSwipe(
            NavigatorPopHandler<Object?>(
              onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
              child: Navigator(
                key: _navigatorKey,
                observers: [_routeObserver],
                onGenerateRoute: (settings) => MaterialPageRoute<void>(
                  settings: settings,
                  builder: _tabStack,
                ),
              ),
            ),
          ),
        ),

        if (_nestedRouteDepth <= 1)
          Positioned(
            key: const ValueKey('cq-top-bar'),
            top: topInset + 12,
            left: 12,
            right: 12,
            child: _topBar(context),
          ),

        Positioned(
          key: const ValueKey('cq-mini-player'),
          left: 12,
          right: 12,
          bottom: 12 + bottomInset,
          child: RepaintBoundary(child: _miniPlayer(context)),
        ),

        if (!widget.guestMode && _nestedRouteDepth <= 1)
          AnimatedBuilder(
            key: const ValueKey('cq-locate'),
            animation: widget.player,
            builder: (context, _) {
              if (widget.player.currentSong == null) {
                return const SizedBox.shrink();
              }
              return Positioned(
                right: 12,
                bottom: 12 + bottomInset + 64 + 8,
                child: LocateCurrentSongButton(
                  size: 40,
                  onPressed: () {
                    if (_tab != 0 || _homeDownloads || _homeLocal) {
                      _navigatorKey.currentState?.popUntil(
                        (route) => route.isFirst,
                      );
                      setState(() {
                        _tab = 0;
                        _homeDownloads = false;
                        _homeLocal = false;
                      });
                      _rootRevision.value++;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        _collectionKey.currentState?.locateCurrentSong();
                      });
                      return;
                    }
                    _collectionKey.currentState?.locateCurrentSong();
                  },
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _tabStack(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: _rootRevision,
      builder: (context, _, __) {
        final pagePad = MediaQuery.paddingOf(context).top + 76;
        if (widget.guestMode) {
          if (_guestShowLocal) {
            return CoolLocalSongsPage(
              player: widget.player,
              auth: widget.auth,
              localMusic: widget.localMusic,
              topPadding: pagePad.toDouble(),
            );
          }
          return CoolGuestPage(
            api: widget.api,
            auth: widget.auth,
            player: widget.player,
            topPadding: pagePad.toDouble(),
            onRequestLogin: widget.onRequestLogin,
          );
        }
        return AnimatedBuilder(
          animation: _tabSwitch,
          child: IndexedStack(
            index: _tab,
            children: [
              _homeLocal
                  ? CoolLocalSongsPage(
                      player: widget.player,
                      auth: widget.auth,
                      localMusic: widget.localMusic,
                      topPadding: pagePad.toDouble(),
                    )
                  : _homeDownloads
                  ? CoolDownloadsPage(
                      auth: widget.auth,
                      player: widget.player,
                      downloads: widget.downloads,
                      topPadding: pagePad.toDouble(),
                    )
                  : CoolCollectionPage(
                      key: _collectionKey,
                      api: widget.api,
                      auth: widget.auth,
                      player: widget.player,
                      topPadding: pagePad.toDouble(),
                    ),
              CoolLibraryPage(
                api: widget.api,
                auth: widget.auth,
                player: widget.player,
                downloads: widget.downloads,
                localMusic: widget.localMusic,
                topPadding: pagePad.toDouble(),
              ),
              HomePage(
                key: const ValueKey('cool-md3-recommend-home'),
                api: widget.api,
                auth: widget.auth,
                player: widget.player,
                cache: widget.cache,
                theme: widget.theme,
                downloads: widget.downloads,
                localMusic: widget.localMusic,
                sectionIndex: 1,
                fixedHeaderInShell: true,
                flatCq: true,
              ),
            ],
          ),
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(_tabSwitch.value);
            return Opacity(
              opacity: 0.55 + 0.45 * t,
              child: Transform.translate(
                offset: Offset(0, (1 - t) * 10),
                child: child,
              ),
            );
          },
        );
      },
    );
  }

  Widget _topBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CoolGlassPanel(
      height: 54,
      radius: 27,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: '菜单',
            onPressed: _openSidebar,
            icon: const Icon(Icons.menu_rounded),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              _title,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                letterSpacing: -.2,
                color: scheme.onSurface,
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _openSearch();
            },
            child: SizedBox(
              width: 46,
              height: 46,
              child: Center(
                child: _CqSearchGlyph(size: 25, color: scheme.onSurface),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _miniPlayer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: _miniOriginKey,
      child: AnimatedBuilder(
        animation: widget.player,
        builder: (context, _) {
          final song = widget.player.currentSong;
          if (song == null) return const SizedBox.shrink();
          final panel = RepaintBoundary(
            child: CoolGlassPanel(
              height: 64,
              radius: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _openPlayerFromMini,
                onVerticalDragStart: _onMiniDragStart,
                onVerticalDragUpdate: _onMiniDragUpdate,
                onVerticalDragEnd: _onMiniDragEnd,
                child: Row(
                  children: [
                    Hero(
                      tag: kPlayerCoverHeroTag,
                      flightShuttleBuilder:
                          (
                            flightContext,
                            animation,
                            direction,
                            fromContext,
                            toContext,
                          ) => buildPlayerCoverFlightShuttle(
                            flightContext,
                            animation,
                            direction,
                            fromContext,
                            toContext,
                            song.coverUrl,
                          ),
                      child: ClipPath(
                        clipper: ShapeBorderClipper(
                          shape: const CircleBorder(),
                        ),
                        child: Artwork(
                          url: song.coverUrl,
                          size: 46,
                          borderRadius: 23,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: widget.player.isPlaying ? '暂停' : '播放',
                      iconSize: 22,
                      color: scheme.onSurface,
                      onPressed: widget.player.isPreparing
                          ? null
                          : widget.player.togglePlay,
                      icon: Icon(
                        widget.player.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: '播放列表',
                      iconSize: 20,
                      color: scheme.onSurfaceVariant,
                      onPressed: () => showQueueSheet(context, widget.player),
                      icon: const Icon(Icons.queue_music_rounded),
                    ),
                  ],
                ),
              ),
            ),
          );
          return ValueListenableBuilder<double>(
            valueListenable: _miniLift,

            child: panel,
            builder: (context, lift, child) => AnimatedContainer(
              duration: _miniDragging
                  ? Duration.zero
                  : const Duration(milliseconds: 420),
              curve: Curves.elasticOut,
              transform: Matrix4.translationValues(0, -lift, 0),
              child: child,
            ),
          );
        },
      ),
    );
  }

  Widget _sidebar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _side,
      builder: (context, child) {
        final p = _side.value;
        if (p <= 0) return const SizedBox.shrink();
        return Transform.translate(
          offset: Offset(-_sideW * (1 - p), 0),
          child: child,
        );
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _onEdgeStart,
        onHorizontalDragUpdate: _onEdgeUpdate,
        onHorizontalDragEnd: _onEdgeEnd,
        child: SizedBox(
          width: _sideW,
          height: double.infinity,

          child: Container(
            color: Colors.transparent,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 28, 12, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 4, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'CoolQuack',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                                letterSpacing: -.2,
                              ),
                            ),
                          ),
                          Transform.translate(
                            offset: const Offset(8, 0),
                            child: CoolGlassIconButton(
                              semanticLabel: '切换深浅色',
                              icon:
                                  Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                              onPressed: () {
                                final dark =
                                    Theme.of(context).brightness ==
                                    Brightness.dark;
                                widget.theme.setThemeMode(
                                  dark ? ThemeMode.light : ThemeMode.dark,
                                );
                                if (mounted) setState(() {});
                              },
                              size: 38,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.guestMode) ...[
                      _sideItem(
                        icon: Icons.library_music_rounded,
                        label: '本地',
                        selected: _guestShowLocal,
                        onTap: () {
                          _navigatorKey.currentState?.popUntil(
                            (route) => route.isFirst,
                          );
                          setState(() => _guestShowLocal = true);
                          _rootRevision.value++;
                          _closeSidebar();
                        },
                      ),
                      const SizedBox(height: 7),
                      _sideItem(
                        icon: Icons.home_rounded,
                        label: '首页',
                        selected: !_guestShowLocal,
                        onTap: () {
                          _navigatorKey.currentState?.popUntil(
                            (route) => route.isFirst,
                          );
                          setState(() => _guestShowLocal = false);
                          _rootRevision.value++;
                          _closeSidebar();
                        },
                      ),
                    ] else ...[
                      _sideItem(
                        icon: Icons.music_note_rounded,
                        label: '收藏',
                        selected: _tab == 0 && !_homeDownloads && !_homeLocal,
                        onTap: () => _goTab(0),
                      ),
                      const SizedBox(height: 7),
                      _sideItem(
                        icon: Icons.library_music_rounded,
                        label: '本地',
                        selected: _tab == 0 && _homeLocal,
                        onTap: () {
                          _navigatorKey.currentState?.popUntil(
                            (route) => route.isFirst,
                          );
                          setState(() {
                            _tab = 0;
                            _homeDownloads = false;
                            _homeLocal = true;
                          });
                          _rootRevision.value++;
                          _closeSidebar();
                        },
                      ),
                      const SizedBox(height: 7),
                      _sideItem(
                        icon: Icons.person_rounded,
                        label: '我的',
                        selected: _tab == 1,
                        onTap: () => _goTab(1),
                      ),
                      const SizedBox(height: 7),
                      _sideItem(
                        icon: Icons.explore_rounded,
                        label: '推荐',
                        selected: _tab == 2,
                        onTap: () => _goTab(2),
                      ),
                    ],
                    const Spacer(),
                    _sideItem(
                      icon: Icons.settings_rounded,
                      label: '设置',
                      selected: false,
                      onTap: () {
                        _closeSidebar();
                        _openSettings();
                      },
                    ),
                    const SizedBox(height: 7),
                    _sideItem(
                      icon: Icons.info_outline_rounded,
                      label: '关于',
                      selected: false,
                      onTap: () {
                        _closeSidebar();
                        _openAbout();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sideItem({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final content = Row(
      children: [
        Icon(
          icon,
          size: 21,
          color: selected ? scheme.primary : scheme.onSurface,
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: 16,
            height: 1.2,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : scheme.onSurface,
          ),
        ),
      ],
    );
    return CoolPress(
      scale: .97,
      onTap: onTap,
      child: Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        child: content,
      ),
    );
  }

  Widget _edge() {
    return AnimatedBuilder(
      animation: _side,
      builder: (context, _) {
        final open = _side.value > .5;
        return Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 26,
          child: IgnorePointer(
            ignoring: open,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openSidebar,
              onHorizontalDragStart: _onEdgeStart,
              onHorizontalDragUpdate: _onEdgeUpdate,
              onHorizontalDragEnd: _onEdgeEnd,
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }
}

class _CoolNavigatorObserver extends NavigatorObserver {
  _CoolNavigatorObserver(this.onDepthChanged);

  final ValueChanged<int> onDepthChanged;
  var _depth = 1;

  void _emit() => onDepthChanged(_depth < 1 ? 1 : _depth);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _depth = previousRoute == null ? 1 : (_depth + 1).clamp(1, 1000);
    _emit();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _depth = (_depth - 1).clamp(1, 1000);
    _emit();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _depth = (_depth - 1).clamp(1, 1000);
    _emit();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null && oldRoute == null) {
      _depth = (_depth + 1).clamp(1, 1000);
      _emit();
    }
  }
}

class _CqSearchGlyph extends StatelessWidget {
  const _CqSearchGlyph({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _CqSearchPainter(color),
    );
  }
}

class _CqSearchPainter extends CustomPainter {
  _CqSearchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.088;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final radius = size.width * 0.29;
    final center = Offset(size.width * 0.425, size.height * 0.425);
    canvas.drawCircle(center, radius, paint);
    final start = center + Offset(radius * .70, radius * .70);
    canvas.drawLine(
      start,
      Offset(size.width * .865, size.height * .865),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CqSearchPainter oldDelegate) =>
      oldDelegate.color != color;
}
