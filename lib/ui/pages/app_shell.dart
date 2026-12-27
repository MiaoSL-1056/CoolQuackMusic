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
import 'package:shiyin_music/ui/theme/squircle.dart';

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

  /// 冷启动首个分区（设置 → 外观与个性化 → 启动页面，issue #45）。
  /// 默认推荐，与历史行为一致。
  final StartupPage startupPage;

  /// 免登录模式：CQ 壳层隐藏推荐/收藏/我的，显示游客首页/本地音乐。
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
  final GlobalKey<LibraryPageState> _libraryKey =
      GlobalKey<LibraryPageState>();
  late int _index; // 0=我的，1=推荐，2=排行榜，3=电台（启动页可配置）
  late int _lastHomeTab; // 最近浏览的首页子 tab（1=推荐, 2=排行榜, 3=电台）
  final _navigatorKey = GlobalKey<NavigatorState>();
  DateTime? _lastDoubleTapExecutedTime;
  /// 导航目的地「重复点选」的计时窗口（单击不动作，双击回顶刷新）。
  DateTime? _lastDestTapTime;


  @override
  void initState() {
    super.initState();
    _index = widget.startupPage.shellIndex;
    // 启动页是「我的」时没有首页子 tab 可记：回到首页默认落在推荐。
    _lastHomeTab = _index >= 1 && _index <= 3 ? _index : 1;
    _pageProgress = ValueNotifier<double>(_index == 0 ? 1 : 0);
  }

  /// 车机顶栏点中当前 tab：直接回到顶部并刷新（含均衡器动画，
  /// 与移动端点中当前 tab 语义一致）。不判断是否滚动过——在当前页
  /// 再点一次就刷新，逻辑简单明确；已在顶部时回顶动画自然无操作。
  /// 「我的」无刷新内容，只回顶；「推荐/排行榜/电台」回顶并刷新对应内容。
  void _handleCarTabReselect(int index) {
    if (index == 0) {
      unawaited(_libraryKey.currentState?.scrollToTop());
    } else {
      unawaited(_homeKey.currentState?.scrollToTopAndRefresh());
    }
  }

  // ===== 整页左右滑动切「首页 / 我的」 =====
  /// 0=首页，1=我的。底栏胶囊、文字、页面平移全部读同一个 notifier。
  /// 初始值必须与启动页一致（启动到「我的」时不能先显示首页再滑过去）。
  late final ValueNotifier<double> _pageProgress;
  double _dragStartProgress = 0;
  double _dragAccum = 0;

  /// 本次拖动「未达到切页阈值」时要回弹到的方向（进度空间：0=首页，1=我的）。
  int _dragBaseTarget = 0;

  /// 整页是否正在被手指拖动（用于让底栏胶囊也跟手）。
  bool _pageDragging = false;

  void _onPageDragStart(DragStartDetails d) {
    // 上一次切页动画可能还在跑：先停掉，再从当前真实进度接管，避免两套
    // 时间线同时写 _pageProgress 造成抖动/跳回。
    _pageSpring?.stop();
    final current = _pageProgress.value.clamp(0.0, 1.0).toDouble();
    _dragBaseTarget = _index == 0 ? 1 : 0;
    _dragStartProgress = current;
    _dragAccum = 0;
    _pageProgress.value = current;
    // 必须 setState：pageDragging 是构造参数，不重建底栏就收不到。
    setState(() => _pageDragging = true);
  }

  void _onPageDragUpdate(DragUpdateDetails d) {
    _dragAccum += d.delta.dx;
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;
    // 手指左滑（dx<0）→ 进度增加 → 去「我的」；右滑 → 回「首页」。
    // 每帧直接写 notifier：M3PageSwitcher 与底栏胶囊同帧重建。
    final p = (_dragStartProgress - _dragAccum / width).clamp(0.0, 1.0);
    _pageProgress.value = p;
  }

  void _onPageDragEnd() {
    final p = _pageProgress.value;
    final moved = (p - _dragStartProgress).abs();
    // 位移 12% 屏宽即切页（原来 25% 太硬，滑一半会弹回）。
    final target = moved > .12
        ? (p > _dragStartProgress ? 1 : 0)
        : _dragBaseTarget;
    // 松手后交回动画：胶囊从当前位置弹到目标（与页面同步）。
    setState(() => _pageDragging = false);
    _animatePageTo(target);
  }

  // 复用同一个 controller（每次新建/销毁会触发 ticker 断言）。
  // 切页/底栏胶囊：真正的弹簧物理（GlassSpring.snappy，500ms / bounce 0.15）。
  // 拖动中由手指接管，松手后从当前进度弹簧回弹。
  AnimationController? _pageSpring;

  AnimationController get _pageSpringController =>
      _pageSpring ??= AnimationController.unbounded(vsync: this)
        ..addListener(_onPageSpringTick);

  void _onPageSpringTick() {
    // 弹簧可短暂过冲；页面切换层会自行 clamp，底栏胶囊保留一点弹性。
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
    // 尊重系统「减弱动效」：不做弹簧/过冲，直接落位。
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
    _pageSpringController.animateWith(simulation).orCancel.then((_) {
      if (mounted) _finishPageSwitch(target);
    }).catchError((Object _) {});
  }

  void _setShellIndex(int shellIndex) {
    final target = shellIndex == 0 ? 1.0 : 0.0;
    // 走弹簧动画过渡（点击切换也要有平移效果），已经到位则直接落定。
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

    // 「我的」页双击只回顶，不切回首页（旧逻辑会误切首页）。
    if (_index == 0) {
      unawaited(_libraryKey.currentState?.scrollToTop());
      return;
    }
    unawaited(_homeKey.currentState?.scrollToTopAndRefresh());
  }

  @override
  Widget build(BuildContext context) {
    // 播放快捷键作用域不在这里：它必须包住 Navigator 才能覆盖全屏播放页
    // 等根导航新路由，故上移到 MaterialApp.builder（见 main.dart）。
    return _buildShell(context);
  }

  Widget _buildShell(BuildContext context) {
    // 桌面形态（Windows 等）：独立的桌面骨架（侧栏 + 底部播放栏）。
    // 判定只看平台（form_factor.dart），Android 车机/平板/手机不受影响；
    // 车机模式在桌面形态下不生效（本分支先行返回）。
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

    // 车机布局：仅在横屏且开启车机模式时启用（左侧播放面板 + 顶栏）。
    // 关闭时回到普通布局（宽屏用 NavigationRail），与原项目行为一致；
    // 平板横屏适配留给上游后续开发。
    if (isLandscape && widget.theme.carModeEnabled) {
      // 车机模式下文字相对放大（保留系统无障碍设置）：统一 ×1.12，不做补档。
      //
      // 曾试过「低于大档时补到大」，但那会让「标准」和「大」在车机里渲染一致，
      // 切档时画面毫无变化（像 bug）；而且低分辨率车机上部分用户觉得「大」偏大，
      // 默认必须能回到 1.12。所以字号档位一概交给用户自己选（设置 → 字体大小），
      // 车机只保留这个远距离系数。
      final baseTextScaler = MediaQuery.textScalerOf(context);
      final scaledTextScaler = _RelativeTextScaler(
        base: baseTextScaler,
        multiplier: ThemeController.carModeFontScaleFactor,
      );
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: scaledTextScaler),
        child: PopScope(
          // 拦截 Android 返回键：先尝试 pop 内层 Navigator（搜索/设置/歌单等
          // push 到内层 Navigator 的页面），内层无法 pop 时才退出应用。
          // 不加 PopScope 会导致返回键只 pop root Navigator（只有一个 AppShell
          // route），从歌单页面返回直接退出应用。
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
                // ExcludeSemantics 规避频繁响应 player 更新导致的
                // Windows AXTree 竞态崩溃（Flutter Windows 引擎 bug，
                // 上游 flutter/flutter#190357 / #192180 仍未修复；
                // 详见 main.dart 全局 workaround 处说明）。
                // 仅桌面平台排除；车机分支跑在 Android 上，必须保留语义。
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
                            // 切到「我的」时保持最后一个首页子 tab，而非塌缩为 0：
                            // 否则 HomePage.didUpdateWidget 会 animateToPage(0)，
                            // 动画途中 onPageChanged 回调 onTabSwitch(1) 把用户弹回首页。
                            sectionIndex: _index > 0 ? _index - 1 : _lastHomeTab - 1,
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
                                  // 顶栏已手动加上 paddingOf.top 让出状态栏，
                                  // 内容区位于顶栏之下，必须移除 top padding，
                                  // 否则内层 SafeArea 会再消费一次（系统 inset
                                  // 非 0 时顶栏下方多出一整条空白；车机常见
                                  // inset=0 才一直没暴露）。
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

    // CoolQuack：整套新 UI（新壳层 + 新首页/我的 + 新主题），不走 M3 老壳。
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

    // —— Material 3 导航外壳（按窗口宽度选 NavigationBar / Rail / Drawer）——
    //
    // 旧实现的分区是一维的「首页(含三个子 tab) + 我的」+ 居中唱片悬浮栏；
    // 新实现把三个子 tab 提升为一级目的地，搜索成为独立入口，
    // 导航形态交给 M3NavigationScaffold 按窗口宽度切换。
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
      // 在「我的」页保持最后的首页子 tab，防止 HomePage 收到
      // sectionIndex 变化后动画回首页、经 onPageChanged 把用户弹回。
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

    // 首页三 tab（推荐/排行榜/电台）共用 HomePage 实例（内部 PageView 承载）；
    // 底栏「我的」对应 LibraryPage。两页常驻 IndexedStack，切换只改可见性。

    final navIndex = _navIndexFromShellIndex(_index);
    // 页面常驻（IndexedStack）：切换只改可见性，滚到哪、选到哪个子分区
    // 都保留；HomePage 不会因切走再切回而重建。
    final body = Stack(
      children: [
        if (ThemeController.instance.isCoolQuack)
          Positioned.fill(
            child: _CoolCoverBackdrop(player: widget.player),
          ),
        Positioned.fill(
          child: GestureDetector(
            // 整页左右滑动切「首页 / 我的」，页面跟手 + 弹簧落定。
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
        // 固定标题 + 设置：不随页面滑动，标题在首页/我的间淡入滑入。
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
      // 启用自定义背景时用透明底，让路由级背景图层透出来。
      backgroundColor: hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      body: M3NavigationScaffold(
        selectedIndex: navIndex,
        onPageProgress: (p) => _pageProgress.value = p,
        pageProgress: _pageProgress,
        pageDragging: _pageDragging,
        // 抓住底栏拖动时停掉正在跑的切页动画，交给手指接管进度。
        onDragStateChanged: (dragging) {
          if (dragging) _pageSpring?.stop();
        },
        onDestinationSelected: (i) {
          final shellIndex = _shellIndexFromNavIndex(i);
          if (shellIndex == _index) {
            // 底栏拖到一半松手（或动画中途点击）回到当前页：先弹性回弹到
            // 当前页的进度，不记作双击/单击。
            final targetProgress = i == 0 ? 0.0 : 1.0;
            if ((_pageProgress.value - targetProgress).abs() > .001) {
              _animateProgressTo(targetProgress);
              return;
            }
            // 已在当前目的地：单击不动作，350ms 内连点两次才回顶 + 刷新
            // （保持旧底栏语义；底栏本身用长按承担跟手拖动）。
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
          // 切回首页不刷新：页面常驻，滚动位置与状态保持。
          // 但要把这次点按记进双击窗口：切过来后立刻再点同一项，
          // 视为「双击当前项」→ 回顶刷新（与切页前语义一致）。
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



  /// shellIndex（0=我的，1/2/3=首页子 tab）→ 悬浮底栏索引（0=首页，1=我的）。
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

  /// 底栏索引 → shellIndex（首页=最近浏览的分区，我的=0）。
  int _shellIndexFromNavIndex(int navIndex) => navIndex == 0 ? _lastHomeTab : 0;

  Widget _buildCarTopNavBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tabs = ['我的', '推荐', '排行榜', '电台'];
    final topInset = MediaQuery.paddingOf(context).top;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      // 顶部加上状态栏高度，避免导航栏内容被状态栏遮挡
      padding: EdgeInsets.fromLTRB(16, topInset, 16, 0),
      height: 72 + topInset, // Increased from 64
      child: Row(
        children: [
          // Search Pill Button — 纯搜索入口，点击直达搜索页，杜绝首页误触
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
          // Choice Chip Tabs
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in tabs.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                      ), // Increased from 6
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Text(
                          entry.$2,
                          style: TextStyle(
                            fontSize: 17, // Increased from default
                            fontWeight: _index == entry.$1
                                ? FontWeight.w900
                                : FontWeight.w600,
                          ),
                        ),
                        selected: _index == entry.$1,
                        onSelected: (selected) {
                          if (selected) {
                            // 切到其它页面：只切换、保持各页滚动位置，不刷新。
                            setState(() {
                              _index = entry.$1;
                              if (entry.$1 >= 1 && entry.$1 <= 3) {
                                _lastHomeTab = entry.$1;
                              }
                            });
                          } else {
                            // 点中当前页面：回顶并刷新，不切换页面。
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
                        ), // Added explicit padding
                        shape: RoundedSuperellipseBorder(
                          borderRadius: BorderRadius.circular(
                            12,
                          ), // Added explicit shape for larger tap area
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // Settings Icon
          IconButton(
            tooltip: '设置',
            iconSize: 28, // Increased iconSize from default (24)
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

/// 全局快捷键作用域（双端共用，按 [isDesktopFormFactor] 选表）：
///
/// - 移动/车机端（历史行为保持）：空格播放/暂停，←/→ 切歌，↑/↓ 音量。
/// - 桌面端：空格播放/暂停（焦点在可滚动区域时退让给滚动翻页），
///   ←/→ 快退/快进 ±5 秒，Ctrl+←/→ 切歌，↑/↓ 音量。键位取自
///   [ShortcutController]（设置页「键盘快捷键」可改，改完立即重建本表）。
///   按键表映射见 keyboard_shortcuts.dart。
///
/// **挂载位置有硬约束：必须在 `MaterialApp.builder` 里包住 Navigator**
/// （见 main.dart）。`Shortcuts` 只对自身焦点子树里的按键生效，而全屏
/// 播放页/对话框/弹层都是根导航上的新路由——挂在 AppShell 内部时，
/// 一旦进入全屏播放页，空格/←→/↑↓ 会全部失灵。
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
        for (final activator in (desktop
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
      // 改键后立即重建按键表（issue #31）：设置页保存即 notify。
      builder: (context, _) => Shortcuts(
        shortcuts: _buildShortcutTable(desktop: desktop),
        child: Actions(
          actions: {
            _PlayPauseIntent: GuardedCallbackAction<_PlayPauseIntent>(
              desktop: desktop,
              guard: (_) => isFocusInsideInteractiveControl(),
              onInvoke: (_) {
                if (desktop && isFocusInsideScrollableRegion()) {
                  // 空格退让：焦点在普通可滚动区域内 → 向下翻一页。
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
                  // seek 非 idle 下引擎异常会抛错，快捷键无 context 可提示，
                  // 仅日志吞掉，避免未处理异步异常上报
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

/// ←/→ 快退/快进（桌面端），[backward] 为 true 表示快退。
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

/// CoolQuack 首页/我的背景：当前歌曲封面模糊铺底 + 一层柔和遮罩。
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

/// 固定页标题：首页/我的之间左右淡入滑入；首页内部标题切换淡入。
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
