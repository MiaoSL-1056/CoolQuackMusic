import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/physics.dart';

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
import '../widgets/toast.dart';
import 'artist_detail_page.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.player,
    required this.auth,
    this.morph,
    this.onMorphInterrupt,
  });

  final PlayerController player;
  final AuthController auth;
  final ValueNotifier<double>? morph;

  /// CQ 胶囊展开时由壳层持有的弹簧可能还在跑；播放页手势接管 morph
  /// 前先通知壳层停掉它，避免两个驱动源同时写进度。
  final VoidCallback? onMorphInterrupt;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  static const _screenChannel = MethodChannel('shiyin_music/screen');

  /// 原生窗口当前是否已置为常亮。用于 diff：playerStateStream 每次变化都会
  /// notifyListeners，不去重会往平台通道打大量无谓调用。
  bool _isScreenOn = false;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_syncKeepScreenOn);
    // B站播放样式开关（更多弹层 / 音源管理页）切换后要立即重排本页：
    // 视频样式 <-> 传统音乐样式。SourceManager 是 ChangeNotifier。
    SourceManager.instance.addListener(_onSourceManagerChanged);
    _syncKeepScreenOn();
    // 不在此处调用 setPreferredOrientations：方向策略由 ThemeController 全局管理。
    // 如果这里解锁方向，即使用户在设置里没开横屏模式，旋转手机时播放页也会
    // 跟着旋转，影响竖屏体验。
  }

  /// 音源/播放样式变化（仅 B站样式开关会真正影响本页）：重建以切换版式。
  void _onSourceManagerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    SourceManager.instance.removeListener(_onSourceManagerChanged);
    widget.player.removeListener(_syncKeepScreenOn);
    if (_isScreenOn) {
      _isScreenOn = false;
      unawaited(_setKeepScreenOn(false));
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  /// 目标常亮状态 = 用户开关 **且** 正在播放。
  ///
  /// 暂停/停播即清 flag 交回系统休眠。历史实现是无条件 `true`：Android 的
  /// `FLAG_KEEP_SCREEN_ON` 只关心窗口是否可见、与播放状态无关，于是"暂停后
  /// 停在播放页发呆"也会一直烧屏。开关（默认开）关掉后，播放中也不常亮。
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
      // Non-Android targets can ignore this page-level screen setting.
    } on PlatformException {
      // Keeping playback usable is more important than failing the page open.
    }
  }

  @override
  Widget build(BuildContext context) {
    // 整页排除语义树：仅桌面 Windows 需要——pop 动画期间 AnimatedBuilder
    // 仍会响应 player notifyListeners 重建子树，导致 AXTree 竞态原生崩溃。
    // 移动端/车机必须保留语义（TalkBack），故按平台门控。
    Widget body = AnimatedBuilder(
      animation: widget.player,
      builder: (context, _) {
        final song = widget.player.currentSong;
        if (song == null) {
          // 防御性空态：正常情况下底栏无歌时不会进播放页，
          // 万一被外部路由直接打开，也不展示纯空白页。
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

        Widget body = _PlayerBody(
          player: widget.player,
          auth: widget.auth,
          song: song,
          onClose: () => Navigator.of(context).pop(),
          morph: widget.morph,
          onMorphInterrupt: widget.onMorphInterrupt,
          // 与底栏共用同一队列面板：点当前行只关面板不重播、删歌不重载
          onQueue: () => showQueueSheet(context, widget.player),
        );
        return body;
      },
    );
    // 桌面端播放页是整屏路由，盖住了 DesktopShell 的标题栏：叠加窗口
    // 控制浮层（拖拽条 + 右上角三键），否则窗口拖不动也关不掉。
    // 播放页背景是黑色封面，图标用白色。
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
    this.morph,
    this.onMorphInterrupt,
  });

  final PlayerController player;
  final AuthController auth;
  final Song song;
  final VoidCallback onClose;
  final VoidCallback onQueue;
  final ValueNotifier<double>? morph;
  final VoidCallback? onMorphInterrupt;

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
  double _morphDragStart = 1.0;
  double _morphDragOffset = 0.0;
  bool _isDismissing = false;
  late final AnimationController _dismissController;
  late Animation<double> _dismissAnimation;

  bool get _lyricPageVisible => _page == 1 || _pageScrolling;

  /// 车机模式的自动判定可能晚于本页构建（原生通道晚于 Dart 入口就绪时会发生）。
  /// 版式选择依赖它：这里盯一次翻边，翻了就重排一次，别停在不该出现的那套
  /// 版式上等下一次偶然重建。
  bool? _lastCarModeEnabled;

  @override
  void initState() {
    super.initState();
    _lastCarModeEnabled = ThemeController.instance.carModeEnabled;
    ThemeController.instance.addListener(_onThemeChanged);
    _dismissAnimation = const AlwaysStoppedAnimation(0.0);
    // morph 路径用无界控制器驱动弹簧；普通下拉路径必须是有界控制器，
    // 否则 CurvedAnimation.easeOutBack 在大于 1 的值上会触发 Infinity 断言。
    _dismissController = (widget.morph != null
            ? AnimationController.unbounded(vsync: this, value: 0)
            : AnimationController(vsync: this, duration: const Duration(milliseconds: 300)))
        ..addListener(() {
          final morph = widget.morph;
          if (morph != null) {
            morph.value = _dismissController.value.clamp(0.0, 1.0);
            return;
          }
          setState(() => _dragDistance = _dismissAnimation.value);
        });
  }

  void _onThemeChanged() {
    // 只关心车机模式这一位：主题色/字号等变更不归本页管，重排整页没意义。
    final enabled = ThemeController.instance.carModeEnabled;
    if (enabled == _lastCarModeEnabled) return;
    _lastCarModeEnabled = enabled;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
    if (widget.morph != null) {
      _isDismissing = false;
      widget.onMorphInterrupt?.call();
      if (_dismissController.isAnimating) _dismissController.stop();
      _morphDragStart = widget.morph!.value.clamp(0.0, 1.0);
      _morphDragOffset = 0;
      return;
    }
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
    if (widget.morph != null) {
      final delta = details.primaryDelta ?? 0.0;
      if (delta == 0) return;
      _morphDragOffset += delta;
      final range = math.max(220.0, MediaQuery.sizeOf(context).height * .34);
      widget.morph!.value = (_morphDragStart - _morphDragOffset / range).clamp(
        0.0,
        1.0,
      );
      return;
    }
    if (_isDismissing) return;
    final delta = details.primaryDelta ?? 0.0;
    // 阻尼处理：超过 80 之后位移系数降低
    final factor = _dragDistance > 80.0 ? 0.6 : 1.0;
    final newDistance = math.max(0.0, _dragDistance + delta * factor);
    if (newDistance != _dragDistance) {
      setState(() {
        _dragDistance = newDistance;
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (widget.morph != null) {
      final velocity = details.primaryVelocity ?? 0.0;
      final normalizedVelocity = velocity / math.max(220.0, MediaQuery.sizeOf(context).height * .34);
      if (widget.morph!.value < .72 || normalizedVelocity > 1.2) {
        _collapseMorphAndPop(velocity: -normalizedVelocity);
      } else {
        _animateMorphTo(1, velocity: -normalizedVelocity);
      }
      return;
    }
    if (_isDismissing) return;
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dragDistance > 80.0 || velocity > 800.0) {
      _isDismissing = true;
      widget.onClose();
    } else {
      _animateReset();
    }
  }

  void _onVerticalDragCancel() {
    if (widget.morph != null) {
      if (widget.morph!.value < 1) {
        _animateMorphTo(1);
      }
      return;
    }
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
    _dismissController.forward(from: 0.0);
  }

  Future<void> _animateMorphTo(
    double target, {
    double velocity = 0,
  }) async {
    final morph = widget.morph;
    if (morph == null) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      morph.value = target;
      return;
    }
    final simulation = SpringSimulation(
      SpringDescription(mass: 1, stiffness: 170, damping: 24),
      morph.value,
      target,
      velocity,
    );
    try {
      await _dismissController.animateWith(simulation).orCancel;
    } on TickerCanceled {
      // 用户重新按住时由新手势接管。
    }
  }

  Future<void> _collapseMorphAndPop({double velocity = 0}) async {
    final morph = widget.morph;
    if (morph == null) {
      widget.onClose();
      return;
    }
    if (_isDismissing) return;
    _isDismissing = true;
    await _animateMorphTo(0, velocity: velocity);
    if (!mounted || !_isDismissing) return;
    widget.onClose();
  }

  void _requestClose() {
    if (widget.morph == null) {
      widget.onClose();
    } else {
      widget.onMorphInterrupt?.call();
      _collapseMorphAndPop();
    }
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
    // PC 桌面端（宽屏）与开启车机模式的横屏场景，均采用大屏布局：
    // - PC：双拼分栏（左侧封面/操作，右侧全高度歌词面板）+ 底部常驻播放栏；
    // - 车机：按「播放页版式」设置走沉浸（默认，issue #42）或分栏。
    final useSplitLayout =
        isDesktopFormFactor ||
        (landscape && ThemeController.instance.carModeEnabled);
    final biliSong = SourceManager.instance.externalSongForSong(widget.song);
    // B站源歌曲始终使用 B站专用播放器（不加载歌词、不退回默认播放器）。
    final isBili = biliSong != null && biliSong.sourceId == SourceId.bilibili;
    final useImmersiveLayout = useImmersiveCarPlayerLayout(
      isDesktopFormFactor: isDesktopFormFactor,
      carModeEnabled: ThemeController.instance.carModeEnabled,
      layout: widget.player.carPlayerLayout,
    );

    final body = CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _requestClose,
      },
      child: Focus(
        autofocus: true,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            // 播放页固定深色底：Android 用浅色前景图标，iOS 背景为深色
            // （statusBarBrightness: dark）→ 系统自动用白色状态栏文字。
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
          child: Transform.translate(
            key: const Key('player_body_dismiss_transform'),
            offset: Offset(0, _dragDistance),
            child: CqClipRRect(
              key: const Key('player_body_dismiss_clip'),
              // M3：拖动关闭时页面收成大圆角「相机取景框」形态
              // （shape scale 的 xl 档），松手回弹。
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(_dragDistance > 0 ? 28.0 : 0.0),
              ),
              child: Scaffold(
                backgroundColor: widget.morph == null
                    ? scheme.surface
                    : Colors.transparent,
                // —— M3 播放页骨架 ——
                // 旧实现：纯黑底 + 自绘 TopBar（下滑手势条 + 封面/歌词页签）
                // + 手写圆角拖拽。
                // 新实现按 M3「全屏播放详情」的 three-pane 语义重建：
                //  顶部：小型 AppBar（关闭 + 更多），下滑关闭手势保留；
                //  中部：封面 / 歌词两页，切换用 M3 的页签语义
                //   （SegmentedButton 置底，吸附在 safe area 上）；
                //  底部：M3 播放控制栏（进度条 + 五个动作位）。
                body: Stack(
                  children: [
                    _morphFadeLayer(
                      child: ThemeController.instance.backgroundEnabled &&
                              ThemeController.instance.backgroundImagePath !=
                                  null
                          ? Stack(
                              fit: StackFit.expand,
                              children: [
                                BackgroundCropView(
                                  image: buildBackgroundImageProvider(
                                    ThemeController
                                        .instance
                                        .backgroundImagePath!,
                                  ),
                                  crop: ThemeController.instance.backgroundCrop,
                                ),
                                ColoredBox(
                                  color: Colors.black.withValues(
                                    alpha:
                                        1.0 -
                                        ThemeController
                                            .instance
                                            .backgroundOpacity,
                                  ),
                                ),
                              ],
                            )
                          : ArtworkBackground(
                              song: widget.song,
                              playing: widget.player.isPlaying,
                              pageVisible: _page == 0 || _pageScrolling,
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
                              _morphFadeLayer(
                                child: M3PlayerTopBar(
                                  song: widget.song,
                                  onClose: _requestClose,
                                  onMore: () => _showMoreSheet(context),
                                  onVerticalDragDown: _onVerticalDragDown,
                                  onVerticalDragStart: _onVerticalDragStart,
                                  onVerticalDragUpdate: _onVerticalDragUpdate,
                                  onVerticalDragEnd: _onVerticalDragEnd,
                                  onVerticalDragCancel: _onVerticalDragCancel,
                                ),
                              ),
                            Expanded(
                              child: isBili
                                  ? _morphFadeLayer(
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
                                              onClose: _requestClose,
                                              onQueue: widget.onQueue,
                                            )
                                          : LandscapePlayerContent(
                                              player: widget.player,
                                              auth: widget.auth,
                                              song: widget.song,
                                              onClose: _requestClose,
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
                                                  useHero: widget.morph == null,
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
                                                _morphFadeLayer(
                                                  child: LyricPlayerPage(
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
                                                ),
                                              ],
                                            ),
                                          ),
                                    ),
                            ),
                            // 底部页签：一长一短两个点（当前页为长条）。
                            if (!useSplitLayout && !isBili)
                              _morphFadeLayer(
                                child: Padding(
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
                                          // 当前页白色，另一页灰色。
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
    if (widget.morph == null) return body;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _collapseMorphAndPop();
      },
      child: body,
    );
  }

  Widget _morphFadeLayer({required Widget child}) {
    final morph = widget.morph;
    if (morph == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: morph,
      child: child,
      builder: (context, value, child) => Opacity(
        opacity: Curves.easeOutCubic.transform(value.clamp(0.0, 1.0)),
        child: child,
      ),
    );
  }

  void _syncSystemUi(bool landscape) {
    if (_lastSystemUiLandscape == landscape) {
      return;
    }
    _lastSystemUiLandscape = landscape;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    });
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
