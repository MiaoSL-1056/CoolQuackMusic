import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../player/player_route.dart';
import '../theme/squircle.dart';
import '../widgets/artwork.dart';
import '../widgets/queue_sheet.dart';
import 'cool_collection_page.dart';
import 'cool_library_page.dart';
import 'cool_widgets.dart';

/// CoolQuack 壳层：默认开屏「收藏」极简页 + 轻量露出式三项侧边栏
/// （首页 / 我的 / 设置）+ 底部悬浮玻璃迷你播放器。
///
/// 不再有 M3 导航壳、胶囊底栏、旧固定标题覆盖层。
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
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;
  final DownloadController downloads;
  final ThemeController theme;
  final LocalMusicController localMusic;

  @override
  State<CoolShell> createState() => _CoolShellState();
}

class _CoolShellState extends State<CoolShell>
    with SingleTickerProviderStateMixin {
  /// 0 = 收藏（首页），1 = 我的。
  int _tab = 0;

  static const double _sideW = 272;
  static const double _peek = .085;

  /// 侧边栏进度：0 关闭，~0.085 轻量露出（peek），1 展开。
  late final AnimationController _side =
      AnimationController.unbounded(vsync: this, value: 0);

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
    _side.value = (_side.value + (d.primaryDelta ?? 0) / _sideW).clamp(0.0, 1.0);
  }

  void _onEdgeEnd(DragEndDetails d) {
    final v = _side.value;
    if (v > .30) {
      _animateSide(1, bouncy: true);
    } else if (v > .015) {
      _animateSide(_peek);
    } else {
      _animateSide(0);
    }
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
            builder: (context, child) {
              final p = _side.value;
              return Transform.translate(
                offset: Offset(_sideW * p * .10, 0),
                child: Transform.scale(
                  scale: 1 - p * .03,
                  child: child,
                ),
              );
            },
            child: _main(context),
          ),
          _scrim(),
          _sidebar(context),
          _edge(),
        ],
      ),
    );
  }

  Widget _main(BuildContext context) {
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(bottom: false, child: _topBar(context)),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: [
                  CoolCollectionPage(
                    api: widget.api,
                    auth: widget.auth,
                    player: widget.player,
                  ),
                  CoolLibraryPage(
                    api: widget.api,
                    auth: widget.auth,
                    player: widget.player,
                    downloads: widget.downloads,
                    localMusic: widget.localMusic,
                  ),
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 14 + MediaQuery.paddingOf(context).bottom,
          child: _miniPlayer(context),
        ),
      ],
    );
  }

  Widget _topBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        children: [
          CoolGlassIconButton(
            icon: LucideIcons.menu,
            semanticLabel: '菜单',
            onPressed: _openSidebar,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _tab == 0 ? '收藏' : '我的',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -.5,
                color: scheme.onSurface,
              ),
            ),
          ),
          CoolGlassIconButton(
            icon: LucideIcons.search,
            semanticLabel: '搜索',
            onPressed: _openSearch,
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
                    clipper: ShapeBorderClipper(shape: squircle(16)),
                    child: Artwork(
                      url: song.coverUrl,
                      size: 46,
                      borderRadius: 0,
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
                          ? LucideIcons.pause
                          : LucideIcons.play,
                    ),
                  ),
                  IconButton(
                    tooltip: '播放列表',
                    iconSize: 20,
                    color: scheme.onSurfaceVariant,
                    onPressed: () => showQueueSheet(context, widget.player),
                    icon: const Icon(LucideIcons.listMusic),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _scrim() {
    return AnimatedBuilder(
      animation: _side,
      builder: (context, _) {
        final p = _side.value;
        if (p < .12) return const SizedBox.shrink();
        return Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _closeSidebar,
            child: ColoredBox(color: Colors.black.withValues(alpha: .30 * p)),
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
                    icon: LucideIcons.house,
                    label: '首页',
                    selected: _tab == 0,
                    onTap: () {
                      setState(() => _tab = 0);
                      _closeSidebar();
                    },
                  ),
                  const SizedBox(height: 4),
                  _sideItem(
                    icon: LucideIcons.user,
                    label: '我的',
                    selected: _tab == 1,
                    onTap: () {
                      setState(() => _tab = 1);
                      _closeSidebar();
                    },
                  ),
                  const SizedBox(height: 4),
                  _sideItem(
                    icon: LucideIcons.settings,
                    label: '设置',
                    selected: false,
                    onTap: () {
                      _closeSidebar();
                      _openSettings();
                    },
                  ),
                ],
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
