import 'package:flutter/material.dart';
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
import '../widgets/now_playing_disc.dart';
import 'cool_home_page.dart';
import 'cool_library_page.dart';
import 'cool_widgets.dart';

/// CoolQuack 全新壳层：大标题头部 + 内容双页 + 底部玻璃 dock（含唱片）。
/// 不继承旧壳层的 M3NavigationScaffold / 胶囊底栏 / 固定标题覆盖层。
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

class _CoolShellState extends State<CoolShell> {
  int _tab = 0; // 0 = 发现，1 = 我的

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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 12, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          _tab == 0 ? '发现' : '我的',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.6,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      CoolGlassIconButton(
                        icon: LucideIcons.search,
                        semanticLabel: '搜索',
                        onPressed: _openSearch,
                      ),
                      const SizedBox(width: 8),
                      CoolGlassIconButton(
                        icon: LucideIcons.settings,
                        semanticLabel: '设置',
                        onPressed: _openSettings,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      _page(0, CoolHomePage(
                        api: widget.api,
                        auth: widget.auth,
                        player: widget.player,
                        cache: widget.cache,
                      )),
                      _page(1, CoolLibraryPage(
                        api: widget.api,
                        auth: widget.auth,
                        player: widget.player,
                        downloads: widget.downloads,
                        localMusic: widget.localMusic,
                      )),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12 + MediaQuery.paddingOf(context).bottom,
            child: _dock(context),
          ),
        ],
      ),
    );
  }

  Widget _page(int index, Widget child) {
    final active = _tab == index;
    return IgnorePointer(
      ignoring: !active,
      child: AnimatedOpacity(
        opacity: active ? 1 : 0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: AnimatedSlide(
          offset: active ? Offset.zero : Offset(0, index < _tab ? -.04 : .04),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: child,
        ),
      ),
    );
  }

  Widget _dock(BuildContext context) {
    return SizedBox(
      height: 76,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CoolGlassPanel(
            height: 62,
            radius: 31,
            child: Row(
              children: [
                Expanded(child: _dockItem(0, '发现', LucideIcons.house)),
                const SizedBox(width: 70),
                Expanded(child: _dockItem(1, '我的', LucideIcons.user)),
              ],
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => PlayerPageRoute.open(
              context,
              player: widget.player,
              auth: widget.auth,
            ),
            child: NowPlayingDisc(
              player: widget.player,
              ringSize: 66,
              coverSize: 57,
              strokeWidth: 2.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _dockItem(int index, String label, IconData icon) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _tab == index;
    return CoolPress(
      scale: .93,
      onTap: () => setState(() => _tab = index),
      child: SizedBox(
        height: 50,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 19,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
