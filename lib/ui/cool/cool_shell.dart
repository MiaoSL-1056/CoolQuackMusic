import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../player/player_route.dart';
import '../theme/squircle.dart';
import '../widgets/artwork.dart';
import '../widgets/queue_sheet.dart';
import 'cool_collection_page.dart';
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
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;
  final DownloadController downloads;
  final ThemeController theme;
  final LocalMusicController localMusic;
  final StartupPage startupPage;

  @override
  State<CoolShell> createState() => _CoolShellState();
}

class _CoolShellState extends State<CoolShell>
    with SingleTickerProviderStateMixin {
  /// 0 = 主页（收藏），1 = 我的，2 = 推荐。
  late int _tab = widget.startupPage.coolTab;

  static const double _sideW = 272;
  static const double _peek = .085;

  /// 侧边栏进度：0 关闭，~0.085 轻量露出（peek），1 展开。
  late final AnimationController _side = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  double _dragStartValue = 0;
  double _dragAccum = 0;

  void _animateSide(double target, {bool bouncy = false}) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _side.value = target;
      return;
    }
    _side.animateWith(
      SpringSimulation(
        bouncy ? GlassSpring.bouncy() : GlassSpring.smooth(),
        _side.value,
        target,
        0,
      ),
    );
  }

  void _openSidebar() => _animateSide(1, bouncy: true);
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
    setState(() => _tab = t);
    _closeSidebar();
  }

  void _openSearch() {
    Navigator.of(context).push(
      searchPageRoute(
        builder: (_) => SearchPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
        ),
      ),
    );
  }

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

  void _openAbout() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => AboutPage(api: widget.api)));
  }

  @override
  void dispose() {
    _side.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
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
    if (_tab == 1) return '我的';
    if (_tab == 2) return '推荐';
    return '收藏';
  }

  Widget _main(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final pagePad = topInset + 72;
    return Stack(
      children: [
        Positioned.fill(
          child: IndexedStack(
            index: _tab,
            children: [
              CoolCollectionPage(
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
              ),
            ],
          ),
        ),
        Positioned(
          top: topInset + 6,
          left: 12,
          right: 12,
          child: _topBar(context),
        ),
        // 主页（收藏页）右划打开侧边栏。推荐页内部保留 MD3 的水平分页/横向内容。
        if (_tab == 0)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _onEdgeStart,
              onHorizontalDragUpdate: _onEdgeUpdate,
              onHorizontalDragEnd: _onEdgeEnd,
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 14 + bottomInset,
          child: _miniPlayer(context),
        ),
      ],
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
          if (_tab != 2)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openSearch,
              child: SizedBox(
                width: 42,
                height: 42,
                child: Icon(
                  Icons.search_rounded,
                  size: 22,
                  color: scheme.onSurface,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _miniPlayer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: widget.player,
      builder: (context, _) {
        final song = widget.player.currentSong;
        if (song == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: CoolGlassPanel(
            height: 64,
            radius: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => PlayerPageRoute.open(
                context,
                player: widget.player,
                auth: widget.auth,
              ),
              child: Row(
                children: [
                  ClipPath(
                    clipper: ShapeBorderClipper(shape: const CircleBorder()),
                    child: Artwork(
                      url: song.coverUrl,
                      size: 46,
                      borderRadius: 23,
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
      },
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
            radius: 26,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 28, 12, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
                      child: Text(
                        'CoolQuack',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    _sideItem(
                      icon: Icons.home_rounded,
                      label: '主页',
                      selected: _tab == 0,
                      onTap: () => _goTab(0),
                    ),
                    const SizedBox(height: 4),
                    _sideItem(
                      icon: Icons.person_rounded,
                      label: '我的',
                      selected: _tab == 1,
                      onTap: () => _goTab(1),
                    ),
                    const SizedBox(height: 4),
                    _sideItem(
                      icon: Icons.explore_rounded,
                      label: '推荐',
                      selected: _tab == 2,
                      onTap: () => _goTab(2),
                    ),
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
                    const SizedBox(height: 4),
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
    return CoolPress(
      scale: .97,
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: ShapeDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: .12)
              : Colors.transparent,
          shape: squircle(18),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 19,
              color: selected ? scheme.primary : scheme.onSurface,
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.primary : scheme.onSurface,
              ),
            ),
          ],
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
              onTap: () => _animateSide(1, bouncy: true),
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
