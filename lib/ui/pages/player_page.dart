import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../audio_source/manager/source_manager.dart';
import '../../audio_source/models.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../desktop/desktop_window_controls.dart';
import '../m3/m3_tokens.dart';
import '../widgets/background_crop_view.dart';
import 'm3_player_bar.dart';
import '../form_factor.dart';
import '../player/bilibili_player_body.dart';
import '../player/immersive_car_player.dart';
import '../player/landscape_player.dart';
import '../player/lyric_views.dart';
import '../player/player_backdrops.dart';
import '../player/player_top_bar.dart';
import '../player/poster_player.dart';
import '../widgets/horizontal_wheel_scroll.dart';
import '../widgets/queue_sheet.dart';
import '../player/player_route.dart';
import '../widgets/toast.dart';
import 'artist_detail_page.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.player, required this.auth});

  final PlayerController player;
  final AuthController auth;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  static const _screenChannel = MethodChannel('coolquack_music/screen');

  bool _isScreenOn = false;

  Song? _song;
  String _songKey = '';

  @override
  void initState() {
    super.initState();
    _song = widget.player.currentSong;
    _songKey = _songKeyOf(_song);
    widget.player.addListener(_syncSongSnapshot);
    widget.player.addListener(_syncKeepScreenOn);

    SourceManager.instance.addListener(_onSourceManagerChanged);
    _syncKeepScreenOn();
  }

  void _onSourceManagerChanged() {
    if (mounted) setState(() {});
  }

  static String _songKeyOf(Song? song) => song == null
      ? ''
      : '${song.source.name}|${song.id}|${song.hash}|${song.title}|'
            '${song.artist}|${song.coverUrl ?? ''}';

  void _syncSongSnapshot() {
    final next = widget.player.currentSong;
    final nextKey = _songKeyOf(next);
    if (nextKey == _songKey) return;
    _songKey = nextKey;
    _song = next;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SourceManager.instance.removeListener(_onSourceManagerChanged);
    widget.player.removeListener(_syncSongSnapshot);
    widget.player.removeListener(_syncKeepScreenOn);
    if (_isScreenOn) {
      _isScreenOn = false;
      unawaited(_setKeepScreenOn(false));
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _syncKeepScreenOn() {
    final want = widget.player.keepScreenOnEnabled && widget.player.isPlaying;
    if (want == _isScreenOn) return;
    _isScreenOn = want;
    unawaited(_setKeepScreenOn(want));
  }

  Future<void> _setKeepScreenOn(bool enabled) async {
    try {
      await _screenChannel.invokeMethod<void>('setKeepScreenOn', enabled);
    } on MissingPluginException {
    } on PlatformException {}
  }

  @override
  Widget build(BuildContext context) {
    Widget body = Builder(
      builder: (context) {
        final song = _song;
        if (song == null) {
          final colorScheme = Theme.of(context).colorScheme;
          return Scaffold(
            backgroundColor: colorScheme.surface,
            appBar: AppBar(
              leading: IconButton(
                tooltip: '返回',
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
            ),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: CqSquircleDecoration(
                        color: colorScheme.primary.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(
                        Icons.music_note_rounded,
                        size: 40,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '还没有正在播放的歌曲',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '先去挑选一首喜欢的歌曲吧',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.tonal(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('返回'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return _PlayerBody(
          player: widget.player,
          auth: widget.auth,
          song: song,
          onClose: () => Navigator.of(context).pop(),

          onQueue: () => showQueueSheet(context, widget.player),
        );
      },
    );

    if (isDesktopFormFactor) {
      body = Stack(
        children: [
          body,
          const DesktopWindowControlsOverlay(iconColor: Colors.white),
        ],
      );
    }
    return ExcludeSemantics(excluding: isDesktopPlatform, child: body);
  }
}

class _PlayerBody extends StatefulWidget {
  const _PlayerBody({
    required this.player,
    required this.auth,
    required this.song,
    required this.onClose,
    required this.onQueue,
  });

  final PlayerController player;
  final AuthController auth;
  final Song song;
  final VoidCallback onClose;
  final VoidCallback onQueue;

  @override
  State<_PlayerBody> createState() => _PlayerBodyState();
}

class _PlayerBodyState extends State<_PlayerBody>
    with SingleTickerProviderStateMixin {
  final _pageController = PageController(initialPage: 0);
  var _page = 0;
  var _pageScrolling = false;
  bool? _lastSystemUiLandscape;

  double _dragDownY = 0.0;
  double _dragDistance = 0.0;
  bool _isDismissing = false;
  late final AnimationController _dismissController;
  late Animation<double> _dismissAnimation;

  Animation<double>? _routeAnimation;

  final ValueNotifier<bool> _routeTransitioning = ValueNotifier<bool>(false);

  bool get _lyricPageVisible => _page == 1 || _pageScrolling;

  bool? _lastCarModeEnabled;

  CarPlayerLayout? _lastCarPlayerLayout;

  @override
  void initState() {
    super.initState();
    _lastCarModeEnabled = ThemeController.instance.carModeEnabled;
    _lastCarPlayerLayout = widget.player.carPlayerLayout;
    widget.player.addListener(_onPlayerLayoutChanged);
    ThemeController.instance.addListener(_onThemeChanged);
    _dismissAnimation = const AlwaysStoppedAnimation(0.0);
    _dismissController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 250),
        )..addListener(() {
          setState(() {
            _dragDistance = _dismissAnimation.value;
          });
        });
  }

  void _onThemeChanged() {
    final enabled = ThemeController.instance.carModeEnabled;
    if (enabled == _lastCarModeEnabled) return;
    _lastCarModeEnabled = enabled;
    if (mounted) setState(() {});
  }

  void _onPlayerLayoutChanged() {
    final next = widget.player.carPlayerLayout;
    if (next == _lastCarPlayerLayout) return;
    _lastCarPlayerLayout = next;
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = ModalRoute.of(context)?.animation;
    if (animation == _routeAnimation) return;
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeAnimation = animation;
    _routeAnimation?.addStatusListener(_onRouteAnimationStatus);
    _routeTransitioning.value = _isAnimatingStatus(animation?.status);
  }

  static bool _isAnimatingStatus(AnimationStatus? status) =>
      status == AnimationStatus.forward || status == AnimationStatus.reverse;

  void _onRouteAnimationStatus(AnimationStatus status) {
    _routeTransitioning.value = _isAnimatingStatus(status);
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeTransitioning.dispose();
    widget.player.removeListener(_onPlayerLayoutChanged);
    ThemeController.instance.removeListener(_onThemeChanged);
    _dismissController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _pageController.dispose();
    super.dispose();
  }

  void _onVerticalDragDown(DragDownDetails details) {
    if (_isDismissing) return;
    _dragDownY = details.globalPosition.dy;
  }

  void _onVerticalDragStart(DragStartDetails details) {
    if (_isDismissing) return;
    if (_dismissController.isAnimating) {
      _dismissController.stop();
    }
    final slop = details.globalPosition.dy - _dragDownY;
    if (slop > 0) {
      setState(() {
        _dragDistance = slop;
      });
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isDismissing) return;
    final delta = details.primaryDelta ?? 0.0;

    final factor = _dragDistance > 80.0 ? 0.6 : 1.0;
    final newDistance = math.max(0.0, _dragDistance + delta * factor);
    if (newDistance != _dragDistance) {
      setState(() {
        _dragDistance = newDistance;
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_isDismissing) return;
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dragDistance > 80.0 || velocity > 800.0) {
      _isDismissing = true;
      final drag = _dragDistance;
      final screenHeight = MediaQuery.sizeOf(context).height;
      if (mounted) setState(() => _dragDistance = 0.0);

      final route = ModalRoute.of(context);
      final progress = screenHeight <= 0
          ? 0.0
          : (drag / screenHeight).clamp(0.0, 1.0);
      if (route is PlayerPageRoute) {
        route.primeDismissFromDrag(progress);
      } else if (route is DesktopPlayerPageRoute) {
        route.primeDismissFromDrag(progress);
      }
      widget.onClose();
    } else {
      _animateReset();
    }
  }

  void _onVerticalDragCancel() {
    if (_isDismissing) return;
    if (_dragDistance > 0) {
      _animateReset();
    }
  }

  void _animateReset() {
    _isDismissing = false;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      if (mounted) setState(() => _dragDistance = 0.0);
      return;
    }
    _dismissAnimation = Tween<double>(begin: _dragDistance, end: 0.0).animate(
      CurvedAnimation(parent: _dismissController, curve: Curves.easeOutCubic),
    );
    _dismissController.duration = const Duration(milliseconds: 250);
    _dismissController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (size.height < 150 || size.width < 150) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.shrink(),
      );
    }
    final landscape = size.width > size.height;
    final scheme = Theme.of(context).colorScheme;
    _syncSystemUi(landscape);

    final useSplitLayout =
        isDesktopFormFactor ||
        (landscape && ThemeController.instance.carModeEnabled);
    final biliSong = SourceManager.instance.externalSongForSong(widget.song);

    final isBili = biliSong != null && biliSong.sourceId == SourceId.bilibili;
    final useImmersiveLayout = useImmersiveCarPlayerLayout(
      isDesktopFormFactor: isDesktopFormFactor,
      carModeEnabled: ThemeController.instance.carModeEnabled,
      layout: widget.player.carPlayerLayout,
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
          child: Transform.translate(
            key: const Key('player_body_dismiss_transform'),
            offset: Offset(0, _dragDistance),
            child: CqClipRRect(
              key: const Key('player_body_dismiss_clip'),

              borderRadius: BorderRadius.vertical(
                top: Radius.circular(_dragDistance > 0 ? 28.0 : 0.0),
              ),
              child: Scaffold(
                backgroundColor: scheme.surface,

                body: Stack(
                  children: [
                    if (ThemeController.instance.backgroundEnabled &&
                        ThemeController.instance.backgroundImagePath != null)
                      Positioned.fill(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            BackgroundCropView(
                              image: buildBackgroundImageProvider(
                                ThemeController.instance.backgroundImagePath!,
                              ),
                              crop: ThemeController.instance.backgroundCrop,
                            ),
                            ColoredBox(
                              color: Colors.black.withValues(
                                alpha:
                                    1.0 -
                                    ThemeController.instance.backgroundOpacity,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ListenableBuilder(
                        listenable: Listenable.merge([
                          widget.player,
                          _routeTransitioning,
                        ]),
                        builder: (context, _) => ArtworkBackground(
                          song: widget.song,

                          playing:
                              widget.player.isPlaying &&
                              !_routeTransitioning.value,
                          pageVisible: true,
                        ),
                      ),
                    SafeArea(
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: isDesktopFormFactor ? 40 : 0,
                        ),
                        child: Column(
                          children: [
                            if (!useSplitLayout)
                              M3PlayerTopBar(
                                song: widget.song,
                                onClose: widget.onClose,
                                onMore: () => _showMoreSheet(context),
                                onVerticalDragDown: _onVerticalDragDown,
                                onVerticalDragStart: _onVerticalDragStart,
                                onVerticalDragUpdate: _onVerticalDragUpdate,
                                onVerticalDragEnd: _onVerticalDragEnd,
                                onVerticalDragCancel: _onVerticalDragCancel,
                              ),
                            Expanded(
                              child: isBili
                                  ? GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      onVerticalDragDown: _onVerticalDragDown,
                                      onVerticalDragStart: _onVerticalDragStart,
                                      onVerticalDragUpdate:
                                          _onVerticalDragUpdate,
                                      onVerticalDragEnd: _onVerticalDragEnd,
                                      onVerticalDragCancel:
                                          _onVerticalDragCancel,
                                      child: BilibiliPlayerBody(
                                        player: widget.player,
                                        song: widget.song,
                                        bili: biliSong,
                                        auth: widget.auth,
                                      ),
                                    )
                                  : useSplitLayout
                                  ? ExcludeSemantics(
                                      excluding: isDesktopPlatform,
                                      child: useImmersiveLayout
                                          ? ImmersiveCarPlayerContent(
                                              player: widget.player,
                                              auth: widget.auth,
                                              song: widget.song,
                                              onClose: widget.onClose,
                                              onQueue: widget.onQueue,
                                            )
                                          : LandscapePlayerContent(
                                              player: widget.player,
                                              auth: widget.auth,
                                              song: widget.song,
                                              onClose: widget.onClose,
                                              onQueue: widget.onQueue,
                                            ),
                                    )
                                  : HorizontalWheelPageScroll(
                                      controller: _pageController,
                                      child:
                                          NotificationListener<
                                            ScrollNotification
                                          >(
                                            onNotification:
                                                _handlePageScrollNotification,
                                            child: PageView(
                                              controller: _pageController,
                                              allowImplicitScrolling: true,
                                              onPageChanged: (value) =>
                                                  _setPageState(page: value),
                                              children: [
                                                PosterPlayerPage(
                                                  key: const PageStorageKey(
                                                    'poster-player-page',
                                                  ),
                                                  player: widget.player,
                                                  song: widget.song,
                                                  onQueue: widget.onQueue,
                                                  auth: widget.auth,
                                                  onArtistTap: _openArtist,
                                                  isPageVisible:
                                                      _page == 0 ||
                                                      _pageScrolling,
                                                  onCoverTap: () =>
                                                      _showMoreSheet(context),
                                                  onVerticalDragDown:
                                                      _onVerticalDragDown,
                                                  onVerticalDragStart:
                                                      _onVerticalDragStart,
                                                  onVerticalDragUpdate:
                                                      _onVerticalDragUpdate,
                                                  onVerticalDragEnd:
                                                      _onVerticalDragEnd,
                                                  onVerticalDragCancel:
                                                      _onVerticalDragCancel,
                                                  onLyricTap: () {
                                                    if (_pageController
                                                        .hasClients) {
                                                      _pageController
                                                          .animateToPage(
                                                            1,
                                                            duration: M3Motion
                                                                .medium2,
                                                            curve: M3Motion
                                                                .emphasized,
                                                          );
                                                    }
                                                  },
                                                ),
                                                LyricPlayerPage(
                                                  key: const PageStorageKey(
                                                    'lyric-player-page',
                                                  ),
                                                  player: widget.player,
                                                  song: widget.song,
                                                  isPageVisible:
                                                      _lyricPageVisible,
                                                  auth: widget.auth,
                                                  onArtistTap: _openArtist,
                                                ),
                                              ],
                                            ),
                                          ),
                                    ),
                            ),

                            if (!useSplitLayout && !isBili)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  4,
                                  24,
                                  8,
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (var i = 0; i < 2; i++)
                                      AnimatedContainer(
                                        key: ValueKey(
                                          'player_page_indicator_$i',
                                        ),
                                        duration:
                                            (MediaQuery.maybeDisableAnimationsOf(
                                                  context,
                                                ) ??
                                                false)
                                            ? Duration.zero
                                            : const Duration(milliseconds: 220),
                                        curve: Curves.easeOutCubic,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                        ),
                                        width: _page == i ? 18 : 6,
                                        height: 6,
                                        decoration: CqSquircleDecoration(
                                          color: _page == i
                                              ? Colors.white
                                              : Colors.white.withValues(
                                                  alpha: .38,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            3,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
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

  void _syncSystemUi(bool landscape) {
    if (_lastSystemUiLandscape == landscape) {
      return;
    }
    _lastSystemUiLandscape = landscape;
  }

  bool _handlePageScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.horizontal) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      _setPageState(scrolling: true);
    } else if (notification is ScrollEndNotification) {
      final page = (_pageController.page ?? _page.toDouble()).round().clamp(
        0,
        1,
      );
      _setPageState(page: page, scrolling: false);
    }
    return false;
  }

  void _setPageState({int? page, bool? scrolling}) {
    final nextPage = page ?? _page;
    final nextScrolling = scrolling ?? _pageScrolling;

    if (nextPage == _page && nextScrolling == _pageScrolling) {
      return;
    }

    setState(() {
      _page = nextPage;
      _pageScrolling = nextScrolling;
    });
  }

  Future<void> _openArtist(Song song) async {
    if (song.source != SongSource.kugou) {
      Toast.info('其他平台歌曲暂不支持查看歌手');
      return;
    }
    final artists = song.artists;
    if (artists.isEmpty) {
      Toast.info('暂无歌手详情');
      return;
    }

    ArtistRef? selected;
    if (artists.length == 1) {
      selected = artists.first;
    } else {
      selected = await showCoolBottomSheet<ArtistRef>(
        context: context,
        showDragHandle: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: (context) {
          return SafeArea(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              itemCount: artists.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final artist = artists[index];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundImage: artist.avatarUrl == null
                        ? null
                        : ResizeImage(
                            NetworkImage(artist.avatarUrl!),
                            width: 80,
                            height: 80,
                          ),
                    child: artist.avatarUrl == null
                        ? const Icon(Icons.person_rounded)
                        : null,
                  ),
                  title: Text(artist.name),
                  onTap: () => Navigator.of(context).pop(artist),
                );
              },
            ),
          );
        },
      );
    }

    if (selected == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistDetailPage(
          api: widget.player.api,
          auth: widget.auth,
          artist: selected!,
          player: widget.player,
        ),
      ),
    );
  }

  void _showMoreSheet(BuildContext context) {
    showPlayerMoreSheet(
      context: context,
      player: widget.player,
      auth: widget.auth,
      song: widget.song,
    );
  }
}
