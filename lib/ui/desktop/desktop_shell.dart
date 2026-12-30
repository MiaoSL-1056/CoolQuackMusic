import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/startup_page.dart';
import '../../services/cache_service.dart';
import '../../services/identify_service.dart';
import '../../services/music_api.dart';
import '../pages/comment_page.dart';
import '../pages/artist_detail_page.dart';
import '../pages/song_detail_page.dart';
import '../pages/desktop_lyrics_settings_page.dart';
import '../pages/downloaded_songs_page.dart';
import '../pages/home_page.dart';
import '../pages/identify_page.dart';
import '../pages/library_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../keyboard_focus_guard.dart';
import '../player/player_route.dart';
import '../widgets/lazy_indexed_stack.dart';
import 'desktop_player_bar.dart';
import 'desktop_window.dart';
import 'desktop_search_suggest_panel.dart';
import 'desktop_sidebar.dart';
import 'desktop_title_bar.dart';

DateTime Function() desktopShellNow = DateTime.now;

enum _DesktopSection { home, library, downloads, settings }

class DesktopShell extends StatefulWidget {
  const DesktopShell({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
    required this.downloads,
    required this.theme,
    required this.localMusic,
    this.windowRestorer,
    this.initialPage = StartupPage.recommended,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;
  final DownloadController downloads;
  final ThemeController theme;
  final LocalMusicController localMusic;
  final Future<void> Function()? windowRestorer;

  final StartupPage initialPage;

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  late _DesktopSection _section;

  late int _homeTab;

  final _contentNavKey = GlobalKey<NavigatorState>();

  final _tabsRevision = ValueNotifier<int>(0);

  final _homePageKey = GlobalKey<HomePageState>();

  static const _sidebarDoubleClickInterval = Duration(milliseconds: 500);
  int? _lastSidebarTapIndex;
  DateTime? _lastSidebarTapTime;

  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  var _searchPanelOpen = false;

  Route<void>? _searchRoute;

  var _lyricsSettingsPageOpen = false;

  @override
  void initState() {
    super.initState();

    _section = widget.initialPage == StartupPage.mine
        ? _DesktopSection.library
        : _DesktopSection.home;
    _homeTab = widget.initialPage.desktopHomeTab;
    try {
      widget.player.openLyricsSettingsRequest.addListener(
        _onOpenLyricsSettingsRequested,
      );
    } catch (_) {}
    try {
      widget.player.openSongDetailRequest.addListener(
        _onOpenSongDetailRequested,
      );
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant DesktopShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      try {
        oldWidget.player.openLyricsSettingsRequest.removeListener(
          _onOpenLyricsSettingsRequested,
        );
      } catch (_) {}
      try {
        widget.player.openLyricsSettingsRequest.addListener(
          _onOpenLyricsSettingsRequested,
        );
      } catch (_) {}
      try {
        oldWidget.player.openSongDetailRequest.removeListener(
          _onOpenSongDetailRequested,
        );
      } catch (_) {}
      try {
        widget.player.openSongDetailRequest.addListener(
          _onOpenSongDetailRequested,
        );
      } catch (_) {}
    }
  }

  void _handleSidebarTap(int index) {
    final wasCurrent = index == _sidebarIndex;
    _selectSection(index);
    final now = desktopShellNow();
    if (wasCurrent &&
        _lastSidebarTapIndex == index &&
        _lastSidebarTapTime != null &&
        now.difference(_lastSidebarTapTime!) < _sidebarDoubleClickInterval) {
      _lastSidebarTapIndex = null;
      _lastSidebarTapTime = null;

      if (index <= 2) {
        _homePageKey.currentState?.scrollToTopAndRefresh(
          refreshInParallel: true,
        );
      }
      return;
    }
    _lastSidebarTapIndex = index;
    _lastSidebarTapTime = now;
  }

  @override
  void dispose() {
    try {
      widget.player.openLyricsSettingsRequest.removeListener(
        _onOpenLyricsSettingsRequested,
      );
    } catch (_) {}
    try {
      widget.player.openSongDetailRequest.removeListener(
        _onOpenSongDetailRequested,
      );
    } catch (_) {}
    _searchController.dispose();
    _searchFocusNode.dispose();
    _tabsRevision.dispose();
    super.dispose();
  }

  Future<void> _restoreMainWindow() async {
    await DesktopWindow.showAndFocus();
  }

  Future<void> _onOpenLyricsSettingsRequested() async {
    try {
      if (!widget.player.openLyricsSettingsRequest.value) return;
    } catch (_) {
      return;
    }
    if (widget.windowRestorer != null) {
      await widget.windowRestorer!();
    } else {
      await _restoreMainWindow();
    }
    if (!mounted) return;

    popPlayerRouteIfTop(context);
    if (_lyricsSettingsPageOpen) return;
    _lyricsSettingsPageOpen = true;
    final route = MaterialPageRoute<void>(
      builder: (_) => DesktopLyricsSettingsPage(player: widget.player),
    );
    final inner = _contentNavKey.currentState;
    final Future<void> popped;
    if (inner != null) {
      popped = inner.push(route);
    } else {
      popped = Navigator.of(context).push(route);
    }
    popped.whenComplete(() {
      if (mounted) _lyricsSettingsPageOpen = false;
    });
  }

  void _onOpenSongDetailRequested() {
    final request = widget.player.openSongDetailRequest.value;
    if (request == null) return;
    widget.player.openSongDetailRequest.value = null;
    popPlayerRouteIfTop(context);
    if (!mounted) return;
    _pushContent(
      context,
      SongDetailPage(
        api: widget.api,
        auth: widget.auth,
        player: widget.player,
        song: request.song,
        initialTab: request.commentsTab
            ? SongDetailTab.comments
            : SongDetailTab.detail,
      ),
    );
  }

  void _popToContentRoot() {
    final inner = _contentNavKey.currentState;
    if (inner != null && inner.canPop()) {
      inner.popUntil((route) => route.isFirst);
    }
  }

  void _handleHomeTabSwitch(int shellIndex) {
    setState(() {
      final clamped = shellIndex.clamp(0, 3);
      if (clamped <= 0) {
        _section = _DesktopSection.library;
      } else {
        _section = _DesktopSection.home;
        _homeTab = clamped - 1;
      }
    });
    _tabsRevision.value++;
  }

  void _selectSection(int sidebarIndex) {
    _popToContentRoot();
    final targetSection = sidebarIndex <= 2
        ? _DesktopSection.home
        : _DesktopSection.values[sidebarIndex - 2];
    final targetHomeTab = sidebarIndex <= 2 ? sidebarIndex : _homeTab;

    if (targetSection == _DesktopSection.home &&
        _section == _DesktopSection.home &&
        _homeTab == targetHomeTab) {
      return;
    }
    setState(() {
      _section = targetSection;
      _homeTab = targetHomeTab;
    });
    _tabsRevision.value++;
  }

  void _pushContent(BuildContext context, Widget page) {
    final inner = _contentNavKey.currentState;
    if (inner != null) {
      inner.push(MaterialPageRoute(builder: (_) => page));
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    }
  }

  void _openSearch(BuildContext context) {
    _searchFocusNode.requestFocus();
    _searchController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchController.text.length,
    );
    setState(() => _searchPanelOpen = true);
  }

  void _closeSearchPanel({bool unfocus = false}) {
    if (unfocus) _searchFocusNode.unfocus();
    if (_searchPanelOpen && mounted) {
      setState(() => _searchPanelOpen = false);
    }
  }

  void _submitSearch(String raw) {
    final query = raw.trim();
    if (query.isEmpty) return;
    _searchController.text = query;
    _closeSearchPanel(unfocus: true);
    final inner = _contentNavKey.currentState;
    final page = SearchPage(
      api: widget.api,
      auth: widget.auth,
      player: widget.player,
      initialQuery: query,
      embedded: true,
    );
    if (inner == null) {
      _pushContent(context, page);
      return;
    }

    final route = MaterialPageRoute<void>(builder: (_) => page);
    final Future<void> popped;
    final searchRoute = _searchRoute;
    if (searchRoute != null && searchRoute.isCurrent && inner.canPop()) {
      popped = inner.pushReplacement(route);
    } else {
      popped = inner.push(route);
    }
    _searchRoute = route;
    popped.whenComplete(() {
      if (mounted && identical(_searchRoute, route)) {
        _searchRoute = null;
      }
    });
  }

  void _openPlayerPage(BuildContext context) {
    if (widget.player.currentSong == null) return;

    PlayerPageRoute.open(context, player: widget.player, auth: widget.auth);
  }

  void _openIdentify(BuildContext context) {
    if (!IdentifyService.tryConsumeEntry()) return;
    _closeSearchPanel(unfocus: true);
    _pushContent(
      context,
      IdentifyPage(
        player: widget.player,
        auth: widget.auth,
        musicApi: widget.api,
      ),
    );
  }

  int get _sidebarIndex {
    return switch (_section) {
      _DesktopSection.home => _homeTab,
      _DesktopSection.library => 3,
      _DesktopSection.downloads => 4,
      _DesktopSection.settings => 5,
    };
  }

  int get _contentIndex {
    return switch (_section) {
      _DesktopSection.home => 0,
      _DesktopSection.library => 1,
      _DesktopSection.downloads => 2,
      _DesktopSection.settings => 3,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _OpenSearchIntent(),

        SingleActivator(LogicalKeyboardKey.digit1, control: true):
            _SelectSidebarSectionIntent(0),
        SingleActivator(LogicalKeyboardKey.digit2, control: true):
            _SelectSidebarSectionIntent(1),
        SingleActivator(LogicalKeyboardKey.digit3, control: true):
            _SelectSidebarSectionIntent(2),
        SingleActivator(LogicalKeyboardKey.digit4, control: true):
            _SelectSidebarSectionIntent(3),
        SingleActivator(LogicalKeyboardKey.digit5, control: true):
            _SelectSidebarSectionIntent(4),
        SingleActivator(LogicalKeyboardKey.digit6, control: true):
            _SelectSidebarSectionIntent(5),
        SingleActivator(LogicalKeyboardKey.enter): _OpenPlayerIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): _OpenPlayerIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenSearchIntent: GuardedCallbackAction<_OpenSearchIntent>(
            desktop: true,
            guard: (_) => isFocusInsideInteractiveControl(),
            onInvoke: (_) {
              _openSearch(context);
              return null;
            },
          ),
          _SelectSidebarSectionIntent:
              GuardedCallbackAction<_SelectSidebarSectionIntent>(
                desktop: true,
                guard: (_) => isFocusInsideInteractiveControl(),
                onInvoke: (intent) {
                  _selectSection(intent.index);
                  return null;
                },
              ),
          _OpenPlayerIntent: GuardedCallbackAction<_OpenPlayerIntent>(
            desktop: true,
            guard: (_) => isFocusInsideInteractiveControl(),
            onInvoke: (_) {
              _openPlayerPage(context);
              return null;
            },
          ),
        },
        child: Scaffold(
          body: Stack(
            children: [
              Column(
                children: [
                  DesktopTitleBar(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onFocusChanged: (focused) {
                      if (focused) {
                        setState(() => _searchPanelOpen = true);
                      }
                    },
                    onSubmitted: _submitSearch,
                    onEscape: () => _closeSearchPanel(unfocus: true),
                    onChromeTap: () => _closeSearchPanel(unfocus: true),
                    onOpenIdentify: IdentifyService.isSupported
                        ? () => _openIdentify(context)
                        : null,
                  ),
                  const Divider(height: 1, thickness: 1),
                  Expanded(
                    child: Row(
                      children: [
                        DesktopSidebar(
                          items: const [
                            DesktopNavItem(
                              icon: Icons.explore_outlined,
                              activeIcon: Icons.explore_rounded,
                              label: '推荐',
                            ),
                            DesktopNavItem(
                              icon: Icons.leaderboard_outlined,
                              activeIcon: Icons.leaderboard_rounded,
                              label: '排行榜',
                            ),
                            DesktopNavItem(
                              icon: Icons.radio_rounded,
                              activeIcon: Icons.radio_rounded,
                              label: '电台',
                            ),
                            DesktopNavItem(
                              icon: Icons.library_music_outlined,
                              activeIcon: Icons.library_music_rounded,
                              label: '我的音乐',
                            ),
                            DesktopNavItem(
                              icon: Icons.download_outlined,
                              activeIcon: Icons.download_rounded,
                              label: '已下载',
                            ),
                            DesktopNavItem(
                              icon: Icons.settings_outlined,
                              activeIcon: Icons.settings_rounded,
                              label: '设置',
                              showDividerAbove: true,
                            ),
                          ],
                          selectedIndex: _sidebarIndex,
                          onSelect: _handleSidebarTap,
                        ),
                        const VerticalDivider(width: 1, thickness: 1),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(
                                child: Navigator(
                                  key: _contentNavKey,
                                  initialRoute: '/',
                                  onGenerateRoute: (settings) {
                                    if (settings.name == '/') {
                                      return MaterialPageRoute(
                                        settings: settings,
                                        builder: (_) => _DesktopContent(
                                          revision: _tabsRevision,
                                          sectionProvider: () => _section,
                                          homeTabProvider: () => _homeTab,
                                          contentIndexProvider: () =>
                                              _contentIndex,
                                          homePageKey: _homePageKey,
                                          api: widget.api,
                                          auth: widget.auth,
                                          player: widget.player,
                                          cache: widget.cache,
                                          downloads: widget.downloads,
                                          theme: widget.theme,
                                          localMusic: widget.localMusic,
                                          onHomeTabSwitch: _handleHomeTabSwitch,
                                        ),
                                      );
                                    }
                                    return null;
                                  },
                                ),
                              ),
                              DesktopPlayerBar(
                                player: widget.player,
                                auth: widget.auth,
                                onOpenPlayerPage: () =>
                                    _openPlayerPage(context),

                                onOpenComment: (mixsongid) => _pushContent(
                                  context,
                                  CommentPage(
                                    api: widget.api,
                                    mixsongid: mixsongid,
                                  ),
                                ),

                                onOpenSongDetail: (song, tab) => _pushContent(
                                  context,
                                  SongDetailPage(
                                    api: widget.api,
                                    auth: widget.auth,
                                    player: widget.player,
                                    song: song,
                                    initialTab: tab,
                                  ),
                                ),
                                onOpenArtist: (artist) => _pushContent(
                                  context,
                                  ArtistDetailPage(
                                    api: widget.api,
                                    auth: widget.auth,
                                    artist: artist,
                                    player: widget.player,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              if (_searchPanelOpen) ...[
                Positioned(
                  top: kDesktopTitleBarHeight + 1,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _closeSearchPanel(unfocus: true),
                    child: const ColoredBox(color: Colors.transparent),
                  ),
                ),
                Positioned(
                  top: kDesktopTitleBarHeight,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: DesktopSearchSuggestPanel(
                        api: widget.api,
                        onKeywordTap: _submitSearch,
                        onOpenIdentify: () => _openIdentify(context),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenSearchIntent extends Intent {
  const _OpenSearchIntent();
}

class _SelectSidebarSectionIntent extends Intent {
  const _SelectSidebarSectionIntent(this.index);
  final int index;
}

class _OpenPlayerIntent extends Intent {
  const _OpenPlayerIntent();
}

class _DesktopContent extends StatelessWidget {
  const _DesktopContent({
    required this.revision,
    required this.sectionProvider,
    required this.homeTabProvider,
    required this.contentIndexProvider,
    required this.homePageKey,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
    required this.downloads,
    required this.theme,
    required this.localMusic,
    required this.onHomeTabSwitch,
  });

  static const int downloadsContentIndex = 2;

  final ValueNotifier<int> revision;
  final _DesktopSection Function() sectionProvider;
  final int Function() homeTabProvider;
  final int Function() contentIndexProvider;

  final GlobalKey<HomePageState> homePageKey;
  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;
  final DownloadController downloads;
  final ThemeController theme;
  final LocalMusicController localMusic;
  final ValueChanged<int> onHomeTabSwitch;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: revision,
      builder: (_, _, _) {
        return LazyIndexedStack(
          index: contentIndexProvider(),
          children: [
            HomePage(
              key: homePageKey,
              api: api,
              auth: auth,
              player: player,
              cache: cache,
              theme: theme,
              downloads: downloads,
              localMusic: localMusic,

              sectionIndex: homeTabProvider() + 1,
              onTabSwitch: onHomeTabSwitch,
            ),
            LibraryPage(
              api: api,
              auth: auth,
              player: player,
              downloads: downloads,
              theme: theme,
              localMusic: localMusic,
            ),
            DownloadedSongsPage(
              api: api,
              auth: auth,
              player: player,
              downloads: downloads,

              activationRevision: revision,
              isActive: () => contentIndexProvider() == downloadsContentIndex,
            ),
            SettingsPage(
              api: api,
              auth: auth,
              player: player,
              theme: theme,
              localMusic: localMusic,
              cache: cache,
              downloads: downloads,
            ),
          ],
        );
      },
    );
  }
}
