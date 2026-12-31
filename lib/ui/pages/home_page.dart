import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:flutter/material.dart';

import '../widgets/app_feedback.dart' show friendlyServiceErrorMessage;
import '../widgets/app_section.dart';
import '../widgets/queue_sheet.dart';

import '../../config/app_config.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/cache_service.dart';
import '../../services/identify_service.dart';
import '../../services/music_api.dart';
import '../adaptive_layout.dart';
import '../m3/m3_home_scaffold.dart';
import '../m3/m3_section_header.dart';
import 'identify_page.dart';
import 'search_page.dart';
import '../form_factor.dart';
import '../widgets/artwork.dart';
import '../widgets/cover_play_overlay.dart';
import '../widgets/home_song_row.dart';
import '../widgets/horizontal_wheel_scroll.dart';
import '../widgets/refresh_equalizer.dart';
import '../widgets/swr_section_state.dart';
import '../widgets/toast.dart';
import '../player/song_tap_handler.dart';
import 'playlist_detail_page.dart';
import '../../controllers/theme_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import 'playback_history_page.dart';
import 'rank_page.dart';
import 'recommended_playlists_page.dart';
import 'settings_page.dart';
import 'top_songs_page.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.cache,
    required this.theme,
    required this.downloads,
    required this.localMusic,
    this.sectionIndex = 0,
    this.onTabSwitch,
    this.fixedHeaderInShell = false,
    this.flatCq = false,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final CacheService cache;
  final ThemeController theme;
  final DownloadController downloads;
  final LocalMusicController localMusic;
  final int sectionIndex;
  final ValueChanged<int>? onTabSwitch;

  final bool fixedHeaderInShell;

  final bool flatCq;

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends SwrSectionState<HomePage, HomeData>
    with TickerProviderStateMixin {
  static HomeData? _cachedData;
  static String? _cachedOwnerUid;

  String? _loadedDataOwnerUid;

  static bool _hasAutoPlayed = false;

  @visibleForTesting
  static void resetForTest() {
    _hasAutoPlayed = false;
    _cachedData = null;
  }

  HomeData? _latestHomeData;

  String? _accountUid;

  int _identityRevision = 0;

  bool _autoPlayPending = false;

  final ScrollController _scrollController = ScrollController();

  final List<ScrollController> _tabControllers = List.generate(
    3,
    (_) => ScrollController(),
  );

  final GlobalKey<State<StatefulWidget>> _homeTabsPageViewHostKey = GlobalKey(
    debugLabel: 'home_tabs_page_view_host',
  );

  final ValueNotifier<double> _headerShrink = ValueNotifier<double>(0.0);

  bool _syncingHeaderOffsets = false;

  final List<double> _prevTabOffsets = <double>[0.0, 0.0, 0.0];

  AnimationController? _headerSnapController;

  final List<ValueNotifier<double>> _pullExtents = <ValueNotifier<double>>[
    ValueNotifier<double>(0.0),
    ValueNotifier<double>(0.0),
    ValueNotifier<double>(0.0),
  ];

  AnimationController? _pullAnimController;

  final List<bool> _pullBusy = <bool>[false, false, false];

  static const double _pullTriggerDistance = 60.0;
  static const double _pullMaxDistance = 90.0;
  static const double _pullRefreshHeight = 26.0;

  int? _switchTarget;

  static const double _headerCollapseRange = 48.0;

  final GlobalKey<RankPageState> _rankKey = GlobalKey<RankPageState>();
  final GlobalKey<_RadioSectionState> _radioKey =
      GlobalKey<_RadioSectionState>();

  var _sectionIndex = 0;
  late PageController _pageController;

  bool? _lastIsCarMode;

  var _isStartingPersonalFm = false;
  var _isLoadingPersonalFmPreview = false;
  var _hasRequestedPersonalFmPreview = false;

  var _previewRequestSerial = 0;
  List<Song> _personalFmPreviewSongs = const [];

  @override
  void initState() {
    super.initState();

    _sectionIndex = _effectiveSection;
    _selectedSection = _sectionIndex;

    _accountUid = widget.auth.currentUserId;
    _identityRevision = widget.auth.identityRevision;
    _pageController = PageController(initialPage: _sectionIndex);
    _pageController.addListener(_updateHeaderShrink);
    for (final controller in _tabControllers) {
      controller.addListener(_updateHeaderShrink);
    }
    widget.auth.addListener(_handleAuthChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadPersonalFmPreview();
    });
  }

  int get _effectiveSection {
    final shell = widget.sectionIndex;
    if (shell == 0) return _selectedSection;
    return (shell - 1).clamp(0, 2);
  }

  int _selectedSection = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.sectionIndex != 0) {
      _selectedSection = (widget.sectionIndex - 1).clamp(0, 2);
    }
  }

  @override
  void didUpdateWidget(HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectionIndex != widget.sectionIndex) {
      if (!isDesktopFormFactor) {
        _alignTabToShrink(
          widget.sectionIndex,
          _headerShrink.value.clamp(0.0, _headerCollapseRange),
        );
      }
      _sectionIndex = _effectiveSection;
      if (_pageController.hasClients &&
          _pageController.page?.round() != _sectionIndex) {
        _switchTarget = _sectionIndex;
        _pageController.animateToPage(
          _sectionIndex,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _headerSnapController?.dispose();
    _cancelPullAnim();
    for (final pull in _pullExtents) {
      pull.dispose();
    }
    _pageController.dispose();
    _scrollController.dispose();
    for (final controller in _tabControllers) {
      controller.dispose();
    }
    _headerShrink.dispose();
    widget.auth.removeListener(_handleAuthChanged);
    super.dispose();
  }

  void _syncPageControllerForMode(bool isCarMode) {
    if (_lastIsCarMode == null) {
      _lastIsCarMode = isCarMode;
      return;
    }
    if (_lastIsCarMode == isCarMode) return;
    final wasCarMode = _lastIsCarMode!;
    _lastIsCarMode = isCarMode;

    if (!wasCarMode || isCarMode) return;
    if (!_pageController.hasClients &&
        _pageController.initialPage != _sectionIndex) {
      _pageController.dispose();
      _pageController = PageController(initialPage: _sectionIndex);
      _pageController.addListener(_updateHeaderShrink);

      _switchTarget = null;
      return;
    }
    final target = _sectionIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_pageController.hasClients &&
          _pageController.page?.round() != target) {
        _pageController.jumpToPage(target);
      }
    });
  }

  void _updateHeaderShrink() {
    if (!mounted || _syncingHeaderOffsets) return;

    if (isDesktopFormFactor) {
      if (_headerShrink.value != 0.0) _headerShrink.value = 0.0;
      return;
    }
    var page = _sectionIndex.toDouble();
    if (_pageController.hasClients && _pageController.position.haveDimensions) {
      page = (_pageController.page ?? page).clamp(0.0, 2.0);
    }
    final i = page.floor().clamp(0, 2);
    final j = (i + 1).clamp(0, 2);

    void rememberOffsets() {
      for (var k = 0; k < _tabControllers.length; k++) {
        final controller = _tabControllers[k];
        if (controller.hasClients) {
          try {
            _prevTabOffsets[k] = controller.offset;
          } catch (_) {}
        }
      }
    }

    final settled = (page - page.round()).abs() < 0.02;
    if (!settled) {
      final dominant = page.round().clamp(0, 2);
      final keep = _headerShrink.value;
      if (i != dominant) _alignTabToShrink(i, keep);
      if (j != dominant) _alignTabToShrink(j, keep);
      rememberOffsets();
      return;
    }
    final arrived = page.round().clamp(0, 2);
    if (_switchTarget != null &&
        arrived != _switchTarget &&
        arrived == _sectionIndex) {
      _switchTarget = null;
    }
    if (arrived != _sectionIndex || _switchTarget != null) {
      _alignTabToShrink(arrived, _headerShrink.value);
      rememberOffsets();
      return;
    }

    final controller = _tabControllers[arrived];
    if (!controller.hasClients) {
      rememberOffsets();
      return;
    }
    double currentOffset;
    try {
      currentOffset = controller.offset;
    } catch (_) {
      return;
    }
    final prevOffset = _prevTabOffsets[arrived];
    final delta = currentOffset - prevOffset;
    _prevTabOffsets[arrived] = currentOffset;

    for (var k = 0; k < _tabControllers.length; k++) {
      if (k == arrived) continue;
      final other = _tabControllers[k];
      if (other.hasClients) {
        try {
          _prevTabOffsets[k] = other.offset;
        } catch (_) {}
      }
    }
    if (delta.abs() < 0.01) return;

    _cancelHeaderSnap();
    var next = (_headerShrink.value + delta).clamp(0.0, _headerCollapseRange);

    final ceiling = currentOffset.clamp(0.0, _headerCollapseRange);
    if (next > ceiling) next = ceiling;
    if (currentOffset <= 0.5) next = 0.0;
    if ((_headerShrink.value - next).abs() > 0.1) {
      _headerShrink.value = next;
    }

    if (delta > 0) {
      _syncingHeaderOffsets = true;
      try {
        for (var k = 0; k < _tabControllers.length; k++) {
          if (k == arrived) continue;
          final other = _tabControllers[k];
          if (!other.hasClients) continue;
          double otherOffset;
          try {
            otherOffset = other.offset;
          } catch (_) {
            continue;
          }
          if (otherOffset > _headerCollapseRange + 0.5) continue;
          if (otherOffset >= next - 0.5) continue;
          double min;
          double max;
          try {
            min = other.position.minScrollExtent;
            max = other.position.maxScrollExtent;
          } catch (_) {
            continue;
          }
          final target = next.clamp(min, max);
          if ((otherOffset - target).abs() <= 0.5) continue;

          if (target < next - 0.5) continue;
          try {
            other.jumpTo(target);
            _prevTabOffsets[k] = target;
          } catch (_) {}
        }
      } finally {
        _syncingHeaderOffsets = false;
      }
    }
  }

  void _cancelHeaderSnap() {
    final snap = _headerSnapController;
    if (snap != null) {
      _headerSnapController = null;
      try {
        snap.stop();
      } catch (_) {}
      snap.dispose();
    }
  }

  void _snapHeaderDeep() {
    if (!mounted) return;
    final current = _headerShrink.value;
    if (current <= 0.5 || current >= _headerCollapseRange - 0.5) return;
    _cancelHeaderSnap();
    final target = current < _headerCollapseRange / 2
        ? 0.0
        : _headerCollapseRange;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _headerShrink.value = target;
      return;
    }
    final snap = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _headerSnapController = snap;
    final tween = Tween<double>(begin: current, end: target);
    snap.addListener(() {
      if (!mounted || _headerSnapController != snap) return;
      _headerShrink.value = tween.evaluate(snap);
    });
    snap.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (_headerSnapController == snap) _headerSnapController = null;
        snap.dispose();
      }
    });
    unawaited(snap.forward());
  }

  Completer<void>? _pullAnimCompleter;

  void _cancelPullAnim() {
    final completer = _pullAnimCompleter;
    _pullAnimCompleter = null;
    final anim = _pullAnimController;
    _pullAnimController = null;
    if (anim != null) {
      try {
        anim.stop();
      } catch (_) {}
      anim.dispose();
    }
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _animatePullTo(int tabIndex, double target) {
    if (!mounted) {
      _pullExtents[tabIndex].value = target;
      return Future<void>.value();
    }
    _cancelPullAnim();
    final notifier = _pullExtents[tabIndex];
    final start = notifier.value;
    if ((start - target).abs() < 0.5) {
      notifier.value = target;
      return Future<void>.value();
    }
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      notifier.value = target;
      return Future<void>.value();
    }
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _pullAnimController = controller;
    final tween = Tween<double>(begin: start, end: target);
    controller.addListener(() {
      if (_pullAnimController != controller) return;
      notifier.value = tween.evaluate(controller);
    });
    final completer = Completer<void>();
    _pullAnimCompleter = completer;
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (_pullAnimController == controller) _pullAnimController = null;
        if (_pullAnimCompleter == completer) _pullAnimCompleter = null;
        controller.dispose();
        if (!completer.isCompleted) completer.complete();
      }
    });
    unawaited(controller.forward());
    return completer.future;
  }

  void _releasePull(int tabIndex, Future<void> Function() onRefresh) {
    final pull = _pullExtents[tabIndex].value;
    if (pull <= 0.5) return;
    if (_pullBusy[tabIndex]) {
      unawaited(_animatePullTo(tabIndex, 0.0));
      return;
    }
    if (pull < _pullTriggerDistance) {
      unawaited(_animatePullTo(tabIndex, 0.0));
      return;
    }
    _pullBusy[tabIndex] = true;
    if (tabIndex == 0) {
      unawaited(() async {
        try {
          await _animatePullTo(tabIndex, _pullRefreshHeight);
          if (!mounted) return;

          await onRefresh();
        } finally {
          if (mounted) await _animatePullTo(tabIndex, 0.0);
          _pullBusy[tabIndex] = false;
        }
      }());
    } else {
      unawaited(_animatePullTo(tabIndex, 0.0));
      unawaited(() async {
        try {
          await onRefresh();
        } finally {
          _pullBusy[tabIndex] = false;
        }
      }());
    }
  }

  void _alignTargetPostFrame(int index, int attemptsLeft) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_tryAlignTabToShrink(
        index,
        _headerShrink.value.clamp(0.0, _headerCollapseRange),
      )) {
        if (_switchTarget == index) _switchTarget = null;
      } else if (attemptsLeft > 0) {
        _alignTargetPostFrame(index, attemptsLeft - 1);
      } else {
        if (_switchTarget == index) _switchTarget = null;
        _clampHeaderShrinkToTab(index);
      }
    });
  }

  void _clampHeaderShrinkToTab(int index) {
    if (index < 0 || index >= _tabControllers.length) return;
    final controller = _tabControllers[index];
    if (!controller.hasClients) return;
    double offset;
    try {
      offset = controller.offset;
    } catch (_) {
      return;
    }
    final ceiling = offset.clamp(0.0, _headerCollapseRange);
    if (_headerShrink.value > ceiling + 0.1) {
      _headerShrink.value = ceiling;
    }
  }

  bool _tryAlignTabToShrink(int index, double shrink) {
    if (index < 0 || index >= _tabControllers.length) return true;
    final controller = _tabControllers[index];
    if (!controller.hasClients) {
      return false;
    }
    if (controller.offset > _headerCollapseRange + 0.5) return true;
    if (controller.offset >= shrink - 0.5) return true;
    double min;
    double max;
    try {
      min = controller.position.minScrollExtent;
      max = controller.position.maxScrollExtent;
    } catch (_) {
      return false;
    }
    final target = shrink.clamp(min, max);

    if (target < shrink - 0.5) return false;
    if ((controller.offset - target).abs() <= 0.5) return true;
    _syncingHeaderOffsets = true;
    try {
      controller.jumpTo(target);
      _prevTabOffsets[index] = target;
    } catch (_) {
      return false;
    } finally {
      _syncingHeaderOffsets = false;
    }
    return true;
  }

  void _alignTabToShrink(int index, double shrink) {
    if (index < 0 || index >= _tabControllers.length) return;
    final controller = _tabControllers[index];
    if (!controller.hasClients) return;
    if (controller.offset > _headerCollapseRange + 0.5) return;
    if (controller.offset >= shrink - 0.5) return;
    double min;
    double max;
    try {
      min = controller.position.minScrollExtent;
      max = controller.position.maxScrollExtent;
    } catch (_) {
      return;
    }
    final target = shrink.clamp(min, max);
    if ((controller.offset - target).abs() <= 0.5) return;
    _syncingHeaderOffsets = true;
    try {
      controller.jumpTo(target);
      _prevTabOffsets[index] = target;
    } catch (_) {
    } finally {
      _syncingHeaderOffsets = false;
    }
  }

  Future<void> _refreshCurrentSection() {
    return switch (_sectionIndex) {
      1 => _rankKey.currentState?.refresh() ?? Future<void>.value(),
      2 => _radioKey.currentState?.refresh() ?? Future<void>.value(),
      _ => refresh(),
    };
  }

  static const double _tapRefreshScrollThreshold = 8.0;

  void _handleSectionTap(int value, {required bool animatePage}) {
    if (value == _sectionIndex) {
      unawaited(scrollToTopAndRefresh());
      return;
    }

    final heavyPages = {1, 2};
    if (heavyPages.contains(_sectionIndex) || heavyPages.contains(value)) {
      PaintingBinding.instance.imageCache.clear();
    }

    if (!isDesktopFormFactor) {
      _alignTabToShrink(
        value,
        _headerShrink.value.clamp(0.0, _headerCollapseRange),
      );
    }
    setState(() => _sectionIndex = value);
    _selectedSection = value;
    widget.onTabSwitch?.call(value + 1);
    if (animatePage && _pageController.hasClients) {
      _switchTarget = null;
      _pageController.jumpToPage(value);
    }
  }

  Future<void> scrollToTopAndRefresh({bool refreshInParallel = false}) async {
    _switchTarget = null;
    final size = MediaQuery.sizeOf(context);
    final isCarMode =
        size.width > size.height && ThemeController.instance.carModeEnabled;
    if (refreshInParallel) {
      unawaited(_refreshCurrentSection());
    }
    if (isCarMode) {
      if (_scrollController.hasClients) {
        await _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      final controller = _tabControllers[_sectionIndex];
      if (controller.hasClients) {
        try {
          await controller.animateTo(
            0.0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          );
        } catch (_) {}
      }
    }
    if (!mounted) return;
    if (!refreshInParallel) {
      await _refreshCurrentSection();
    }
  }

  bool get isCarScrolled {
    if (!mounted) return false;
    return _scrollController.hasClients &&
        _scrollController.offset > _tapRefreshScrollThreshold;
  }

  void _handleAuthChanged() {
    final uid = widget.auth.currentUserId;
    final revision = widget.auth.identityRevision;
    final uidChanged = uid != _accountUid;
    final revisionChanged = revision != _identityRevision;
    final identityChanged = uidChanged || revisionChanged;

    _accountUid = uid;
    _identityRevision = revision;
    if (identityChanged) {
      _onAccountIdentityChanged(uidChanged: uidChanged);
    }

    if (!widget.auth.isRestoring) {
      if (widget.auth.isLoggedIn) {
        _loadPersonalFmPreview();
      } else if (_personalFmPreviewSongs.isNotEmpty ||
          _hasRequestedPersonalFmPreview) {
        _hasRequestedPersonalFmPreview = false;
        if (mounted) {
          setState(() => _personalFmPreviewSongs = const []);
        } else {
          _personalFmPreviewSongs = const [];
        }
      }
    }
    if (widget.auth.isRestoring || !widget.auth.isLoggedIn) {
      return;
    }

    if (identityChanged) return;

    loadIfNeverLoaded();
  }

  void _onAccountIdentityChanged({required bool uidChanged}) {
    final uid = widget.auth.currentUserId;

    if (uidChanged &&
        uid != null &&
        uid.isNotEmpty &&
        _loadedDataOwnerUid == uid) {
      _resetPreviewForIdentity();
      widget.player.resetPersonalFmForAccountSwitch();

      unawaited(revalidateSilently());
      return;
    }

    invalidateForIdentityChange();

    _resetPreviewForIdentity();

    if (uidChanged) {
      widget.player.resetPersonalFmForAccountSwitch();
    }

    if (uid == null || uid.isEmpty) return;

    unawaited(_wipeHomeCacheAndReload());
  }

  void _resetPreviewForIdentity() {
    _previewRequestSerial++;
    _hasRequestedPersonalFmPreview = false;
    _personalFmPreviewSongs = const [];
    _isLoadingPersonalFmPreview = false;
  }

  Future<void> _wipeHomeCacheAndReload() async {
    var wiped = true;
    try {
      await widget.cache.remove(cacheKey);
    } catch (error) {
      debugPrint('[KGGM][home] 清理首页缓存失败: $error');
      wiped = false;
    }
    await reloadForIdentityChange(skipDisk: !wiped);
  }

  Future<void> _checkAndAutoPlay() async {
    if (!widget.player.autoPlayOnStartupEnabled || _hasAutoPlayed) return;

    if (_autoPlayPending) return;
    _autoPlayPending = true;
    try {
      await widget.player.startupRestored.timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
      if (!mounted) return;

      if (!widget.player.autoPlayOnStartupEnabled || _hasAutoPlayed) return;

      final data = _latestHomeData;
      if (data == null) return;

      final selection = widget.player.startupPlaySelection;
      final hasRestored = widget.player.hasRestoredPlaybackState;
      final songs = data.daily.songs;

      if (selection.source == StartupPlaySource.dailyRecommend &&
          !data.daily.isForToday) {
        debugPrint('[KGGM][home] 开机自启待今日每日推荐：当前数据非今日拉取');
        return;
      }

      if (selection.source == StartupPlaySource.lastSession &&
          !hasRestored &&
          songs.isEmpty) {
        debugPrint('[KGGM][home] 开机自启待数据：恢复未完成且每日推荐为空');
        return;
      }
      _hasAutoPlayed = true;
      debugPrint('[KGGM][home] 开机自启消费本次机会: ${selection.summary}');

      WidgetsBinding.instance.ensureVisualUpdate();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final delay = defaultTargetPlatform == TargetPlatform.windows
            ? const Duration(milliseconds: 300)
            : Duration.zero;
        Future<void>.delayed(delay, () {
          if (!mounted) return;
          unawaited(
            _startStartupPlayback(
              selection: selection,
              hasRestored: hasRestored,
              dailySongs: songs,
            ),
          );
        });
      });
    } finally {
      _autoPlayPending = false;
    }
  }

  Future<void> _startStartupPlayback({
    required StartupPlaySelection selection,
    required bool hasRestored,
    required List<Song> dailySongs,
  }) async {
    var started = false;
    try {
      switch (selection.source) {
        case StartupPlaySource.lastSession:
          break;
        case StartupPlaySource.dailyRecommend:
          started = _playStartupSongs(dailySongs);
          break;
        case StartupPlaySource.liked:
          await _waitAuthRestored();
          final liked = widget.auth.isLoggedIn
              ? widget.auth.likedPlaylist
              : null;
          if (liked != null) {
            started = _playStartupSongs(
              await widget.api.playlistSongs(liked.id, fetchAll: true),
            );
          }
          break;
        case StartupPlaySource.playlist:
          await _waitAuthRestored();
          final id = selection.targetId;
          if (widget.auth.isLoggedIn && id != null) {
            started = _playStartupSongs(
              await widget.api.playlistSongs(id, fetchAll: true),
            );
          }
          break;
        case StartupPlaySource.rank:
          final rankId = int.tryParse(selection.targetId ?? '');
          if (rankId != null) {
            started = _playStartupSongs(
              await widget.api.rankAudioAll(rankId: rankId),
            );
          }
          break;
        case StartupPlaySource.personalFm:
          await _waitAuthRestored();
          if (widget.auth.isLoggedIn) {
            started = await widget.player.startPersonalFm();
          }
          break;
      }
    } catch (error) {
      debugPrint('[KGGM][home] 启动播放来源失败，回退: $error');
    }
    if (started) return;

    if (widget.player.isPlaying) {
      debugPrint('[KGGM][home] 用户已起播，放弃启动来源回退');
      return;
    }

    if (hasRestored) {
      unawaited(widget.player.resumePlayback(userInitiated: false));
    } else if (dailySongs.isNotEmpty) {
      unawaited(
        widget.player.playSong(
          dailySongs.first,
          queue: List<Song>.of(dailySongs),
          userInitiated: false,
        ),
      );
    }
  }

  bool _playStartupSongs(List<Song> songs) {
    if (songs.isEmpty) return false;

    if (widget.player.isPlaying) return false;
    unawaited(
      widget.player.playSong(
        songs.first,
        queue: List<Song>.of(songs),
        userInitiated: false,
      ),
    );
    return true;
  }

  Future<void> _waitAuthRestored() async {
    final auth = widget.auth;
    if (!auth.isRestoring) return;
    final completer = Completer<void>();
    void listener() {
      if (!auth.isRestoring && !completer.isCompleted) {
        completer.complete();
      }
    }

    auth.addListener(listener);
    try {
      await completer.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    } finally {
      auth.removeListener(listener);
    }
  }

  Future<List<Song>> _loadTopSongsSafe() async {
    try {
      return await widget.api.topSongs();
    } catch (_) {
      return const [];
    }
  }

  Future<List<RecommendedSongCard>> _loadRecommendedSongCardsSafe() async {
    try {
      return await widget.api.recommendedSongCards();
    } catch (_) {
      return const [];
    }
  }

  @override
  CacheService get cache => widget.cache;

  @override
  HomeData? get cachedData =>
      _cachedOwnerUid == widget.auth.currentUserId ? _cachedData : null;

  @override
  set cachedData(HomeData? value) {
    _cachedOwnerUid = value == null ? null : widget.auth.currentUserId;
    if (value != null) {
      final uid = widget.auth.currentUserId;
      if (uid != null && uid.isNotEmpty) _loadedDataOwnerUid = uid;
    }
    _cachedData = value;
  }

  @override
  String get cacheKey => CacheService.homeCacheKey;

  @override
  Object? get dataOwnerToken => widget.auth.currentUserId;

  @override
  Duration get cacheTtl => AppConfig.homeCacheTtl;

  @override
  HomeData decodeCache(Map<String, dynamic> json) {
    final owner = (json['ownerUid'] as String?)?.trim() ?? '';
    final current = widget.auth.currentUserId?.trim() ?? '';
    if (owner.isEmpty) {
      if (current.isNotEmpty) {
        throw StateError('首页缓存缺少归属信息，按未命中处理');
      }
    } else if (current.isNotEmpty && owner != current) {
      throw StateError('首页缓存属于另一个账号（$owner ≠ $current）');
    }

    if (owner.isNotEmpty) _loadedDataOwnerUid = owner;
    return HomeData(
      daily: DailyRecommend.fromCache(json['daily'] as Map<String, dynamic>),
      playlists: (json['playlists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PlaylistSummary.fromCache)
          .toList(),
      topSongs: (json['topSongs'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Song.fromCache)
          .where((song) => song.hash.isNotEmpty)
          .toList(),
      recommendedSongCards: (json['recommendedSongCards'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RecommendedSongCard.fromCache)
          .where((card) => card.cardId > 0 && card.songs.isNotEmpty)
          .toList(),
    );
  }

  @override
  Map<String, dynamic> encodeCache(HomeData data) => {
    'ownerUid': widget.auth.currentUserId ?? '',
    'daily': data.daily.toCache(),
    'playlists': data.playlists.map((p) => p.toCache()).toList(),
    'topSongs': data.topSongs.map((song) => song.toCache()).toList(),
    'recommendedSongCards': data.recommendedSongCards
        .map((card) => card.toCache())
        .toList(),
  };

  @override
  bool hasContent(HomeData data) =>
      data.daily.songs.isNotEmpty ||
      data.playlists.isNotEmpty ||
      data.topSongs.isNotEmpty ||
      data.recommendedSongCards.isNotEmpty;

  @override
  Future<HomeData> fetchData() async {
    final results = await Future.wait([
      widget.api.dailyRecommend(),
      widget.api.recommendedPlaylists(),
      _loadTopSongsSafe(),
      _loadRecommendedSongCardsSafe(),
    ]);
    return HomeData(
      daily: results[0] as DailyRecommend,
      playlists: results[1] as List<PlaylistSummary>,
      topSongs: results[2] as List<Song>,
      recommendedSongCards: results[3] as List<RecommendedSongCard>,
    );
  }

  @override
  void onDataArrived(HomeData data) {
    _latestHomeData = data;
    unawaited(_checkAndAutoPlay());
  }

  Future<void> _openPersonalFmList() async {
    if (widget.player.queue.isEmpty) {
      await _startPersonalFm();
      if (!mounted) return;
    }
    showQueueSheet(context, widget.player);
  }

  Future<void> _playPersonalFm() async {
    await _startPersonalFm();
  }

  void _openPlaylist(PlaylistSummary playlist) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlist: playlist,
        ),
      ),
    );
  }

  Future<void> _playPlaylist(PlaylistSummary playlist) async {
    try {
      final fullCacheKey = 'playlist_full_${playlist.id}';
      final cached = await widget.cache.read<Map<String, dynamic>>(
        fullCacheKey,
        decode: (j) => j,
        ttl: AppConfig.playlistDetailTtl,
      );
      List<Song> songs = const [];
      if (cached != null && cached.data['songs'] is List) {
        songs = (cached.data['songs'] as List)
            .whereType<Map<String, dynamic>>()
            .map(Song.fromCache)
            .where((s) => s.hash.isNotEmpty)
            .toList();
      }
      if (songs.isEmpty) {
        Toast.info('正在获取歌单曲目…');
        songs = await widget.api.playlistSongs(
          playlist.id,
          page: 1,
          pageSize: 60,
        );
      }
      if (!mounted) return;
      if (songs.isNotEmpty) {
        widget.player.playSong(songs.first, queue: List<Song>.of(songs));
        Toast.show('正在播放歌单：${playlist.title}', type: ToastType.success);
      } else {
        Toast.error('歌单暂无可播放曲目');
      }
    } catch (_) {
      if (mounted) {
        Toast.error('播放失败，请稍后重试');
      }
    }
  }

  @override
  void onManualRefreshStart() {
    if (!widget.player.isPersonalFmActive) {
      unawaited(_loadPersonalFmPreview(force: true));
    }
  }

  Future<void> _loadPersonalFmPreview({bool force = false}) async {
    if (force) {
      _hasRequestedPersonalFmPreview = false;
    }

    if (widget.player.isPersonalFmActive) return;

    final uid = widget.auth.currentUserId;
    if (!mounted ||
        widget.auth.isRestoring ||
        uid == null ||
        uid.isEmpty ||
        _isLoadingPersonalFmPreview ||
        _hasRequestedPersonalFmPreview) {
      return;
    }

    _hasRequestedPersonalFmPreview = true;

    final serial = ++_previewRequestSerial;
    setState(() => _isLoadingPersonalFmPreview = true);
    List<Song>? songs;
    try {
      songs = await widget.api.personalFm();
    } catch (_) {
      if (serial == _previewRequestSerial) {
        _hasRequestedPersonalFmPreview = false;
      }
    }

    if (!mounted || serial != _previewRequestSerial) return;
    final sameAccount = widget.auth.currentUserId == uid;
    if (!sameAccount) {
      _hasRequestedPersonalFmPreview = false;
    }
    setState(() {
      if (songs != null && sameAccount) {
        _personalFmPreviewSongs = songs;
      }
      _isLoadingPersonalFmPreview = false;
    });
    if (!sameAccount) {
      unawaited(_loadPersonalFmPreview());
    }
  }

  Future<void> _startPersonalFm() async {
    if (widget.player.isPersonalFmActive) {
      await widget.player.togglePlay();
      return;
    }
    if (_isStartingPersonalFm) {
      return;
    }
    if (!widget.auth.isLoggedIn) {
      Toast.info('登录后才能使用红心猜你喜欢');
      return;
    }

    setState(() => _isStartingPersonalFm = true);
    try {
      final success = await widget.player.startPersonalFm(
        initialSongs: _personalFmPreviewSongs,
      );
      if (!success) {
        Toast.error(widget.player.errorMessage ?? '私人 FM 加载失败，请稍后再试');
      }
    } finally {
      if (mounted) {
        setState(() => _isStartingPersonalFm = false);
      }
    }
  }

  void _openDailyRecommend(DailyRecommend daily) {
    final playlist = PlaylistSummary(
      id: 'daily_recommend',
      title: '每日推荐',
      subtitle: daily.subtitle ?? '根据你的听歌偏好，每日精心推荐',
      coverUrl:
          daily.coverUrl ??
          (daily.songs.isNotEmpty ? daily.songs.first.coverUrl : null),
      songCount: daily.songs.length,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlist: playlist,
          initialSongs: daily.songs,
        ),
      ),
    );
  }

  void _openRecommendedSongCard(RecommendedSongCard card) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          playlist: PlaylistSummary(
            id: 'recommended-card-${card.cardId}',
            title: card.title,
            subtitle: card.description?.trim().isNotEmpty == true
                ? card.description
                : card.songSummary,
            coverUrl: card.coverUrl,
            songCount: card.songs.length,
          ),
          initialSongs: card.songs,

          readOnly: true,
        ),
      ),
    );
  }

  void _openRecommendedPlaylists(List<PlaylistSummary> playlists) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RecommendedPlaylistsPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          initialPlaylists: playlists,
        ),
      ),
    );
  }

  void _openTopSongs(List<Song> songs) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TopSongsPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          initialSongs: songs,
        ),
      ),
    );
  }

  void _playSong(Song song, List<Song> queue) {
    if (openPlayerIfSameSong(
      context,
      player: widget.player,
      auth: widget.auth,
      song: song,
    )) {
      return;
    }

    widget.player.playSong(song, queue: List<Song>.of(queue));
  }

  void _openSettings() {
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
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<HomeData>(
      future: sectionFuture,
      builder: (context, snapshot) {
        final data = snapshot.data ?? cachedData;

        final isDesktop = isDesktopFormFactor;
        final size = MediaQuery.sizeOf(context);
        final topPadding = MediaQuery.paddingOf(context).top;
        final isLandscape = size.width > size.height;
        final isCarMode =
            isLandscape && ThemeController.instance.carModeEnabled;

        final tabletShell =
            !isCarMode &&
            !isDesktop &&
            AdaptiveLayout.isTouchSidebarWidth(size.width);
        final wideShell = isDesktop || tabletShell;

        _syncPageControllerForMode(isCarMode);

        if (widget.flatCq && !isCarMode) {
          final bottomInset = MediaQuery.paddingOf(context).bottom;
          final flatBody = data == null
              ? CustomScrollView(
                  controller: _tabControllers[0],
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: ClampingScrollPhysics(),
                  ),
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 80)),
                    if (snapshot.hasError)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _ErrorView(
                          message: snapshot.error.toString(),
                          onRetry: refresh,
                        ),
                      )
                    else
                      const SliverToBoxAdapter(child: _HomeSkeleton()),
                  ],
                )
              : RefreshIndicator(
                  onRefresh: refresh,
                  child: CustomScrollView(
                    controller: _tabControllers[0],
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: ClampingScrollPhysics(),
                    ),
                    slivers: [
                      const SliverToBoxAdapter(child: SizedBox(height: 80)),
                      ..._recommendSlivers(
                        data,
                        isDesktop: isDesktop,
                        tabletShell: tabletShell,
                        wideShell: wideShell,
                      ),
                      SliverToBoxAdapter(
                        child: RankPage(
                          key: _rankKey,
                          api: widget.api,
                          auth: widget.auth,
                          player: widget.player,
                          cache: widget.cache,
                          showNewSongs: false,
                          embedded: true,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: _RadioSection(
                          key: _radioKey,
                          api: widget.api,
                          player: widget.player,
                          cache: widget.cache,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(height: 150 + bottomInset),
                      ),
                    ],
                  ),
                );
          return M3HomeScaffold(
            title: '推荐',
            sectionIndex: _sectionIndex,
            onSectionSelected: (_) {},
            onSearch: _openSearch,
            onSettings: _openSettings,
            bare: true,
            body: flatBody,
          );
        }

        Widget content;
        if (data == null) {
          if (snapshot.hasError) {
            content = CustomScrollView(
              controller: _scrollController,
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _ErrorView(
                    message: snapshot.error.toString(),
                    onRetry: refresh,
                  ),
                ),
              ],
            );
          } else {
            content = CustomScrollView(
              controller: _scrollController,
              slivers: const [SliverToBoxAdapter(child: _HomeSkeleton())],
            );
          }
        } else if (!isCarMode) {
          final tabPhysics = isDesktop
              ? const ClampingScrollPhysics()
              : const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                );

          Widget tabScrollView({
            required ScrollController controller,
            required PageStorageKey<String> bodyKey,
            required List<Widget> slivers,
            required Future<void> Function() onRefresh,
            required int tabIndex,
            bool combinedRefreshIndicator = false,
          }) {
            final pullNotifier = _pullExtents[tabIndex];

            Widget pullSpacer() {
              if (isDesktop || isCarMode) return const SizedBox.shrink();
              return ValueListenableBuilder<double>(
                valueListenable: pullNotifier,
                builder: (context, pull, _) {
                  if (combinedRefreshIndicator) {
                    final refreshing = showRefreshEqualizer;
                    final height = refreshing
                        ? _pullRefreshHeight
                        : pull.clamp(0.0, _pullMaxDistance);
                    if (height <= 0.5) return const SizedBox.shrink();
                    final showBars = refreshing || pull > 12.0;
                    return SizedBox(
                      height: height,
                      child: Center(
                        child: showBars
                            ? const RefreshEqualizer(visible: true, height: 20)
                            : const SizedBox.shrink(),
                      ),
                    );
                  }
                  if (pull <= 0.5) return const SizedBox.shrink();
                  return SizedBox(
                    height: pull,
                    child: Center(
                      child: pull > 12.0
                          ? const RefreshEqualizer(visible: true, height: 20)
                          : const SizedBox.shrink(),
                    ),
                  );
                },
              );
            }

            return NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth != 0 ||
                    notification.metrics.axis != Axis.vertical) {
                  return false;
                }

                if (!isDesktop && !isCarMode) {
                  if (notification is ScrollStartNotification) {
                    if ((notification.metrics.extentBefore) <= 0.5) {
                      _cancelPullAnim();
                    }
                  } else if (notification is OverscrollNotification) {
                    if (notification.metrics.extentBefore <= 0.5 &&
                        notification.overscroll < 0) {
                      _cancelPullAnim();
                      final next =
                          (pullNotifier.value - notification.overscroll).clamp(
                            0.0,
                            _pullMaxDistance,
                          );
                      pullNotifier.value = next;
                    }
                  } else if (notification is ScrollUpdateNotification) {
                    if (notification.metrics.extentBefore > 0.5 &&
                        pullNotifier.value > 0) {
                      pullNotifier.value = 0.0;
                    }
                  }
                }
                if (notification is ScrollEndNotification) {
                  if (pullNotifier.value <= 0.5 && controller.hasClients) {
                    final offset = controller.offset;
                    if (offset > 0 && offset < _headerCollapseRange) {
                      _cancelHeaderSnap();
                      final target = offset < _headerCollapseRange / 2
                          ? 0.0
                          : _headerCollapseRange;
                      if (MediaQuery.maybeDisableAnimationsOf(context) ??
                          false) {
                        controller.jumpTo(target);
                      } else {
                        unawaited(
                          controller.animateTo(
                            target,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOutCubic,
                          ),
                        );
                      }
                    } else if (offset >= _headerCollapseRange) {
                      _snapHeaderDeep();
                    }
                  }

                  if (!isDesktop && !isCarMode) {
                    _releasePull(tabIndex, onRefresh);
                  }
                }
                return false;
              },
              child: CustomScrollView(
                key: bodyKey,
                controller: controller,
                physics: tabPhysics,
                slivers: [
                  SliverToBoxAdapter(child: pullSpacer()),
                  ...slivers,
                ],
              ),
            );
          }

          final pageView = KeyedSubtree(
            key: _homeTabsPageViewHostKey,
            child: PageView(
              key: const Key('home_tabs_page_view'),
              controller: _pageController,

              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (index) {
                setState(() {
                  _sectionIndex = index;
                });
                widget.onTabSwitch?.call(index + 1);

                if (isDesktopFormFactor) {
                  _switchTarget = null;
                } else {
                  _alignTargetPostFrame(index, 60);
                }
              },
              children: [
                _HomeTabKeepAlive(
                  child: tabScrollView(
                    controller: _tabControllers[0],
                    bodyKey: const PageStorageKey<String>('home_tab_recommend'),
                    onRefresh: refresh,
                    tabIndex: 0,

                    combinedRefreshIndicator: true,
                    slivers: [
                      ..._recommendSlivers(
                        data,
                        isDesktop: isDesktop,
                        tabletShell: tabletShell,
                        wideShell: wideShell,
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: wideShell
                              ? 24
                              : 96 + MediaQuery.paddingOf(context).bottom,
                        ),
                      ),
                    ],
                  ),
                ),

                _HomeTabKeepAlive(
                  child: tabScrollView(
                    controller: _tabControllers[1],
                    bodyKey: const PageStorageKey<String>('home_tab_rank'),
                    onRefresh: () =>
                        _rankKey.currentState?.refresh() ??
                        Future<void>.value(),
                    tabIndex: 1,
                    slivers: [
                      SliverToBoxAdapter(
                        child: RankPage(
                          key: _rankKey,
                          api: widget.api,
                          auth: widget.auth,
                          player: widget.player,
                          cache: widget.cache,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: wideShell
                              ? 24
                              : 96 + MediaQuery.paddingOf(context).bottom,
                        ),
                      ),
                    ],
                  ),
                ),

                _HomeTabKeepAlive(
                  child: tabScrollView(
                    controller: _tabControllers[2],
                    bodyKey: const PageStorageKey<String>('home_tab_radio'),
                    onRefresh: () =>
                        _radioKey.currentState?.refresh() ??
                        Future<void>.value(),
                    tabIndex: 2,
                    slivers: [
                      SliverToBoxAdapter(
                        child: _RadioSection(
                          key: _radioKey,
                          api: widget.api,
                          player: widget.player,
                          cache: widget.cache,
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: wideShell
                              ? 24
                              : 96 + MediaQuery.paddingOf(context).bottom,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
          if (wideShell) {
            const sectionTitles = ['推荐', '排行榜', '电台'];
            content = Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    (isDesktop ? 12 : 12 + topPadding),
                    12,
                    4,
                  ),
                  child: Row(
                    children: [
                      Text(
                        sectionTitles[_sectionIndex.clamp(0, 2).toInt()],
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: pageView),
              ],
            );
          } else {
            content = pageView;
          }
        } else {
          content = CustomScrollView(
            controller: _scrollController,
            physics: isDesktop
                ? const ClampingScrollPhysics()
                : const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: RefreshEqualizer(visible: showRefreshEqualizer),
              ),
              SliverToBoxAdapter(
                child: _RecommendHeader(
                  auth: widget.auth,
                  sectionIndex: _sectionIndex,
                  showRefreshEqualizer: false,
                  onSectionChanged: (value) {
                    if (value == -1) {
                      widget.onTabSwitch?.call(0);
                    } else {
                      _handleSectionTap(value, animatePage: false);
                    }
                  },
                  onPersonalFmPlay: _startPersonalFm,
                  isPersonalFmLoading: _isStartingPersonalFm,
                  personalFmPreviewSong: _personalFmPreviewSongs.isEmpty
                      ? null
                      : _personalFmPreviewSongs.first,
                  onDailyRecommendTap: data.daily.songs.isEmpty
                      ? null
                      : () => _openDailyRecommend(data.daily),
                  api: widget.api,
                  player: widget.player,

                  onRefresh: isDesktop ? refresh : null,
                ),
              ),
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    _PersistentTabPane(
                      visible: _sectionIndex == 0,
                      child: Column(
                        children: [
                          if (data.recommendedSongCards.isNotEmpty)
                            _RecommendedSongCardRail(
                              key: ValueKey(
                                'car_recommend_card_rail_$railResetEpoch',
                              ),
                              cards: data.recommendedSongCards,
                              onTap: _openRecommendedSongCard,
                            ),
                          _PlaylistRail(
                            key: ValueKey('car_playlist_rail_$railResetEpoch'),
                            playlists: data.playlists,
                            onTap: _openPlaylist,
                            onPlay: _playPlaylist,
                            onTapTitle: () =>
                                _openRecommendedPlaylists(data.playlists),
                          ),
                          if (data.topSongs.isNotEmpty)
                            _TopSongRail(
                              key: ValueKey('car_topsong_rail_$railResetEpoch'),
                              songs: data.topSongs,
                              onPlay: (song) => _playSong(song, data.topSongs),
                              onTapTitle: () => _openTopSongs(data.topSongs),
                            ),
                        ],
                      ),
                    ),
                    _PersistentTabPane(
                      visible: _sectionIndex == 1,
                      child: RankPage(
                        key: _rankKey,
                        api: widget.api,
                        auth: widget.auth,
                        player: widget.player,
                        cache: widget.cache,
                      ),
                    ),
                    _PersistentTabPane(
                      visible: _sectionIndex == 2,
                      child: _RadioSection(
                        key: _radioKey,
                        api: widget.api,
                        player: widget.player,
                        cache: widget.cache,
                      ),
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: isDesktopFormFactor
                      ? 24
                      : 96 + MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
          );
        }

        final safeContent = ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: content,
        );

        return M3HomeScaffold(
          title: _m3SectionTitle(_effectiveSection),
          sectionIndex: _effectiveSection,
          onSectionSelected: (i) => _handleSectionTap(i, animatePage: true),
          onSearch: _openSearch,
          onSettings: _openSettings,

          onIdentify: IdentifyService.isSupported ? _openIdentify : null,
          onSearchWithQuery: _openSearch,
          showTitleRow: !widget.fixedHeaderInShell,
          body: safeContent,
        );
      },
    );
  }

  List<Widget> _recommendSlivers(
    HomeData data, {
    required bool isDesktop,
    required bool tabletShell,
    required bool wideShell,
  }) {
    return [
      if (isDesktop)
        SliverToBoxAdapter(
          child: RefreshEqualizer(visible: showRefreshEqualizer),
        ),

      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isDesktop || tabletShell ? 620 : double.infinity,
            ),
            child: _FeatureShelf(
              player: widget.player,
              onPersonalFmPlay: _startPersonalFm,
              onOpenPersonalFmList: _openPersonalFmList,
              onPlayAndOpenPlayer: _playPersonalFm,
              isPersonalFmLoading: _isStartingPersonalFm,
              personalFmPreviewSong: _personalFmPreviewSongs.isEmpty
                  ? null
                  : _personalFmPreviewSongs.first,
              onDailyRecommendTap: data.daily.songs.isEmpty
                  ? null
                  : () => _openDailyRecommend(data.daily),
            ),
          ),
        ),
      ),

      if (data.recommendedSongCards.isNotEmpty)
        _RecommendedSongCardRail(
          key: ValueKey('recommend_card_rail_$railResetEpoch'),
          asSlivers: true,
          cards: data.recommendedSongCards,
          onTap: _openRecommendedSongCard,
        ),

      _PlaylistRail(
        key: ValueKey('playlist_rail_$railResetEpoch'),
        asSlivers: true,
        playlists: data.playlists,
        onTap: _openPlaylist,
        onPlay: _playPlaylist,
        onTapTitle: () => _openRecommendedPlaylists(data.playlists),
      ),
      if (data.topSongs.isNotEmpty)
        _TopSongRail(
          key: ValueKey('topsong_rail_$railResetEpoch'),
          asSlivers: true,
          songs: data.topSongs,
          onPlay: (song) => _playSong(song, data.topSongs),
          onTapTitle: () => _openTopSongs(data.topSongs),
        ),
    ];
  }

  String _m3SectionTitle(int sectionIndex) {
    switch (sectionIndex) {
      case 1:
        return '排行榜';
      case 2:
        return '电台';
      default:
        return '推荐';
    }
  }

  void _openIdentify() {
    if (!IdentifyService.tryConsumeEntry()) return;
    final navigator = ThemeController.instance.isCoolQuack
        ? Navigator.of(context)
        : Navigator.of(context, rootNavigator: true);
    navigator.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => IdentifyPage(
          player: widget.player,
          auth: widget.auth,
          musicApi: widget.api,
        ),
      ),
    );
  }

  void _openSearch([String? initialQuery]) {
    final query = initialQuery?.trim();
    Navigator.of(context).push(
      searchPageRoute(
        builder: (_) => SearchPage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
          initialQuery: (query == null || query.isEmpty) ? null : query,
        ),
      ),
    );
  }
}

class _HomeTabKeepAlive extends StatefulWidget {
  const _HomeTabKeepAlive({required this.child});
  final Widget child;

  @override
  State<_HomeTabKeepAlive> createState() => _HomeTabKeepAliveState();
}

class _HomeTabKeepAliveState extends State<_HomeTabKeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _RecommendHeader extends StatelessWidget {
  const _RecommendHeader({
    required this.auth,
    required this.sectionIndex,
    required this.onSectionChanged,
    required this.onPersonalFmPlay,
    required this.isPersonalFmLoading,
    required this.personalFmPreviewSong,
    required this.onDailyRecommendTap,
    required this.api,
    required this.player,
    this.onRefresh,
    this.showRefreshEqualizer = false,
  });

  final AuthController auth;
  final int sectionIndex;
  final ValueChanged<int> onSectionChanged;
  final VoidCallback onPersonalFmPlay;
  final bool isPersonalFmLoading;
  final Song? personalFmPreviewSong;

  final VoidCallback? onDailyRecommendTap;
  final MusicApi api;
  final PlayerController player;

  final bool showRefreshEqualizer;

  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;

    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    final isUltraWide =
        isCarMode &&
        size.width >= 1150 &&
        size.height >= 600 &&
        (size.width / size.height) > 2.0;

    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(18, isCarMode ? 4 : 10, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sectionIndex == 0) ...[
                const SizedBox(height: 12),
                RefreshEqualizer(visible: showRefreshEqualizer),
                if (isUltraWide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 6,
                        child: _FeatureShelf(
                          player: player,
                          onPersonalFmPlay: onPersonalFmPlay,
                          isPersonalFmLoading: isPersonalFmLoading,
                          personalFmPreviewSong: personalFmPreviewSong,
                          onOpenPersonalFmList: onPersonalFmPlay,
                          onPlayAndOpenPlayer: onPersonalFmPlay,
                        ),
                      ),

                      const SizedBox(width: 16),
                      Expanded(
                        flex: 4,
                        child: _CarQuickStatsPills(
                          auth: auth,
                          player: player,
                          onSwitchToMyTab: () => onSectionChanged(-1),
                          api: api,
                          isSideBySide: true,
                        ),
                      ),
                    ],
                  )
                else ...[
                  _FeatureShelf(
                    player: player,
                    onPersonalFmPlay: onPersonalFmPlay,
                    isPersonalFmLoading: isPersonalFmLoading,
                    personalFmPreviewSong: personalFmPreviewSong,
                    onOpenPersonalFmList: onPersonalFmPlay,
                    onPlayAndOpenPlayer: onPersonalFmPlay,
                  ),
                  if (isCarMode)
                    _CarQuickStatsPills(
                      auth: auth,
                      player: player,
                      onSwitchToMyTab: () => onSectionChanged(-1),
                      api: api,
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PersistentTabPane extends StatelessWidget {
  const _PersistentTabPane({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TickerMode(
      enabled: visible,
      child: Offstage(offstage: !visible, child: child),
    );
  }
}

class _FeatureShelf extends StatelessWidget {
  const _FeatureShelf({
    required this.player,
    required this.onPersonalFmPlay,
    required this.isPersonalFmLoading,
    required this.personalFmPreviewSong,
    required this.onOpenPersonalFmList,
    required this.onPlayAndOpenPlayer,
    this.onDailyRecommendTap,
  });

  final PlayerController player;
  final VoidCallback onPersonalFmPlay;
  final bool isPersonalFmLoading;
  final Song? personalFmPreviewSong;

  final VoidCallback onOpenPersonalFmList;

  final VoidCallback onPlayAndOpenPlayer;

  final VoidCallback? onDailyRecommendTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        final fmActive = player.isPersonalFmActive;
        final currentFmSong = fmActive
            ? player.currentSong
            : personalFmPreviewSong;
        final isPlayingFm = fmActive && player.isPlaying;

        final loading =
            (isPersonalFmLoading || player.isLoadingPersonalFm) && !isPlayingFm;
        return _FeatureCard(
          title: '今日份的音乐推荐！',

          subtitle: currentFmSong?.title ?? '私人 FM',

          trailing: currentFmSong?.artist.isNotEmpty == true
              ? currentFmSong!.artist
              : null,
          imageUrl: currentFmSong?.coverUrl,
          gradient: const [Color(0xFFFFD88E), Color(0xFFFF8DA2)],

          onTap: onOpenPersonalFmList,

          onPlay: onPlayAndOpenPlayer,
          loading: loading,
          icon: isPlayingFm ? Icons.pause_rounded : Icons.play_arrow_rounded,
        );
      },
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.gradient,
    required this.onTap,
    required this.onPlay,
    this.loading = false,
    this.icon = Icons.play_arrow_rounded,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final List<Color> gradient;
  final VoidCallback onTap;
  final VoidCallback onPlay;

  final bool loading;

  final IconData icon;

  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    final imageSize = isCarMode ? 96.0 : 80.0;
    final playSize = isCarMode ? 56.0 : 50.0;
    final playIconSize = isCarMode ? 28.0 : 24.0;
    final gap = isCarMode ? 14.0 : 10.0;
    final titleGap = isCarMode ? 7.0 : 6.0;
    final tagHPadding = isCarMode ? 9.0 : 7.0;
    final tagVPadding = isCarMode ? 4.5 : 3.0;
    final tagFontSize = isCarMode ? 14.0 : 12.0;
    final titleFontSize = isCarMode ? 19.0 : 16.0;
    final hintFontSize = isCarMode ? 14.0 : 12.5;

    final cardPadding = isCarMode
        ? const EdgeInsets.all(16)
        : const EdgeInsets.all(14);

    return Container(
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: loading ? null : onTap,
          mouseCursor: SystemMouseCursors.click,
          child: Padding(
            padding: cardPadding,
            child: Row(
              children: [
                Container(
                  width: imageSize,
                  height: imageSize,
                  decoration: CqSquircleDecoration(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: CqClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: imageUrl == null
                        ? DecoratedBox(
                            decoration: CqSquircleDecoration(
                              gradient: LinearGradient(colors: gradient),
                            ),
                            child: Icon(
                              Icons.album_rounded,
                              color: Colors.white,
                              size: isCarMode ? 36 : 28,
                            ),
                          )
                        : RetryableNetworkImage(
                            url: imageUrl!,
                            fit: BoxFit.cover,
                            cacheWidth: 300,
                            cacheHeight: 300,
                            errorBuilder: (_, _, _) => DecoratedBox(
                              decoration: CqSquircleDecoration(
                                gradient: LinearGradient(colors: gradient),
                              ),
                              child: Icon(
                                Icons.music_note_rounded,
                                color: Colors.white,
                                size: isCarMode ? 32 : 26,
                              ),
                            ),
                          ),
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: tagHPadding,
                          vertical: tagVPadding,
                        ),
                        decoration: CqSquircleDecoration(
                          color: colorScheme.primary.withValues(
                            alpha: isDark ? .18 : .10,
                          ),
                          borderRadius: BorderRadius.circular(
                            isCarMode ? 8 : 7,
                          ),
                        ),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: tagFontSize,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      SizedBox(height: titleGap),

                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: titleFontSize,
                          height: 1.2,
                        ),
                      ),
                      SizedBox(height: titleGap),

                      if (trailing != null && trailing!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            trailing!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                            style: TextStyle(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: hintFontSize + 0.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (loading)
                  SizedBox.square(
                    dimension: playSize,
                    child: Padding(
                      padding: EdgeInsets.all(playSize * 0.18),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: colorScheme.primary,
                      ),
                    ),
                  )
                else
                  _CirclePlayButton(
                    size: playSize,
                    iconSize: playIconSize,
                    icon: icon,
                    onTap: onPlay,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SongSection extends StatefulWidget {
  const _SongSection({
    required this.title,
    required this.songs,
    required this.onPlay,
    required this.isLiked,
    required this.onLikeTap,
    required this.auth,
    required this.player,
    required this.onViewArtist,
  }) : asSlivers = false;

  final bool asSlivers;

  final String title;
  final List<Song> songs;
  final void Function(Song song, List<Song> queue) onPlay;
  final bool Function(Song song) isLiked;
  final void Function(Song song) onLikeTap;
  final AuthController auth;
  final PlayerController player;
  final void Function(Song song) onViewArtist;

  @override
  State<_SongSection> createState() => _SongSectionState();
}

class _SongSectionState extends State<_SongSection> {
  late final PageController _pageController;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.92);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.songs.isEmpty) {
      if (widget.asSlivers) {
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      }
      return const SizedBox.shrink();
    }

    return AnimatedBuilder(
      animation: widget.auth,
      builder: (context, _) {
        if (widget.asSlivers && isDesktopFormFactor) {
          return _buildDesktopSlivers();
        }
        final section = Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(
            children: [
              _SectionHeader(
                title: widget.title,
                action: _CirclePlayButton(
                  tooltip: '播放',
                  size: 38,
                  iconSize: 22,
                  onTap: () => widget.onPlay(widget.songs.first, widget.songs),
                ),
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final maxWidth = constraints.maxWidth;

                  final int crossAxisCount;
                  final int itemsPerPage;
                  if (maxWidth >= 1050) {
                    crossAxisCount = 3;
                    itemsPerPage = 9;
                  } else if (maxWidth >= 650) {
                    crossAxisCount = 2;
                    itemsPerPage = 6;
                  } else {
                    crossAxisCount = 1;
                    itemsPerPage = 3;
                  }

                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final double rowHeight = math.max(
                    60.0,
                    42.0 * textScale + 12.0,
                  );
                  final rowCount = (itemsPerPage / crossAxisCount).ceil();
                  final pageCount = (widget.songs.length / itemsPerPage).ceil();

                  final effectivePage = _page.clamp(0, pageCount - 1);
                  if (_pageController.hasClients &&
                      _pageController.position.haveDimensions &&
                      (_pageController.page ?? 0) > pageCount - 1) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || !_pageController.hasClients) return;
                      _pageController.jumpToPage(pageCount - 1);
                    });
                  }

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: rowCount * rowHeight,
                        child: HorizontalWheelPageScroll(
                          controller: _pageController,
                          child: PageView.builder(
                            controller: _pageController,
                            padEnds: false,
                            itemCount: pageCount,
                            onPageChanged: (i) => setState(() => _page = i),
                            itemBuilder: (context, pageIndex) {
                              final start = pageIndex * itemsPerPage;
                              final end = (start + itemsPerPage).clamp(
                                0,
                                widget.songs.length,
                              );
                              final pageSongs = widget.songs.sublist(
                                start,
                                end,
                              );

                              return Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (
                                      int col = 0;
                                      col < crossAxisCount;
                                      col++
                                    ) ...[
                                      if (col > 0) const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          children: [
                                            for (
                                              int i = col;
                                              i < pageSongs.length;
                                              i += crossAxisCount
                                            )
                                              HomeSongRow(
                                                song: pageSongs[i],
                                                queue: widget.songs,
                                                onPlay: widget.onPlay,
                                                isLiked: widget.isLiked(
                                                  pageSongs[i],
                                                ),
                                                onLikeTap: () => widget
                                                    .onLikeTap(pageSongs[i]),
                                                auth: widget.auth,
                                                player: widget.player,
                                                onViewArtist: () => widget
                                                    .onViewArtist(pageSongs[i]),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      if (pageCount > 1) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(pageCount, (i) {
                            final active = i == effectivePage;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: active ? 16 : 6,
                              height: 6,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: CqSquircleDecoration(
                                color: active
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.outline
                                          .withValues(alpha: .3),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            );
                          }),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        );

        if (widget.asSlivers) {
          return SliverToBoxAdapter(child: section);
        }
        return section;
      },
    );
  }

  Widget _buildDesktopSlivers() {
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: _SectionHeader(
              title: widget.title,
              action: _CirclePlayButton(
                tooltip: '播放',
                size: 38,
                iconSize: 22,
                onTap: () => widget.onPlay(widget.songs.first, widget.songs),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.crossAxisExtent;
              final int crossAxisCount;
              if (maxWidth >= 1050) {
                crossAxisCount = 3;
              } else if (maxWidth >= 650) {
                crossAxisCount = 2;
              } else {
                crossAxisCount = 1;
              }
              return SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 16,

                  mainAxisExtent: 54,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final song = widget.songs[index];
                  return HomeSongRow(
                    song: song,
                    queue: widget.songs,
                    onPlay: widget.onPlay,
                    isLiked: widget.isLiked(song),
                    onLikeTap: () => widget.onLikeTap(song),
                    auth: widget.auth,
                    player: widget.player,
                    onViewArtist: () => widget.onViewArtist(song),
                  );
                }, childCount: widget.songs.length),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _TopSongRail extends StatelessWidget {
  const _TopSongRail({
    super.key,
    required this.songs,
    required this.onPlay,
    this.onTapTitle,
    this.asSlivers = false,
  });

  final List<Song> songs;
  final ValueChanged<Song> onPlay;
  final VoidCallback? onTapTitle;

  final bool asSlivers;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isCarMode =
        size.width > size.height && ThemeController.instance.carModeEnabled;
    if (isCarMode) {
      final preview = songs.length > 6 ? songs.sublist(0, 6) : songs;
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: _SectionHeader(
                title: '新歌速递',
                action: const SizedBox.shrink(),
                onTap: onTapTitle,
              ),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: preview.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,

                childAspectRatio: 0.72,
              ),
              itemBuilder: (context, index) => _TopSongCard(
                song: preview[index],
                onTap: () => onPlay(preview[index]),
              ),
            ),
          ],
        ),
      );
    }

    if (asSlivers) {
      return SliverLayoutBuilder(
        builder: (context, constraints) {
          if (AdaptiveLayout.isGridWidth(constraints.crossAxisExtent)) {
            return SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 20, 18, 12),
                    child: _SectionHeader(
                      title: '新歌速递',
                      action: const SizedBox.shrink(),
                      onTap: onTapTitle,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 160,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 14,

                          childAspectRatio: 0.72,
                        ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: _TopSongCard(
                          song: songs[index],
                          onTap: () => onPlay(songs[index]),
                        ),
                      ),
                      childCount: songs.length,
                    ),
                  ),
                ),
              ],
            );
          }
          return SliverToBoxAdapter(
            child: AppHorizontalRail<Song>(
              title: '新歌速递',
              items: songs,
              height: 162,
              itemWidth: 110,
              topPadding: 20,
              onTapTitle: onTapTitle,
              itemBuilder: (context, song) =>
                  _TopSongCard(song: song, onTap: () => onPlay(song)),
            ),
          );
        },
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (AdaptiveLayout.isGridWidth(constraints.maxWidth)) {
          return Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: _SectionHeader(
                    title: '新歌速递',
                    action: const SizedBox.shrink(),
                    onTap: onTapTitle,
                  ),
                ),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: songs.length,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 160,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,

                    childAspectRatio: 0.72,
                  ),
                  itemBuilder: (context, index) => MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: _TopSongCard(
                      song: songs[index],
                      onTap: () => onPlay(songs[index]),
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return AppHorizontalRail<Song>(
          title: '新歌速递',
          items: songs,
          height: 162,
          itemWidth: 110,
          topPadding: 20,
          onTapTitle: onTapTitle,
          itemBuilder: (context, song) =>
              _TopSongCard(song: song, onTap: () => onPlay(song)),
        );
      },
    );
  }
}

class _TopSongCard extends StatelessWidget {
  const _TopSongCard({required this.song, required this.onTap});

  final Song song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = isDesktopFormFactor;
    final cardRadius = isDesktop ? 8.0 : 14.0;

    return InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(cardRadius),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final coverWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 110.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CoverPlayOverlay(
                enabled: isDesktop,
                onPlay: onTap,
                borderRadius: cardRadius,
                buttonSize: 32,
                iconSize: 22,
                buttonColor: Colors.black54,
                iconColor: Colors.white,
                cover: Container(
                  decoration: CqSquircleDecoration(
                    borderRadius: BorderRadius.circular(cardRadius),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: .08)
                          : Colors.black.withValues(
                              alpha: isDesktop ? .06 : .08,
                            ),
                      width: 1,
                    ),
                    boxShadow: isDesktop
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? .14 : .06,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: CqClipRRect(
                    borderRadius: BorderRadius.circular(cardRadius),
                    child: Artwork(url: song.coverUrl, size: coverWidth),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              Text(
                song.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RecommendedSongCardRail extends StatelessWidget {
  const _RecommendedSongCardRail({
    super.key,
    required this.cards,
    required this.onTap,
    this.asSlivers = false,
  });

  final List<RecommendedSongCard> cards;
  final ValueChanged<RecommendedSongCard> onTap;
  final bool asSlivers;

  static const _desktopGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 160,
    mainAxisSpacing: 16,
    crossAxisSpacing: 14,
    childAspectRatio: 0.72,
  );

  Widget _sectionHeader() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(18, 6, 18, 8),
      child: _SectionHeader(title: '推荐歌曲', action: SizedBox.shrink()),
    );
  }

  Widget _buildSliver() {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        if (AdaptiveLayout.isGridWidth(constraints.crossAxisExtent)) {
          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(child: _sectionHeader()),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                sliver: SliverGrid(
                  gridDelegate: _desktopGridDelegate,
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _RecommendedSongCardTile(
                      card: cards[index],
                      onTap: () => onTap(cards[index]),
                    ),
                    childCount: cards.length,
                  ),
                ),
              ),
            ],
          );
        }
        return SliverToBoxAdapter(child: _buildRail());
      },
    );
  }

  Widget _buildRail() {
    return AppHorizontalRail<RecommendedSongCard>(
      title: '推荐歌曲',
      items: cards,
      height: 172,
      itemWidth: 120,
      topPadding: 6,
      itemBuilder: (context, card) =>
          _RecommendedSongCardTile(card: card, onTap: () => onTap(card)),
    );
  }

  Widget _buildBoxGrid() {
    final preview = cards.length > 6 ? cards.sublist(0, 6) : cards;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: _SectionHeader(title: '推荐歌曲', action: SizedBox.shrink()),
          ),
          const SizedBox(height: 12),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            itemCount: preview.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 16,
              crossAxisSpacing: 14,
              childAspectRatio: 0.72,
            ),
            itemBuilder: (context, index) => _RecommendedSongCardTile(
              card: preview[index],
              onTap: () => onTap(preview[index]),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) {
      if (asSlivers) {
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      }
      return const SizedBox.shrink();
    }

    if (asSlivers) return _buildSliver();

    return _buildBoxGrid();
  }
}

class _RecommendedSongCardTile extends StatelessWidget {
  const _RecommendedSongCardTile({required this.card, required this.onTap});

  final RecommendedSongCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = isDesktopFormFactor ? 8.0 : 14.0;
    return InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(radius),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final coverWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 120.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CqClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Artwork(url: card.coverUrl, size: coverWidth),
              ),
              const SizedBox(height: 6),

              Text(
                card.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PlaylistRail extends StatelessWidget {
  const _PlaylistRail({
    super.key,
    required this.playlists,
    required this.onTap,
    this.onPlay,
    this.onTapTitle,
    this.asSlivers = false,
  });

  final List<PlaylistSummary> playlists;
  final ValueChanged<PlaylistSummary> onTap;
  final ValueChanged<PlaylistSummary>? onPlay;
  final VoidCallback? onTapTitle;

  final bool asSlivers;

  @override
  Widget build(BuildContext context) {
    if (playlists.isEmpty) {
      if (asSlivers) {
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      }
      return const SizedBox.shrink();
    }

    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;

    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    if (isCarMode) {
      final preview = playlists.length > 6
          ? playlists.sublist(0, 6)
          : playlists;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: _SectionHeader(
                title: '推荐歌单',
                action: const SizedBox.shrink(),
                onTap: onTapTitle,
              ),
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              itemCount: preview.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                mainAxisSpacing: 16,
                crossAxisSpacing: 14,
                childAspectRatio: 0.60,
              ),
              itemBuilder: (context, index) {
                final playlist = preview[index];
                return _PlaylistCard(
                  playlist: playlist,
                  onTap: () => onTap(playlist),
                  onPlay: onPlay == null ? null : () => onPlay!(playlist),
                );
              },
            ),
          ],
        ),
      );
    }

    if (asSlivers) {
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
              child: _SectionHeader(
                title: '推荐歌单',
                action: const SizedBox.shrink(),
                onTap: onTapTitle,
              ),
            ),
          ),
          SliverLayoutBuilder(
            builder: (context, constraints) {
              if (AdaptiveLayout.isGridWidth(constraints.crossAxisExtent)) {
                return SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 160,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.60,
                        ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final playlist = playlists[index];
                      return _PlaylistCard(
                        playlist: playlist,
                        onTap: () => onTap(playlist),
                        onPlay: onPlay == null ? null : () => onPlay!(playlist),
                      );
                    }, childCount: playlists.length),
                  ),
                );
              }
              return SliverToBoxAdapter(
                child: SizedBox(
                  height: 204,
                  child: HorizontalWheelScroll(
                    builder: (context, controller) => ListView.separated(
                      controller: controller,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      scrollDirection: Axis.horizontal,
                      itemCount: playlists.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final playlist = playlists[index];
                        return _PlaylistCard(
                          playlist: playlist,
                          onTap: () => onTap(playlist),
                          onPlay: onPlay == null
                              ? null
                              : () => onPlay!(playlist),
                          width: 128,
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _SectionHeader(
              title: '推荐歌单',
              action: const SizedBox.shrink(),
              onTap: onTapTitle,
            ),
          ),
          const SizedBox(height: 12),

          LayoutBuilder(
            builder: (context, constraints) {
              if (AdaptiveLayout.isGridWidth(constraints.maxWidth)) {
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: playlists.length,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 160,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.60,
                  ),
                  itemBuilder: (context, index) {
                    final playlist = playlists[index];
                    return _PlaylistCard(
                      playlist: playlist,
                      onTap: () => onTap(playlist),
                      onPlay: onPlay == null ? null : () => onPlay!(playlist),
                    );
                  },
                );
              }
              return SizedBox(
                height: 204,
                child: HorizontalWheelScroll(
                  builder: (context, controller) => ListView.separated(
                    controller: controller,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    scrollDirection: Axis.horizontal,
                    itemCount: playlists.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final playlist = playlists[index];
                      return _PlaylistCard(
                        playlist: playlist,
                        onTap: () => onTap(playlist),
                        onPlay: onPlay == null ? null : () => onPlay!(playlist),
                        width: 128,
                      );
                    },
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.action = const SizedBox.shrink(),
    this.onTap,
  });

  final String title;
  final Widget action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget titleWidget = Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w900,
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );

    Widget effectiveAction = action;
    if (onTap != null &&
        (action is SizedBox &&
            ((action as SizedBox).width == null ||
                (action as SizedBox).width == 0))) {
      effectiveAction = Icon(
        Icons.chevron_right_rounded,
        size: 22,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55),
      );
    }

    final content = Row(
      children: [
        Expanded(child: titleWidget),
        effectiveAction,
      ],
    );

    if (onTap != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      );
    }
    return content;
  }
}

class _CirclePlayButton extends StatelessWidget {
  const _CirclePlayButton({
    required this.onTap,
    this.size = 36,
    this.iconSize = 20,
    this.tooltip,
    this.icon = Icons.play_arrow_rounded,
  });

  final VoidCallback onTap;
  final double size;
  final double iconSize;
  final String? tooltip;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final button = Container(
      width: size,
      height: size,
      decoration: CqSquircleDecoration(
        color: colorScheme.primary.withValues(alpha: isDark ? .18 : .12),
        shape: BoxShape.circle,
      ),
      child: (icon == Icons.play_arrow_rounded || icon == Icons.pause_rounded)
          ? CqIcon(
              icon == Icons.pause_rounded ? CqIconKind.pause : CqIconKind.play,
              icon: icon,
              color: colorScheme.primary,
              size: iconSize,
            )
          : Icon(icon, color: colorScheme.primary, size: iconSize),
    );
    final ink = Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        child: button,
      ),
    );
    if (tooltip == null) return ink;
    return Tooltip(message: tooltip!, child: ink);
  }
}

class _PlaylistCard extends StatefulWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.onTap,
    this.onPlay,
    this.width,
  });

  final PlaylistSummary playlist;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final double? width;

  @override
  State<_PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<_PlaylistCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = isDesktopFormFactor;
    final cardRadius = isDesktop ? 8.0 : 14.0;
    final hoverRadius = isDesktop ? 10.0 : cardRadius;
    const desktopInset = 6.0;

    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        final rawWidth = widget.width ?? constraints.maxWidth;
        final baseWidth = rawWidth.isInfinite ? 128.0 : rawWidth;
        final cardWidth = isDesktop
            ? (baseWidth - desktopInset * 2).clamp(0.0, double.infinity)
            : baseWidth;
        final size = cardWidth;

        final coverImage = Container(
          decoration: CqSquircleDecoration(
            borderRadius: BorderRadius.circular(cardRadius),
            border: Border.all(
              color: isDark
                  ? Colors.white.withValues(alpha: .08)
                  : Colors.black.withValues(alpha: isDesktop ? .06 : .08),
              width: 1,
            ),
            boxShadow: isDesktop
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? .14 : .06),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: CqClipRRect(
            borderRadius: BorderRadius.circular(cardRadius),
            child: Artwork(
              url: widget.playlist.coverUrl,
              size: size,
              borderRadius: cardRadius,
            ),
          ),
        );

        final column = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            CoverPlayOverlay(
              enabled: isDesktop && widget.onPlay != null,
              alignment: Alignment.bottomRight,
              borderRadius: cardRadius,
              buttonSize: 36,
              iconSize: 22,
              margin: const EdgeInsets.all(8),
              buttonColor: Theme.of(context).colorScheme.primary,
              iconColor: Theme.of(context).colorScheme.onPrimary,
              onPlay: () => widget.onPlay?.call(),
              tooltip: '播放歌单',
              isHovered: _hovered,
              darkenOnHover: false,
              cover: coverImage,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: Text(
                widget.playlist.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: isDesktop ? 13.5 : 14,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              widget.playlist.subtitle ?? _playCount(widget.playlist.playCount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: isDesktop ? 12 : 12.5,
              ),
            ),
          ],
        );

        if (isDesktop) {
          return Padding(
            padding: const EdgeInsets.all(desktopInset),
            child: column,
          );
        }
        return column;
      },
    );

    final inkCard = InkWell(
      borderRadius: BorderRadius.circular(hoverRadius),
      onTap: widget.onTap,
      mouseCursor: SystemMouseCursors.click,
      child: content,
    );

    final mouseCard = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: isDesktop ? (_) => setState(() => _hovered = true) : null,
      onExit: isDesktop ? (_) => setState(() => _hovered = false) : null,
      child: inkCard,
    );

    if (widget.width != null) {
      return SizedBox(width: widget.width, child: mouseCard);
    }

    return Align(alignment: Alignment.topCenter, child: mouseCard);
  }
}

class _RadioSection extends StatefulWidget {
  const _RadioSection({
    super.key,
    required this.api,
    required this.player,
    required this.cache,
  });

  final MusicApi api;
  final PlayerController player;
  final CacheService cache;

  @override
  State<_RadioSection> createState() => _RadioSectionState();
}

class _RadioSectionState extends SwrSectionState<_RadioSection, _RadioData> {
  static _RadioData? _cachedData;

  String? _loadingStationId;

  @override
  CacheService get cache => widget.cache;

  @override
  _RadioData? get cachedData => _cachedData;

  @override
  set cachedData(_RadioData? value) => _cachedData = value;

  @override
  String get cacheKey => 'cache_radio';

  @override
  Duration get cacheTtl => AppConfig.radioCacheTtl;

  @override
  _RadioData decodeCache(Map<String, dynamic> json) =>
      _RadioData.fromCache(json);

  @override
  Map<String, dynamic> encodeCache(_RadioData data) => data.toCache();

  @override
  bool hasContent(_RadioData data) =>
      data.recommended.isNotEmpty || data.groups.isNotEmpty;

  @override
  Future<_RadioData> fetchData() async {
    final results = await Future.wait([
      widget.api.fmRecommendedStations(),
      widget.api.fmClassGroups(),
    ]);
    final recommended = results[0] as List<FmStation>;
    final groups = results[1] as List<FmClassGroup>;

    final imageIds =
        [
              ...recommended.take(8),
              ...groups.expand((group) => group.stations.take(2)),
            ]
            .where((station) => station.artworkUrl == null)
            .map((station) => station.id)
            .toList();
    final images = await widget.api.fmImages(imageIds);

    FmStation applyImage(FmStation station) {
      final image = images[station.id];
      return image == null ? station : station.mergeImage(image);
    }

    return _RadioData(
      recommended: recommended.map(applyImage).toList(),
      groups: groups
          .map(
            (group) => FmClassGroup(
              id: group.id,
              name: group.name,
              stations: group.stations.map(applyImage).toList(),
            ),
          )
          .toList(),
    );
  }

  Future<void> _playStation(FmStation station) async {
    if (_loadingStationId != null) {
      return;
    }

    setState(() => _loadingStationId = station.id);
    try {
      final songs = await widget.api.fmSongs(station);
      final queue = songs.isEmpty ? station.previewSongs : songs;
      if (!mounted) {
        return;
      }
      if (queue.isEmpty) {
        Toast.info('这个电台暂时没有可播放歌曲');
        return;
      }

      widget.player.playSong(queue.first, queue: List<Song>.of(queue));
    } catch (error) {
      if (!mounted) {
        return;
      }
      Toast.error('电台加载失败：${friendlyServiceErrorMessage(error)}');
    } finally {
      if (mounted) {
        setState(() => _loadingStationId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final isLandscape = screenSize.width > screenSize.height;

    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    final future = sectionFuture;
    if (future == null) {
      return const _RadioSkeleton();
    }
    return FutureBuilder<_RadioData>(
      future: future,
      builder: (context, snapshot) {
        final data = snapshot.data ?? _cachedData;
        if (snapshot.connectionState == ConnectionState.waiting &&
            data == null) {
          return const _RadioSkeleton();
        }
        if (data == null && snapshot.hasError) {
          return _ErrorView(
            message: snapshot.error.toString(),
            onRetry: refresh,
          );
        }
        final radio = data ?? _RadioData.empty;

        if (isCarMode) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RefreshEqualizer(visible: showRefreshEqualizer),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                  child: _RadioSectionTitle(
                    title: '推荐电台',
                    icon: Icons.radio_rounded,
                  ),
                ),
                if (radio.recommended.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: radio.recommended.length >= 2
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: _RadioHeroCard(
                                  station: radio.recommended[0],
                                  loading:
                                      _loadingStationId ==
                                      radio.recommended[0].id,
                                  onTap: () =>
                                      _playStation(radio.recommended[0]),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: _RadioHeroCard(
                                  station: radio.recommended[1],
                                  loading:
                                      _loadingStationId ==
                                      radio.recommended[1].id,
                                  onTap: () =>
                                      _playStation(radio.recommended[1]),
                                ),
                              ),
                            ],
                          )
                        : _RadioHeroCard(
                            station: radio.recommended.first,
                            loading:
                                _loadingStationId == radio.recommended.first.id,
                            onTap: () => _playStation(radio.recommended.first),
                          ),
                  ),
                if (radio.recommended.length > 2) ...[
                  const SizedBox(height: 14),
                  _RadioStationGrid(
                    stations: radio.recommended.skip(2).toList(),
                    loadingStationId: _loadingStationId,
                    onTap: _playStation,
                  ),
                ],
                for (final group in radio.groups) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: _RadioSectionTitle(
                      title: group.name,
                      icon: Icons.radio_rounded,
                      trailingText: '${group.stations.length} 个电台',
                    ),
                  ),
                  const SizedBox(height: 12),
                  _RadioStationGrid(
                    stations: group.stations,
                    loadingStationId: _loadingStationId,
                    onTap: _playStation,
                  ),
                ],
                if (radio.recommended.isEmpty && radio.groups.isEmpty)
                  const _RadioEmpty(),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RefreshEqualizer(visible: showRefreshEqualizer),
              _RadioSectionTitle(title: '推荐电台', icon: Icons.radio_rounded),
              const SizedBox(height: 12),
              if (radio.recommended.isNotEmpty)
                _RadioHeroCard(
                  station: radio.recommended.first,
                  loading: _loadingStationId == radio.recommended.first.id,
                  onTap: () => _playStation(radio.recommended.first),
                ),
              if (radio.recommended.length > 1) ...[
                const SizedBox(height: 14),
                _RadioStationRail(
                  key: ValueKey('radio_rec_rail_$railResetEpoch'),
                  stations: radio.recommended.skip(1).toList(),
                  loadingStationId: _loadingStationId,
                  onTap: _playStation,
                ),
              ],
              for (final group in radio.groups) ...[
                const SizedBox(height: 24),
                _RadioSectionTitle(
                  title: group.name,
                  icon: Icons.radio_rounded,
                  trailingText: '${group.stations.length} 个电台',
                ),
                const SizedBox(height: 12),
                _RadioStationRail(
                  key: ValueKey('radio_group_${group.id}_$railResetEpoch'),
                  stations: group.stations,
                  loadingStationId: _loadingStationId,
                  onTap: _playStation,
                ),
              ],
              if (radio.recommended.isEmpty && radio.groups.isEmpty)
                const _RadioEmpty(),
            ],
          ),
        );
      },
    );
  }
}

class _RadioSectionTitle extends StatelessWidget {
  const _RadioSectionTitle({
    required this.title,
    required this.icon,
    this.trailingText,
  });

  final String title;
  final IconData icon;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    return M3SectionHeader(
      title: title,
      icon: icon,
      trailingText: trailingText,
    );
  }
}

class _RadioHeroCard extends StatelessWidget {
  const _RadioHeroCard({
    required this.station,
    required this.loading,
    required this.onTap,
  });

  final FmStation station;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    final artworkSize = isCarMode ? 84.0 : 72.0;
    final cardPadding = isCarMode
        ? const EdgeInsets.all(14)
        : const EdgeInsets.all(12);
    final gap = isCarMode ? 14.0 : 12.0;
    final titleGap = isCarMode ? 7.0 : 6.0;
    final subtitleGap = isCarMode ? 4.0 : 3.0;
    final tagHPadding = isCarMode ? 9.0 : 7.0;
    final tagVPadding = isCarMode ? 4.5 : 3.0;
    final tagFontSize = isCarMode ? 14.0 : 12.0;
    final titleFontSize = isCarMode ? 18.0 : 15.0;
    final subtitleFontSize = isCarMode ? 14.0 : 12.0;

    return Container(
      decoration: CqSquircleDecoration(
        color: isDark ? Colors.white.withValues(alpha: .06) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .92),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .18 : .06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: loading ? null : onTap,
          mouseCursor: loading
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: cardPadding,
            child: Row(
              children: [
                Container(
                  decoration: CqSquircleDecoration(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: CqClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Artwork(
                      url: station.artworkUrl ?? station.bannerUrl,
                      size: artworkSize,
                      borderRadius: 12,
                      icon: Icons.music_note_rounded,
                    ),
                  ),
                ),
                SizedBox(width: gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: tagHPadding,
                          vertical: tagVPadding,
                        ),
                        decoration: CqSquircleDecoration(
                          color: colorScheme.primary.withValues(
                            alpha: isDark ? .18 : .10,
                          ),
                          borderRadius: BorderRadius.circular(
                            isCarMode ? 8 : 7,
                          ),
                        ),
                        child: Text(
                          '推荐电台',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: tagFontSize,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      SizedBox(height: titleGap),
                      Text(
                        station.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: titleFontSize,
                          height: 1.2,
                        ),
                      ),
                      SizedBox(height: subtitleGap),
                      Text(
                        station.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                          fontSize: subtitleFontSize,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: gap),
                _RadioPlayBadge(loading: loading),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RadioStationRail extends StatelessWidget {
  const _RadioStationRail({
    super.key,
    required this.stations,
    required this.loadingStationId,
    required this.onTap,
  });

  final List<FmStation> stations;
  final String? loadingStationId;
  final ValueChanged<FmStation> onTap;

  @override
  Widget build(BuildContext context) {
    if (stations.isEmpty) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (AdaptiveLayout.isGridWidth(constraints.maxWidth)) {
          return _RadioStationGrid(
            stations: stations,
            loadingStationId: loadingStationId,
            onTap: onTap,
          );
        }

        return SizedBox(
          height: 188,
          child: HorizontalWheelScroll(
            builder: (context, controller) => ListView.separated(
              controller: controller,
              scrollDirection: Axis.horizontal,
              itemCount: stations.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final station = stations[index];
                return _RadioStationCard(
                  station: station,
                  loading: loadingStationId == station.id,
                  onTap: () => onTap(station),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _RadioStationGrid extends StatelessWidget {
  const _RadioStationGrid({
    required this.stations,
    required this.loadingStationId,
    required this.onTap,
  });

  final List<FmStation> stations;
  final String? loadingStationId;
  final ValueChanged<FmStation> onTap;

  @override
  Widget build(BuildContext context) {
    if (stations.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final count = (maxWidth / 170).floor().clamp(2, 7);
        const spacing = 12.0;
        final cellWidth = (maxWidth - spacing * (count - 1)) / count;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          itemCount: stations.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
            childAspectRatio: cellWidth / (cellWidth + 56),
          ),
          itemBuilder: (context, index) {
            final station = stations[index];
            return _RadioStationCard(
              station: station,
              loading: loadingStationId == station.id,
              onTap: () => onTap(station),
              width: null,
            );
          },
        );
      },
    );
  }
}

class _RadioStationCard extends StatelessWidget {
  const _RadioStationCard({
    required this.station,
    required this.loading,
    required this.onTap,
    this.width = 132,
  });

  final FmStation station;
  final bool loading;
  final VoidCallback onTap;

  final double? width;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final card = Container(
      decoration: CqSquircleDecoration(
        color: isDark ? Colors.white.withValues(alpha: .06) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .92),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .18 : .06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: loading ? null : onTap,
          mouseCursor: loading
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final side = constraints.maxWidth.isFinite
                        ? constraints.maxWidth
                        : 116.0;
                    return Stack(
                      children: [
                        Container(
                          decoration: CqSquircleDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .08),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: CqClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.square(
                              dimension: side,
                              child: Artwork(
                                url: station.artworkUrl,
                                size: side,
                                borderRadius: 12,
                                icon: Icons.radio_rounded,
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: _RadioPlayBadge(
                            loading: loading,
                            compact: true,
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    station.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    station.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11.5,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final width = this.width;
    if (width == null) return card;
    return SizedBox(width: width, child: card);
  }
}

class _RadioPlayBadge extends StatelessWidget {
  const _RadioPlayBadge({required this.loading, this.compact = false});

  final bool loading;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenSize = MediaQuery.sizeOf(context);
    final isLandscape = screenSize.width > screenSize.height;
    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    final size = compact ? 30.0 : (isCarMode ? 46.0 : 38.0);
    final iconSize = compact ? 18.0 : (isCarMode ? 26.0 : 22.0);
    return Container(
      width: size,
      height: size,
      decoration: CqSquircleDecoration(
        color: isDark
            ? colorScheme.primary.withValues(alpha: .28)
            : const Color(0xFFE8F2FF),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: isDark ? .20 : .12),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: loading
            ? SizedBox.square(
                dimension: compact ? 14 : 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.0,
                  color: colorScheme.primary,
                ),
              )
            : Icon(
                Icons.play_arrow_rounded,
                color: colorScheme.primary,
                size: iconSize,
              ),
      ),
    );
  }
}

class _RadioSkeleton extends StatelessWidget {
  const _RadioSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SkeletonBox(width: 140, height: 32, radius: 10),
          const SizedBox(height: 12),
          const _SkeletonBox(width: double.infinity, height: 100, radius: 16),
          const SizedBox(height: 22),
          const _SkeletonBox(width: 120, height: 32, radius: 10),
          const SizedBox(height: 12),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                return _SkeletonBox(width: 132, height: 190, radius: 16);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RadioEmpty extends StatelessWidget {
  const _RadioEmpty();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 46, 10, 70),
      child: Center(
        child: Column(
          children: [
            Icon(
              Icons.radio_rounded,
              size: 42,
              color: colorScheme.primary.withValues(alpha: .72),
            ),
            const SizedBox(height: 12),
            Text(
              '暂无电台内容',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
          ],
        ),
      ),
    );
  }
}

// ignore: unused_element
class _RadioUnsupported extends StatelessWidget {
  const _RadioUnsupported();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 54, 28, 166),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.radio_rounded,
            size: 42,
            color: colorScheme.primary.withValues(alpha: .72),
          ),
          const SizedBox(height: 14),
          Text(
            '电台暂不支持',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            '等接口准备好后再接入这个频道。',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 166),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _SkeletonBox(width: 54, height: 26, radius: 8),
                const SizedBox(width: 26),
                const _SkeletonBox(width: 42, height: 26, radius: 8),
                const Spacer(),
                _SkeletonBox.circle(size: 38),
                const SizedBox(width: 12),
                _SkeletonBox.circle(size: 34),
              ],
            ),
            const SizedBox(height: 28),
            const _SkeletonBox(width: double.infinity, height: 44, radius: 9),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final cardSize = ((constraints.maxWidth - 10) / 2).clamp(
                  0.0,
                  double.infinity,
                );
                return Row(
                  children: [
                    _SkeletonBox(width: cardSize, height: cardSize, radius: 12),
                    const SizedBox(width: 10),
                    _SkeletonBox(width: cardSize, height: cardSize, radius: 12),
                  ],
                );
              },
            ),
            const SizedBox(height: 28),
            const _SkeletonBox(width: 128, height: 24, radius: 8),
            const SizedBox(height: 18),
            for (var index = 0; index < 6; index++) ...[
              Row(
                children: [
                  const _SkeletonBox(width: 58, height: 58, radius: 8),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        _SkeletonBox(
                          width: double.infinity,
                          height: 16,
                          radius: 6,
                        ),
                        SizedBox(height: 8),
                        _SkeletonBox(width: 140, height: 14, radius: 6),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
            ],
          ],
        ),
      ),
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({
    required this.width,
    required this.height,
    required this.radius,
  });

  const _SkeletonBox.circle({required double size})
    : width = size,
      height = size,
      radius = size / 2;

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: SizedBox(width: width, height: height),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final friendly = friendlyServiceErrorMessage(message);
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.wifi_off_rounded,
            size: 44,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 14),
          Text('暂时连接不上音乐服务', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            friendly,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

class HomeData {
  const HomeData({
    required this.daily,
    required this.playlists,
    this.topSongs = const [],
    this.recommendedSongCards = const [],
  });

  final DailyRecommend daily;
  final List<PlaylistSummary> playlists;
  final List<Song> topSongs;
  final List<RecommendedSongCard> recommendedSongCards;
}

class _RadioData {
  const _RadioData({required this.recommended, required this.groups});

  static const empty = _RadioData(recommended: [], groups: []);

  final List<FmStation> recommended;
  final List<FmClassGroup> groups;

  Map<String, dynamic> toCache() {
    return {
      'recommended': recommended.map((s) => s.toCache()).toList(),
      'groups': groups.map((g) => g.toCache()).toList(),
    };
  }

  factory _RadioData.fromCache(Map<String, dynamic> json) {
    return _RadioData(
      recommended: (json['recommended'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FmStation.fromCache)
          .where((s) => s.id.isNotEmpty)
          .toList(),
      groups: (json['groups'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FmClassGroup.fromCache)
          .toList(),
    );
  }
}

String _playCount(int? value) {
  if (value == null) {
    return '精选歌单';
  }
  if (value >= 10000) {
    return '${(value / 10000).toStringAsFixed(1)} 万次播放';
  }
  return '$value 次播放';
}

class _CarQuickStatsPills extends StatefulWidget {
  const _CarQuickStatsPills({
    required this.auth,
    required this.player,
    required this.onSwitchToMyTab,
    required this.api,
    this.isSideBySide = false,
  });

  final AuthController auth;
  final PlayerController player;
  final VoidCallback onSwitchToMyTab;
  final MusicApi api;
  final bool isSideBySide;

  @override
  State<_CarQuickStatsPills> createState() => _CarQuickStatsPillsState();
}

class _CarQuickStatsPillsState extends State<_CarQuickStatsPills> {
  int _historyCount = 0;

  @override
  void initState() {
    super.initState();
    _loadHistoryCount();
  }

  Future<void> _loadHistoryCount() async {
    try {
      final count = await widget.player.getPlaybackHistoryCount();
      if (mounted) {
        setState(() {
          _historyCount = count;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.only(top: 20);
    return Padding(
      padding: widget.isSideBySide ? EdgeInsets.zero : padding,
      child: Row(
        children: [
          Expanded(
            child: _PillCard(
              title: '已播歌曲',
              value: '$_historyCount',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlaybackHistoryPage(
                    api: widget.api,
                    auth: widget.auth,
                    player: widget.player,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PillCard(
              title: '收藏歌曲',
              value: '${widget.auth.likedCount}',
              onTap: () {
                if (widget.auth.likedPlaylist != null) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PlaylistDetailPage(
                        api: widget.api,
                        auth: widget.auth,
                        player: widget.player,
                        playlist: widget.auth.likedPlaylist!,
                      ),
                    ),
                  );
                } else {
                  Toast.info('暂无收藏歌单');
                }
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PillCard(
              title: '自建歌单',
              value: '${widget.auth.createdPlaylists.length}',
              onTap: widget.onSwitchToMyTab,
            ),
          ),
        ],
      ),
    );
  }
}

class _PillCard extends StatelessWidget {
  const _PillCard({
    required this.title,
    required this.value,
    required this.onTap,
  });

  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: CqSquircleDecoration(
        color: isDark ? Colors.white.withValues(alpha: .06) : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: .10)
              : Colors.white.withValues(alpha: .92),
          width: 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .18 : .06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                _CirclePlayButton(size: 36, iconSize: 20, onTap: onTap),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        value,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: colorScheme.onSurface,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CoolRadioSection extends StatelessWidget {
  const CoolRadioSection({
    super.key,
    required this.api,
    required this.player,
    required this.cache,
  });

  final MusicApi api;
  final PlayerController player;
  final CacheService cache;

  @override
  Widget build(BuildContext context) {
    return _RadioSection(api: api, player: player, cache: cache);
  }
}
