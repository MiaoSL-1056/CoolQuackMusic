import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/startup_page.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../pages/about_page.dart';
import '../pages/home_page.dart';
import '../pages/local_songs_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../player/player_route.dart';
import '../widgets/locate_current_song_button.dart';
import '../widgets/artwork.dart';
import '../widgets/queue_sheet.dart';
import 'cool_collection_page.dart';
import 'cool_downloads_page.dart';
import 'cool_guest_page.dart';
import 'cool_library_page.dart';
import 'cool_widgets.dart';

/// CoolQuack 壳层。
///
/// - 默认开屏：极简「收藏」页（可切到「下载」）；
/// - 顶部：悬浮玻璃胶囊（菜单 / 标题 / 搜索）；
/// - 底部：悬浮玻璃迷你播放器；
/// - 侧边栏：主页 / 我的 / 推荐（上）+ 设置 / 关于（下）；
///   左边缘右滑只轻量露出（peek），继续拖或点击展开；
///   展开时页面被整体右推，页面左边缘紧贴侧边栏右边缘，不改暗。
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

  /// 免登录进入：根内容换成游客本地页/游客首页，收藏/我的/推荐页面与入口都不构建。
  final bool guestMode;

  /// 游客页点「登录」时由 main 退出免登录态、显示登录页。
  final VoidCallback? onRequestLogin;

  @override
  State<CoolShell> createState() => _CoolShellState();
}

class _CoolShellState extends State<CoolShell>
    with SingleTickerProviderStateMixin {
  /// 0 = 主页（收藏），1 = 我的，2 = 推荐。
  late int _tab = widget.startupPage.coolTab;
  late bool _homeDownloads = widget.startupPage.coolDownload;
  bool _homeLocal = false;
  // 免登录默认进入本地音乐，而不是游客首页。
  bool _guestShowLocal = true;
  final GlobalKey<CoolCollectionPageState> _collectionKey =
      GlobalKey<CoolCollectionPageState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final _CoolNavigatorObserver _routeObserver = _CoolNavigatorObserver(
    _onNestedRouteDepthChanged,
  );
  int _nestedRouteDepth = 1;
  final ValueNotifier<int> _rootRevision = ValueNotifier(0);
  final ValueNotifier<double> _miniLift = ValueNotifier(0.0);
  bool _miniDragging = false;

  static const double _sideW = 220;
  static const double _peek = .085;

  /// 侧边栏进度：0 关闭，~0.085 轻量露出（peek），1 展开。
  late final AnimationController _side = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  double _dragStartValue = 0;
  double _dragAccum = 0;

  /// 一次横向列表到达左边缘后的右滑是否已触发打开；每次 pointer down
  /// 复位，避免连续 overscroll 重复调用。
  bool _overscrollOpenGuard = false;

  /// 横向内容优先滚动；滚动到最左边缘后继续右滑（Clamping 的
  /// OverscrollNotification，或 Bouncing 的 ScrollUpdate 负偏移）才打开
  /// 侧栏。竖向页面没有横向手势竞争，仍由外层 GestureDetector 打开。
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
    _animateSide(1, bouncy: true);
    return false;
  }

  void _onContentPointerDown(PointerDownEvent event) {
    _overscrollOpenGuard = false;
  }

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
      _animateSide(1, bouncy: true);
    } else if (v > .30) {
      _animateSide(1, bouncy: true);
    } else if (v > .015) {
      _animateSide(_peek);
    } else {
      _animateSide(0);
    }
    _dragAccum = 0;
  }

  /// 侧栏露出时，透明区域接收轻点关闭和左右拖动；不添加变暗遮罩。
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
    setState(() {
      _tab = t;
      // 点侧栏「收藏」回到收藏列表；启动页为「下载」时也能切回来。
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
    _miniLift.dispose();
    _rootRevision.dispose();
    super.dispose();
  }

  Future<void> _openPlayerFromMini() async {
    _miniDragging = false;
    _miniLift.value = 1;
    try {
      await PlayerPageRoute.open(
        context,
        player: widget.player,
        auth: widget.auth,
      );
    } finally {
      if (mounted) _miniLift.value = 0;
    }
  }

  void _onMiniDragStart(DragStartDetails details) {
    _miniDragging = true;
    _miniLift.value = 0;
  }

  void _onMiniDragUpdate(DragUpdateDetails details) {
    final next = (_miniLift.value - (details.primaryDelta ?? 0)).clamp(
      0.0,
      1.0,
    );
    _miniLift.value = next;
  }

  void _onMiniDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final shouldOpen = _miniLift.value > .22 || velocity < -320;
    _miniDragging = false;
    if (shouldOpen) {
      _openPlayerFromMini();
    } else {
      _miniLift.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 透明以露出全局 CQ 底色，供标题栏/侧栏/胶囊的玻璃折射。
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          AnimatedBuilder(
            animation: _side,
            builder: (context, child) => Transform.translate(
              offset: Offset(_sideW * _side.value, 0),
              child: child,
            ),
            child: _main(context),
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

  /// 内容优先：横向歌单/PageView 会先拿到普通横拖；到达左边缘后继续右滑
  /// 产生的 Overscroll 才打开侧栏。竖向页面/无横向内容由外层 GestureDetector
  /// 正常打开。Listener 只用于每次 pointer down 复位 overscroll 防重标志，
  /// 不抢任何手势。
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
      // 内容、标题栏、迷你播放器和定位按钮全部是 Positioned；没有
      // 非定位子项时 Stack 在松约束下会收缩为 0，必须显式铺满。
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
        // 标题栏只在 CQ 根页显示；二级页面保留自己的标题栏。
        if (_nestedRouteDepth <= 1)
          Positioned(
            key: const ValueKey('cq-top-bar'),
            top: topInset + 12,
            left: 12,
            right: 12,
            child: _topBar(context),
          ),
        // 全局播放控制框由壳层常驻，不跟着二级页面重建/消失。
        Positioned(
          key: const ValueKey('cq-mini-player'),
          left: 12,
          right: 12,
          bottom: 12 + bottomInset,
          child: _miniPlayer(context),
        ),
        // 根主页的定位按钮：与长播放框右缘对齐。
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
            return LocalSongsPage(
              player: widget.player,
              auth: widget.auth,
              localMusic: widget.localMusic,
              embedded: true,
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
        return IndexedStack(
          index: _tab,
          children: [
            _homeLocal
                ? LocalSongsPage(
                    player: widget.player,
                    auth: widget.auth,
                    localMusic: widget.localMusic,
                    embedded: true,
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
        );
      },
    );
  }

  Widget _topBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return CoolGlassPanel(
      height: 54,
      radius: 27,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: '菜单',
            onPressed: _openSidebar,
            icon: Icon(
              Icons.menu_rounded,
              size: 28,
              color: dark ? Colors.white : Colors.black,
            ),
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
      child: AnimatedBuilder(
        animation: widget.player,
        builder: (context, _) {
          final song = widget.player.currentSong;
          final reduceMotion =
              MediaQuery.maybeDisableAnimationsOf(context) ?? false;
          return _MiniPlayerReveal(
            reduceMotion: reduceMotion,
            child: song == null
                ? null
                : ValueListenableBuilder<double>(
                    key: const ValueKey('cq-mini-present'),
                    valueListenable: _miniLift,
                    builder: (context, lift, _) {
                      return AnimatedContainer(
                        duration: _miniDragging
                            ? Duration.zero
                            : const Duration(milliseconds: 240),
                        curve: lift == 0
                            ? Curves.easeOutBack
                            : Curves.easeOutCubic,
                        transformAlignment: Alignment.bottomCenter,
                        transform:
                            Matrix4.translationValues(0, -lift * 22, 0) *
                            Matrix4.diagonal3Values(
                              1 + lift * .03,
                              1 + lift * .03,
                              1,
                            ),
                        child: CoolGlassPanel(
                          height: 64,
                          radius: 32,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _openPlayerFromMini();
                            },
                            onVerticalDragStart: _onMiniDragStart,
                            onVerticalDragUpdate: _onMiniDragUpdate,
                            onVerticalDragEnd: _onMiniDragEnd,
                            child: Row(
                              children: [
                                Hero(
                                  tag: 'player_cover',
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                  tooltip: widget.player.isPlaying
                                      ? '暂停'
                                      : '播放',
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
                                  onPressed: () =>
                                      showQueueSheet(context, widget.player),
                                  icon: const Icon(Icons.queue_music_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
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
          child: CoolGlassPanel(
            height: double.infinity,
            radius: 30,
            child: ColoredBox(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0x9915171B)
                  : const Color(0x99F5F7FA),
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
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                  letterSpacing: -.2,
                                ),
                              ),
                            ),
                            CoolGlassIconButton(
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
                          ],
                        ),
                      ),
                      if (widget.guestMode) ...[
                        _sideItem(
                          icon: Icons.library_music_rounded,
                          label: '本地',
                          accent: const Color(0xFF34C759),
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
                          accent: const Color(0xFF5856D6),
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
                          accent: const Color(0xFFFF3B30),
                          selected: _tab == 0 && !_homeDownloads && !_homeLocal,
                          onTap: () => _goTab(0),
                        ),
                        const SizedBox(height: 7),
                        _sideItem(
                          icon: Icons.library_music_rounded,
                          label: '本地',
                          accent: const Color(0xFF34C759),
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
                          accent: const Color(0xFF007AFF),
                          selected: _tab == 1,
                          onTap: () => _goTab(1),
                        ),
                        const SizedBox(height: 7),
                        _sideItem(
                          icon: Icons.explore_rounded,
                          label: '推荐',
                          accent: const Color(0xFFFF9500),
                          selected: _tab == 2,
                          onTap: () => _goTab(2),
                        ),
                      ],
                      const Spacer(),
                      _sideItem(
                        icon: Icons.settings_rounded,
                        label: '设置',
                        accent: const Color(0xFF8E8E93),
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
                        accent: const Color(0xFF32ADE6),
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
      ),
    );
  }

  Widget _sideItem({
    required IconData icon,
    required String label,
    required Color accent,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final content = Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: selected ? .24 : .16),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, size: 21, color: accent),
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
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: .13)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? scheme.primary.withValues(alpha: .18)
                : Colors.transparent,
          ),
        ),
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

class _MiniPlayerReveal extends StatefulWidget {
  const _MiniPlayerReveal({required this.child, required this.reduceMotion});

  final Widget? child;
  final bool reduceMotion;

  @override
  State<_MiniPlayerReveal> createState() => _MiniPlayerRevealState();
}

class _MiniPlayerRevealState extends State<_MiniPlayerReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    reverseDuration: const Duration(milliseconds: 200),
    value: widget.child == null ? 0 : 1,
  )..addStatusListener(_onStatus);
  late final CurvedAnimation _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
    reverseCurve: Curves.easeIn,
  );
  late final CurvedAnimation _motion = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
    reverseCurve: Curves.easeInCubic,
  );
  Widget? _visibleChild;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.child == null &&
        _visibleChild != null &&
        mounted) {
      setState(() => _visibleChild = null);
    }
  }

  @override
  void initState() {
    super.initState();
    _visibleChild = widget.child;
  }

  @override
  void didUpdateWidget(covariant _MiniPlayerReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reduceMotion) {
      _controller.stop();
      _controller.value = widget.child == null ? 0 : 1;
      _visibleChild = widget.child;
      return;
    }
    if (widget.child != null) {
      _visibleChild = widget.child;
      _controller.forward();
    } else if (_visibleChild != null) {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.reduceMotion) {
      return widget.child ??
          const SizedBox.shrink(key: ValueKey('cq-mini-empty'));
    }
    final visibleChild = _visibleChild;
    if (visibleChild == null) {
      return const SizedBox.shrink(key: ValueKey('cq-mini-empty'));
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, .42),
          end: Offset.zero,
        ).animate(_motion),
        child: ScaleTransition(
          scale: Tween<double>(begin: .9, end: 1).animate(_motion),
          child: visibleChild,
        ),
      ),
    );
  }
}

/// CQ 标题栏放大镜：圆环与手柄统一 2.2px 笔画，避免 Material 图标粗细不一。
class _CoolNavigatorObserver extends NavigatorObserver {
  _CoolNavigatorObserver(this.onDepthChanged);

  final ValueChanged<int> onDepthChanged;
  var _depth = 1;

  void _emit() => onDepthChanged(_depth < 1 ? 1 : _depth);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // 初始路由 previousRoute 为空，仍视为根页（depth=1）；后续页每推一层
    // +1，避免依赖初始 didPush 是否上报导致顶栏显隐错位。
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
