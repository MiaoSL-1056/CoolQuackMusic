import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../../models/startup_page.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../form_factor.dart';
import '../pages/about_page.dart';
import '../pages/home_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../player/player_route.dart';
import '../player/player_morph_geometry.dart';
import '../player/player_backdrops.dart';
import '../widgets/locate_current_song_button.dart';
import '../widgets/artwork.dart';
import '../widgets/queue_sheet.dart';
import 'cool_collection_page.dart';
import 'cool_glass_scope.dart';
import 'cool_downloads_page.dart';
import 'cool_guest_page.dart';
import 'cool_library_page.dart';
import 'cool_local_page.dart';
import 'cool_theme.dart';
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

class _CoolShellState extends State<CoolShell> with TickerProviderStateMixin {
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
  bool _openingPlayer = false;
  bool _playerOpen = false;
  bool _hideMiniBehindPlayer = false;
  bool _playerPageReady = false;
  bool _pendingReveal = false;
  bool _playerRevealed = false;
  double _lastMiniLift = 0;
  /// CQ 胶囊展开时壳层推进的整页淡入，和 PlayerPage 的 morph 分离：
  /// morph 负责胶囊/控件的形状与淡出，reveal 只在首帧 ready 后淡入。
  final ValueNotifier<double> _playerReveal = ValueNotifier<double>(0.0);
  late final AnimationController _playerRevealController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  )..addListener(() {
      _playerReveal.value = Curves.easeOutCubic.transform(
        _playerRevealController.value.clamp(0.0, 1.0).toDouble(),
      );
    });
  static const double _playerRevealAt = .85;
  int _tabMotionRevision = 0;
  late final AnimationController _morph = AnimationController.unbounded(
    vsync: this,
    value: 0,
  )..addListener(() => _miniLift.value = _morph.value);

  static const double _sideW = 180;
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
      duration: Duration(milliseconds: target > _side.value ? 280 : 240),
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
      _tabMotionRevision++;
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
  void initState() {
    super.initState();
    _lastMiniLift = _miniLift.value;
    _miniLift.addListener(_onMiniLiftChanged);
  }

  @override
  void dispose() {
    _miniLift.removeListener(_onMiniLiftChanged);
    _playerRevealController.dispose();
    _playerReveal.dispose();
    _side.dispose();
    _morph.dispose();
    _miniLift.dispose();
    _rootRevision.dispose();
    super.dispose();
  }

  Future<void> _animateMorphTo(
    double target, {
    double velocity = 0,
  }) async {
    _morph.stop();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _morph.value = target;
      _miniLift.value = target;
      return;
    }
    _morph.value = _miniLift.value;
    // 带速度的欠阻尼弹簧：松手后自然延续手指速度，中途可被新拖拽打断。
    final simulation = SpringSimulation(
      SpringDescription(mass: 1, stiffness: 260, damping: 26),
      _miniLift.value,
      target,
      velocity,
    );
    try {
      await _morph.animateWith(simulation).orCancel;
    } on TickerCanceled {
      // 手势中途接管时由新的动画继续。
    }
  }

  void _onMiniLiftChanged() {
    final value = _miniLift.value;
    // 收起时（进度在下降）让胶囊背景恢复，覆盖住正在淡出的播放页底部。
    if (_playerRevealed && value < .999 && value < _lastMiniLift) {
      _playerRevealed = false;
    }
    _lastMiniLift = value;
    _maybeRevealPlayer();
  }

  void _maybeRevealPlayer() {
    if (!mounted || !_pendingReveal || !_playerPageReady || !_openingPlayer) {
      return;
    }
    if (_miniLift.value < _playerRevealAt) return;
    _pendingReveal = false;
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (disableAnimations) {
      _playerRevealController.value = 1;
      _playerReveal.value = 1;
      _markPlayerRevealed();
      return;
    }
    _playerRevealController.forward(from: 0).whenComplete(_markPlayerRevealed);
  }

  void _onPlayerFirstFrame() {
    _playerPageReady = true;
    _maybeRevealPlayer();
  }

  void _markPlayerRevealed() {
    if (!mounted || !_openingPlayer) return;
    _playerRevealed = true;
    if (!_hideMiniBehindPlayer) {
      setState(() => _hideMiniBehindPlayer = true);
    }
  }

  void _preparePlayerOpening() {
    _playerPageReady = false;
    _pendingReveal = false;
    _playerRevealed = false;
    _hideMiniBehindPlayer = false;
    _playerRevealController.stop();
    _playerRevealController.value = 0;
    _playerReveal.value = 0;
  }

  /// 播放页手势接管 morph 时停掉壳层弹簧；并确保页面已完全显形再允许收起。
  void _interruptShellMorph() {
    if (_morph.isAnimating) _morph.stop();
    _pendingReveal = false;
    _playerRevealController.stop();
    if (_playerRevealController.value < 1) {
      _playerRevealController.value = 1;
    }
    _playerReveal.value = 1;
    _markPlayerRevealed();
  }

  Future<void> _pushPlayer() async {
    if (_openingPlayer || !mounted) return;
    if (widget.player.currentSong == null) {
      _miniLift.value = 0;
      return;
    }
    _openingPlayer = true;
    _playerOpen = true;
    final useMorph = _canMorphMini;
    _playerPageReady = false;
    _pendingReveal = useMorph;
    try {
      final route = PlayerPageRoute.open(
        context,
        player: widget.player,
        auth: widget.auth,
        morph: useMorph ? _miniLift : null,
        coolMorph: useMorph,
        reveal: useMorph ? _playerReveal : null,
        onFirstFrame: useMorph ? _onPlayerFirstFrame : null,
        onMorphInterrupt: useMorph ? _interruptShellMorph : null,
      );
      if (!useMorph) {
        Future<void>.delayed(const Duration(milliseconds: 300), () {
          if (!mounted || !_playerOpen) return;
          setState(() => _hideMiniBehindPlayer = true);
        });
      }
      await route;
    } finally {
      _openingPlayer = false;
      _playerOpen = false;
      _hideMiniBehindPlayer = false;
      _pendingReveal = false;
      _playerPageReady = false;
      _playerRevealed = false;
      if (mounted) {
        _morph.stop();
        _morph.value = 0;
        _miniLift.value = 0;
      }
    }
  }

  Future<void> _openPlayerFromMini() async {
    if (widget.player.currentSong == null || _openingPlayer) return;
    _miniDragging = false;
    if (!_canMorphMini) {
      await _pushPlayer();
      return;
    }
    _preparePlayerOpening();
    // 先推入透明播放页，等首帧 ready 与壳动画到位后再让壳层淡入页面；
    // 动画不再等 push 完成才开始。
    _pushPlayer();
    _animateMorphTo(1);
  }

  bool get _canMorphMini {
    if (isDesktopFormFactor) return false;
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    return !(landscape && ThemeController.instance.carModeEnabled);
  }

  void _onMiniDragStart(DragStartDetails details) {
    if (!_canMorphMini) return;
    _miniDragging = true;
    _morph.stop();
  }

  void _onMiniDragUpdate(DragUpdateDetails details) {
    if (!_miniDragging || widget.player.currentSong == null) return;
    final size = MediaQuery.sizeOf(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final travel = math.max(160.0, size.height - bottom - 76);
    final delta = details.primaryDelta ?? 0;
    final next = (_miniLift.value - delta / travel).clamp(0.0, 1.0);
    _miniLift.value = next;
  }

  void _onMiniDragEnd(DragEndDetails details) {
    if (!_miniDragging) return;
    final velocityPx = details.primaryVelocity ?? 0;
    final travel = math.max(160.0, MediaQuery.sizeOf(context).height - 76);
    final normalizedVelocity = -velocityPx / travel;
    final shouldOpen =
        _miniLift.value > .30 || normalizedVelocity > 1.25;
    _miniDragging = false;
    if (shouldOpen) {
      if (_openingPlayer) return;
      _preparePlayerOpening();
      _pushPlayer();
      _animateMorphTo(1, velocity: normalizedVelocity);
    } else {
      _animateMorphTo(
        0,
        velocity: normalizedVelocity < 0 ? normalizedVelocity : 0,
      );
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
        Positioned.fill(
          key: const ValueKey('cq-mini-player'),
          child: _miniPlayer(context),
        ),
        // 根主页的定位按钮：与长播放框右缘对齐。
        if (!widget.guestMode && _nestedRouteDepth <= 1)
          AnimatedBuilder(
            key: const ValueKey('cq-locate'),
            animation: Listenable.merge([widget.player, _miniLift]),
            builder: (context, _) {
              if (widget.player.currentSong == null || _miniLift.value > .01) {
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
        return _CoolTabStack(
          index: _tab,
          revision: _tabMotionRevision,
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
            icon: Icon(
              Icons.menu_rounded,
              size: 24,
              color: scheme.onSurfaceVariant,
            ),
          ),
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
    return AnimatedBuilder(
      animation: Listenable.merge([widget.player, _miniLift]),
      builder: (context, _) {
        final song = widget.player.currentSong;
        if (song == null) {
          return const SizedBox.shrink(key: ValueKey('cq-mini-empty'));
        }
        final p = _miniLift.value.clamp(0.0, 1.0);
        if (_hideMiniBehindPlayer && p >= .999) {
          return const SizedBox.shrink(key: ValueKey('cq-mini-empty'));
        }
        final size = MediaQuery.sizeOf(context);
        final bottomInset = MediaQuery.paddingOf(context).bottom;
        final startTop = size.height - bottomInset - 12 - 64;
        final top = startTop * (1 - p);
        final inset = 12 * (1 - p);
        final bottom = (12 + bottomInset) * (1 - p);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: inset,
              right: inset,
              top: top,
              bottom: bottom,
              child: _miniMorphPanel(context, song, p, top, inset),
            ),
          ],
        );
      },
    );
  }

  Widget _miniMorphPanel(
    BuildContext context,
    Song song,
    double p,
    double panelTop,
    double panelLeft,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final target = PlayerMorphGeometry.resolve(
      screenSize: size,
      padding: padding,
    );
    final miniTop = size.height - padding.bottom - 12 - 64 + 9;
    final startCover = Rect.fromLTWH(20, miniTop, 46, 46);
    final globalCover = Rect.lerp(startCover, target.coverRect, p)!;
    final coverRect = globalCover.shift(Offset(-panelLeft, -panelTop));
    final coverRadius = 23 + (target.coverRadius - 23) * p;
    final radius = 32 * (1 - p);
    final rowOpacity = (1 - p * 2.1).clamp(0.0, 1.0);
    // 先让胶囊移动一小段距离，再逐渐抬出与播放页相同的背景；
    // 不走黑色实底，避免展开到全屏时露出黑屏。
    final surfaceOpacity = Curves.easeOutCubic.transform(
      ((p - .16) / .62).clamp(0.0, 1.0),
    );

    final cover = Positioned.fromRect(
      rect: coverRect,
      child: Hero(
        tag: 'player_cover',
        child: Artwork(
          url: song.coverUrl,
          size: 320,
          borderRadius: coverRadius,
        ),
      ),
    );
    final row = Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: 64,
      child: IgnorePointer(
        ignoring: p > .44,
        child: Opacity(
          opacity: rowOpacity,
          child: _miniRow(context, song, scheme),
        ),
      ),
    );
    final glass = CqGlassScope.glassEnabledOf(context);
    final Widget panel = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!_playerRevealed && surfaceOpacity > .001)
            Opacity(
              opacity: surfaceOpacity.clamp(0.0, 1.0).toDouble(),
              child: PlayerBackdrop(
                key: const ValueKey('cq-capsule-backdrop'),
                song: song,
                playing: false,
                pageVisible: true,
                staticPreview: true,
                blurSigma: 16,
              ),
            ),
          // 真实液态玻璃底层：整个拖动过程中保留折射/着色，不退化成普通磨砂。
          Positioned.fill(
            child: GlassContainer(
              useOwnLayer: true,
              allowElevation: false,
              glowIntensity: 0,
              quality: glass ? coolGlassQuality : GlassQuality.minimal,
              settings: glass
                  ? coolGlassSettings(context)
                  : coolFrostedSettings(context),
              shape: LiquidRoundedSuperellipse(borderRadius: radius),
              clipBehavior: Clip.antiAlias,
              child: const SizedBox.expand(),
            ),
          ),
          row,
          cover,
        ],
      ),
    );

    return GestureDetector(
      key: const ValueKey('cq-mini-present'),
      behavior: HitTestBehavior.opaque,
      onTap: _openingPlayer ? null : _openPlayerFromMini,
      onVerticalDragStart: _openingPlayer ? null : _onMiniDragStart,
      onVerticalDragUpdate: _openingPlayer ? null : _onMiniDragUpdate,
      onVerticalDragEnd: _openingPlayer ? null : _onMiniDragEnd,
      child: panel,
    );
  }

  Widget _miniRow(BuildContext context, Song song, ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const SizedBox(width: 46 + 12),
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
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: ColoredBox(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xE615171B)
                  : const Color(0xE6F5F7FA),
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
                            IconButton(
                              tooltip: '切换深浅色',
                              onPressed: () {
                                final dark =
                                    Theme.of(context).brightness ==
                                    Brightness.dark;
                                widget.theme.setThemeMode(
                                  dark ? ThemeMode.light : ThemeMode.dark,
                                );
                                if (mounted) setState(() {});
                              },
                              icon: Icon(
                                Theme.of(context).brightness == Brightness.dark
                                    ? Icons.light_mode_rounded
                                    : Icons.dark_mode_rounded,
                                color: scheme.onSurfaceVariant,
                                size: 22,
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
                              _tabMotionRevision++;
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
    return CoolPress(
      scale: .97,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SizedBox(
          height: 50,
          child: Row(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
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
          ),
        ),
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

/// 根页签容器：所有页面保持挂载以保留滚动/请求状态，仅当前页上屏。
/// 从侧栏切换时用 440ms 的轻微右滑接替，避免硬切；只做位移不做整屏透明层，
/// 减少大页面在转场时的合成开销。
class _CoolTabStack extends StatefulWidget {
  const _CoolTabStack({
    required this.index,
    required this.revision,
    required this.children,
  });

  final int index;
  final int revision;
  final List<Widget> children;

  @override
  State<_CoolTabStack> createState() => _CoolTabStackState();
}

class _CoolTabStackState extends State<_CoolTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 440),
    value: 1,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  @override
  void didUpdateWidget(covariant _CoolTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision == widget.revision &&
        oldWidget.index == widget.index) {
      return;
    }
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          Offstage(
            offstage: i != widget.index,
            child: TickerMode(
              enabled: i == widget.index,
              child: RepaintBoundary(
                child: i == widget.index
                    ? AnimatedBuilder(
                        animation: _curve,
                        child: widget.children[i],
                        builder: (context, child) {
                          final t = _curve.value;
                          return Transform.translate(
                            offset: Offset((1 - t) * 44, 0),
                            child: child,
                          );
                        },
                      )
                    : widget.children[i],
              ),
            ),
          ),
      ],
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
