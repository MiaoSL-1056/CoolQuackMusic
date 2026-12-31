import 'dart:async';

import 'package:flutter/material.dart';

import '../cool/cool_widgets.dart';

import '../../audio_source/bilibili/bilibili_source.dart';
import '../../audio_source/manager/source_manager.dart';
import '../../audio_source/models.dart';
import '../m3/m3_global_search_bar.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, KeyDownEvent;

import '../../controllers/auth_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../../services/identify_service.dart';
import '../../services/music_api.dart';
import '../../services/network_monitor.dart';
import '../../services/search_history_service.dart';
import '../widgets/artwork.dart';
import '../widgets/horizontal_wheel_scroll.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_action_sheets.dart' show toggleLikeWithFeedback;
import '../widgets/toast.dart';
import '../adaptive_layout.dart';
import '../keyboard_focus_guard.dart';
import '../player/song_tap_handler.dart';
import 'artist_detail_page.dart';
import 'identify_page.dart';
import 'playlist_detail_page.dart';
import 'dart:math' as math;
import '../form_factor.dart';
import 'search_song_results.dart';
import '../theme/coolquack_ui.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_backdrop.dart';
import '../widgets/app_background_image.dart';

Route<void> searchPageRoute({required WidgetBuilder builder}) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (context, animation, secondaryAnimation) {
      final page = builder(context);
      if (ThemeController.instance.isCoolQuack) {
        return page;
      }
      if (ThemeController.instance.backgroundEnabled &&
          ThemeController.instance.backgroundImagePath != null) {
        return AppBackgroundImage(child: page);
      }
      return page;
    },
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
      if (ThemeController.instance.isCoolQuack) {
        return AnimatedBuilder(
          animation: Listenable.merge([animation, secondaryAnimation]),
          child: RepaintBoundary(child: child),
          builder: (context, child) {
            final enter = Curves.easeOutCubic.transform(
              animation.value.clamp(0.0, 1.0),
            );

            final transitioning =
                animation.status == AnimationStatus.forward ||
                animation.status == AnimationStatus.reverse ||
                secondaryAnimation.status == AnimationStatus.forward ||
                secondaryAnimation.status == AnimationStatus.reverse;

            return FractionalTranslation(
              translation: Offset(1 - enter, 0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: !transitioning,
                    child: const CoolBackdrop(child: SizedBox.expand()),
                  ),
                  child!,
                ],
              ),
            );
          },
        );
      }
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          if (animation.status == AnimationStatus.reverse) return child!;
          final t = Curves.easeOutCubic.transform(animation.value);
          return FractionalTranslation(
            translation: Offset((1 - t) * .045, 0),
            child: child,
          );
        },
      );
    },
  );
}

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    this.initialQuery,
    this.initialSourceId,
    this.embedded = false,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;

  final String? initialQuery;

  final String? initialSourceId;

  final bool embedded;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

enum _SearchType { song, artist, album, playlist }

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _debounce;
  StreamSubscription<void>? _hotReloadSub;

  List<SearchHotCategory> _hotCategories = const [];
  var _hotLoading = false;
  var _hotFailed = false;
  List<String> _suggestions = const [];
  List<Song> _results = const [];

  int _resultPage = 1;
  bool _hasMoreResults = false;
  bool _loadingMore = false;
  bool _loadMoreFailed = false;
  List<SearchArtistResult> _artistResults = const [];
  List<SearchAlbumResult> _albumResults = const [];
  List<PlaylistSummary> _playlistResults = const [];
  bool _loading = false;
  bool _searched = false;

  String? _searchSourceId;
  String _biliOrder = '';
  String _biliDuration = '';

  List<SourceResultGroup> _externalGroups = const [];

  String? _searchError;

  int _searchSeq = 0;

  String _lastSearchedKeyword = '';

  bool _lastTextWasEmpty = true;

  bool _searchFocused = false;
  _SearchType _searchType = _SearchType.song;

  final _historyService = SearchHistoryService();
  List<String> _searchHistory = const [];
  bool _historyExpanded = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChanged);
    _searchSourceId = widget.initialSourceId;
    final initial = widget.initialQuery?.trim() ?? '';
    if (initial.isNotEmpty) {
      _controller.text = initial;
      _lastTextWasEmpty = false;
    }

    if (!widget.embedded) {
      _focusNode.requestFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.embedded) _focusNode.requestFocus();
      });
    }
    if (ThemeController.instance.showHotSearch) {
      _loadHotKeywords();
    }
    ThemeController.instance.addListener(_handleThemeSettingsChanged);
    _loadSearchHistory();
    _controller.addListener(_onTextChanged);
    _controller.addListener(_trackComposing);

    _hotReloadSub = NetworkMonitor.instance.onConnectivityRestored.listen((_) {
      if (mounted && _hotFailed && ThemeController.instance.showHotSearch) {
        _loadHotKeywords();
      }
    });
    if (initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(initial);
      });
    }
  }

  void _handleFocusChanged() {
    if (!mounted) return;
    final focused = _focusNode.hasFocus;
    if (focused != _searchFocused) {
      setState(() => _searchFocused = focused);
    }
  }

  void _handleThemeSettingsChanged() {
    if (!mounted) return;
    final show = ThemeController.instance.showHotSearch;
    if (show && _hotCategories.isEmpty && !_hotLoading) {
      _loadHotKeywords();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _hotReloadSub?.cancel();
    ThemeController.instance.removeListener(_handleThemeSettingsChanged);
    _focusNode.removeListener(_handleFocusChanged);
    _controller.removeListener(_trackComposing);
    _controller.dispose();
    _focusNode.dispose();
    _results = const [];
    _artistResults = const [];
    _albumResults = const [];
    _playlistResults = const [];
    _suggestions = const [];
    _hotCategories = const [];
    _searchHistory = const [];
    super.dispose();
  }

  Future<void> _loadHotKeywords() async {
    if (!ThemeController.instance.showHotSearch) return;
    setState(() {
      _hotLoading = true;
      _hotFailed = false;
    });
    try {
      final categories = await widget.api.searchHotKeywords();
      if (mounted) {
        setState(() {
          _hotCategories = categories;
          _hotLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _hotLoading = false;
          _hotFailed = true;
        });
      }
    }
  }

  Future<void> _loadSearchHistory() async {
    try {
      final history = await _historyService.getHistory();
      if (mounted) setState(() => _searchHistory = history);
    } catch (error) {
      debugPrint('[search] 搜索历史加载失败（忽略）: $error');
    }
  }

  void _onTextChanged() {
    _debounce?.cancel();
    final text = _controller.text.trim();

    final crossedEmptyBoundary = text.isEmpty != _lastTextWasEmpty;
    _lastTextWasEmpty = text.isEmpty;
    final showingStaleResults =
        _searched && text.isNotEmpty && text != _lastSearchedKeyword;
    if (crossedEmptyBoundary || _searchError != null || showingStaleResults) {
      setState(() {
        _searchError = null;
        if (text.isEmpty) {
          _searchSeq++;
          _loading = false;
          _suggestions = const [];
          _results = const [];
          _artistResults = const [];
          _albumResults = const [];
          _playlistResults = const [];
          _searched = false;
        }
      });
    }
    if (text.isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _fetchSuggestions(text);
    });
  }

  Future<void> _fetchSuggestions(String keywords) async {
    try {
      final suggestions = await widget.api.searchSuggest(keywords);
      if (mounted && _controller.text.trim() == keywords) {
        setState(() => _suggestions = suggestions);
      }
    } catch (error) {
      debugPrint('[search] 联想词请求失败（忽略）: $error');

      if (mounted && _controller.text.trim() == keywords) {
        setState(() => _suggestions = const []);
      }
    }
  }

  Future<void> _loadMoreResults() async {
    final keyword = _lastSearchedKeyword;
    if (keyword.isEmpty || _loadingMore || !_hasMoreResults) return;
    final seq = _searchSeq;
    final page = _resultPage + 1;
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      final next = await widget.api.searchSongs(keyword, page: page);
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        if (next.isEmpty) {
          _hasMoreResults = false;
        } else {
          _results = [..._results, ...next];
          _resultPage += 1;
          _hasMoreResults = next.length >= 20;
        }
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _loadingMore = false;
        _loadMoreFailed = true;
      });
    }
  }

  Future<void> _search(String keywords) async {
    if (keywords.isEmpty) return;

    _focusNode.unfocus();
    _debounce?.cancel();
    final seq = ++_searchSeq;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _loadMoreFailed = false;
      _suggestions = const [];
      _searched = true;
      _lastSearchedKeyword = keywords.trim();
      _searchError = null;
    });
    var searchSucceeded = false;

    final externalId = _searchSourceId;
    if (externalId != null && externalId != SourceId.primary) {
      if (externalId == SourceId.bilibili) {
        final src = SourceManager.instance.registry.byId(SourceId.bilibili);
        if (src is BilibiliSource) {
          src.searchOrder = _biliOrder;
          src.searchDuration = _biliDuration;
        }
      }
      try {
        final groups = await SourceManager.instance.aggregateSearch(
          keywords,
          onlySourceIds: {externalId},
        );
        if (mounted && seq == _searchSeq) {
          setState(() {
            _externalGroups = groups;
            _results = const [];
          });
        }
        searchSucceeded = true;
      } catch (error) {
        if (mounted && seq == _searchSeq) {
          setState(() {
            _externalGroups = const [];
            _searchError = '搜索暂时不可用，请稍后重试';
          });
        }
      } finally {
        if (mounted && seq == _searchSeq) setState(() => _loading = false);
      }
      return;
    }
    try {
      switch (_searchType) {
        case _SearchType.song:
          final songs = await widget.api.searchSongs(keywords);
          if (mounted && seq == _searchSeq) {
            setState(() {
              _results = songs;
              _resultPage = 1;
              _hasMoreResults = songs.length >= 20;
            });
          }
        case _SearchType.artist:
          final artists = await widget.api.searchArtists(keywords);
          if (mounted && seq == _searchSeq) {
            setState(() => _artistResults = artists);
          }
        case _SearchType.album:
          final albums = await widget.api.searchAlbums(keywords);
          if (mounted && seq == _searchSeq) {
            setState(() => _albumResults = albums);
          }
        case _SearchType.playlist:
          final playlists = await widget.api.searchPlaylists(keywords);
          if (mounted && seq == _searchSeq) {
            setState(() => _playlistResults = playlists);
          }
      }

      if (seq != _searchSeq) return;
      searchSucceeded = true;
    } catch (error) {
      debugPrint('[search] 搜索失败: $error');
      if (mounted && seq == _searchSeq) {
        setState(() {
          _results = const [];
          _artistResults = const [];
          _albumResults = const [];
          _playlistResults = const [];
          _searchError = '搜索暂时不可用，请稍后重试';
        });
      }
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _loading = false);
    }

    if (!searchSucceeded || !mounted) return;
    try {
      await _historyService.add(keywords);
      await _loadSearchHistory();
    } catch (error) {
      debugPrint('[search] 搜索历史写入失败（忽略）: $error');
    }
  }

  void _onSubmit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    if (isImeComposingActive(_controller.value)) return;
    _focusNode.unfocus();
    _search(text);
  }

  void _onSubmitFromKeyboard() {
    final current = _controller.text.trim();

    if (_lastComposingText.isNotEmpty && current == _lastComposingText.trim()) {
      _lastComposingText = '';
      return;
    }
    _lastComposingText = '';
    _onSubmit();
  }

  String _lastComposingText = '';

  void _trackComposing() {
    if (isImeComposingActive(_controller.value)) {
      _lastComposingText = _controller.text;
    }
  }

  bool _guardImeEnter() {
    return false;
  }

  void _onKeywordTap(String keyword) {
    _controller.text = keyword;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: keyword.length),
    );
    _search(keyword);
  }

  void _switchSearchType(_SearchType type) {
    if (_searchType == type) return;
    setState(() => _searchType = type);
    final text = _controller.text.trim();
    if (text.isNotEmpty && _searched) {
      _search(text);
    }
  }

  void _playSong(Song song) {
    if (openPlayerIfSameSong(
      context,
      player: widget.player,
      auth: widget.auth,
      song: song,
    )) {
      return;
    }

    if (widget.player.searchPlayReplaceQueue) {
      unawaited(widget.player.playSong(song, queue: List<Song>.of(_results)));
    } else {
      unawaited(
        widget.player.playSongKeepingQueue(song, fallbackQueue: _results),
      );
    }
  }

  void _openIdentify(BuildContext context) {
    if (!IdentifyService.tryConsumeEntry()) return;

    final size = MediaQuery.sizeOf(context);
    final isCarLandscape =
        size.width > size.height && ThemeController.instance.carModeEnabled;
    final inContentArea =
        widget.embedded ||
        isCarLandscape ||
        ThemeController.instance.isCoolQuack;
    Navigator.of(context, rootNavigator: !inContentArea).push(
      MaterialPageRoute<void>(
        fullscreenDialog: !inContentArea,
        builder: (_) => IdentifyPage(
          player: widget.player,
          auth: widget.auth,
          musicApi: widget.api,
        ),
      ),
    );
  }

  void _openArtist(Song song) {
    if (song.source != SongSource.kugou) {
      Toast.info('其他平台歌曲暂不支持查看歌手');
      return;
    }
    final artist = song.artists.firstWhere(
      (a) => a.name.isNotEmpty,
      orElse: () => const ArtistRef(id: '', name: ''),
    );
    if (artist.name.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistDetailPage(
          api: widget.api,
          auth: widget.auth,
          artist: artist,
          player: widget.player,
        ),
      ),
    );
  }

  Widget _buildCarSearchHeader(BuildContext context, ColorScheme colorScheme) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
        ),
        const SizedBox(width: 12),

        Expanded(
          child: M3GlobalSearchBar.input(
            controller: _controller,
            focusNode: _focusNode,
            hintText: '搜索歌曲、歌手、专辑、歌单',
            onSubmitted: (_) => _onSubmitFromKeyboard(),
            onIdentify: IdentifyService.isSupported
                ? () => _openIdentify(context)
                : null,
            padding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height;
    final colorScheme = Theme.of(context).colorScheme;

    final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

    if (isCarMode) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              children: [
                _buildCarSearchHeader(context, colorScheme),
                const SizedBox(height: 16),
                Expanded(
                  child: AnimatedBuilder(
                    animation: widget.auth,
                    builder: (context, _) => _buildBody(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (widget.embedded) {
      final query = _controller.text.trim();
      return Scaffold(
        backgroundColor:
            ThemeController.instance.isCoolQuack ||
                (ThemeController.instance.backgroundEnabled &&
                    ThemeController.instance.backgroundImagePath != null)
            ? Colors.transparent
            : Theme.of(context).scaffoldBackgroundColor,
        body: AdaptiveContentPadding(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: '返回',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    ),
                    Expanded(
                      child: Text(
                        query.isEmpty ? '搜索' : '搜索“$query”',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedBuilder(
                  animation: widget.auth,
                  builder: (context, _) => _buildBody(context),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor:
          ThemeController.instance.isCoolQuack ||
              (ThemeController.instance.backgroundEnabled &&
                  ThemeController.instance.backgroundImagePath != null)
          ? Colors.transparent
          : colorScheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, event) {
                  if (event is KeyDownEvent &&
                      (event.logicalKey == LogicalKeyboardKey.enter ||
                          event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
                    _guardImeEnter();
                  }
                  return KeyEventResult.ignored;
                },

                child: M3GlobalSearchBar.input(
                  controller: _controller,
                  focusNode: _focusNode,
                  hintText: '搜索歌曲、歌手、专辑、歌单',
                  onSubmitted: (_) => _onSubmitFromKeyboard(),

                  onIdentify: IdentifyService.isSupported
                      ? () => _openIdentify(context)
                      : null,
                ),
              ),
            ),

            AnimatedBuilder(
              animation: SourceManager.instance,
              builder: (context, _) {
                final manager = SourceManager.instance;
                final others = manager.adapters
                    .where((a) => a.sourceId != SourceId.primary)
                    .toList(growable: false);
                if (others.isEmpty) return const SizedBox.shrink();
                final enabled = manager.otherSourcesEnabled;

                if (!enabled) return const SizedBox.shrink();
                final current = _searchSourceId ?? SourceId.primary;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _SourceTab(
                                label: '默认',
                                selected: current == SourceId.primary,
                                onTap: () {
                                  setState(() => _searchSourceId = null);
                                  final kw = _controller.text.trim();
                                  if (kw.isNotEmpty) _search(kw);
                                },
                              ),
                              for (final src in others)
                                _SourceTab(
                                  label: src.displayName,
                                  selected: current == src.sourceId,
                                  onTap: () {
                                    setState(
                                      () => _searchSourceId = src.sourceId,
                                    );
                                    final kw = _controller.text.trim();
                                    if (kw.isNotEmpty) _search(kw);
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '音乐源',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Switch(
                        value: enabled,
                        onChanged: (v) async {
                          await manager.setOtherSourcesEnabled(v);
                          if (!v) {
                            setState(() => _searchSourceId = null);
                          }
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
            _SearchTypeBar(current: _searchType, onChanged: _switchSearchType),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: AnimatedBuilder(
                          animation: widget.auth,
                          builder: (context, _) => _buildBody(context),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: MediaQuery.paddingOf(context).bottom + 10,
                        child: MiniPlayerSlot(
                          player: widget.player,
                          auth: widget.auth,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final text = _controller.text.trim();

    return _buildContent(context, text);
  }

  void _applyBiliFilter({String? order, String? duration}) {
    setState(() {
      if (order != null) _biliOrder = order;
      if (duration != null) _biliDuration = duration;
    });
    final kw = _controller.text.trim();
    if (kw.isNotEmpty) _search(kw);
  }

  Widget _buildExternalResults(BuildContext context) {
    final biliBar = _searchSourceId == SourceId.bilibili
        ? _BiliFilterBar(
            order: _biliOrder,
            duration: _biliDuration,
            onOrder: (v) => _applyBiliFilter(order: v),
            onDuration: (v) => _applyBiliFilter(duration: v),
          )
        : null;
    if (_externalGroups.isEmpty) {
      return Column(
        children: [
          if (biliBar != null) biliBar,
          const Expanded(child: Center(child: Text('该源无结果'))),
        ],
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final items = <(String, SongResult)>[];
    for (final g in _externalGroups) {
      for (final item in g.items) {
        items.add((g.sourceName, item));
      }
    }
    if (items.isEmpty) {
      final g = _externalGroups.first;
      return Column(
        children: [
          if (biliBar != null) biliBar,
          Expanded(
            child: Center(
              child: Text(g.failed ? '源不可用' : (g.timedOut ? '未响应' : '该源无结果')),
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        if (biliBar != null) biliBar,
        Expanded(child: _buildExternalResultList(context, scheme, items)),
      ],
    );
  }

  Widget _buildExternalResultList(
    BuildContext context,
    ColorScheme scheme,
    List<(String, SongResult)> items,
  ) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 160),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final (sourceName, item) = items[index];
        return InkWell(
          onTap: () => _playExternal(item),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                CqClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: item.coverUrl == null
                        ? ColoredBox(color: scheme.surfaceContainerHighest)
                        : RetryableNetworkImage(
                            url: item.coverUrl!,

                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: scheme.surfaceContainerHighest,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.isVideo ? item.upName ?? item.artist : item.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _playExternal(SongResult item) async {
    try {
      Toast.info('正在解析播放地址…');
      final resolved = await SourceManager.instance.resolvePlayback(item);
      final song = Song(
        id: item.id,
        title: item.name,
        artist: item.artist,
        hash: 'ext_${item.sourceId}_${item.id}',
        albumName: item.album.isEmpty ? null : item.album,
        coverUrl: item.coverUrl,
        duration: item.duration,
        source: SongSource.kugou,
      );
      SourceManager.instance.registerExternalSong(song.hash, item);
      widget.player.registerExternalUrl(song, resolved.media);
      await widget.player.playSong(song, queue: [song]);
      if (!mounted) return;
      if (resolved.switched) {
        Toast.success('已切换至 ${resolved.sourceId} 源播放');
      }
    } catch (error) {
      if (!mounted) return;
      Toast.error('无法播放：$error');
    }
  }

  Widget _buildContent(BuildContext context, String text) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_searched && text.isNotEmpty && text == _lastSearchedKeyword) {
      if (_searchError != null) {
        return _SearchErrorView(keyword: text, onRetry: () => _search(text));
      }

      if (_searchSourceId != null && _searchSourceId != SourceId.primary) {
        return _buildExternalResults(context);
      }
      switch (_searchType) {
        case _SearchType.song:
          return _results.isEmpty
              ? _EmptyResults(keyword: text)
              : Column(
                  children: [
                    Expanded(
                      child: SearchSongResults(
                        songs: _results,
                        onPlay: _playSong,
                        isLiked: (song) => widget.auth.isLiked(song),
                        onLikeTap: (song) =>
                            toggleLikeWithFeedback(widget.auth, song),
                        auth: widget.auth,
                        player: widget.player,
                        onViewArtist: _openArtist,
                        footer: _hasMoreResults
                            ? Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Center(
                                  child: TextButton.icon(
                                    onPressed: _loadingMore
                                        ? null
                                        : _loadMoreResults,
                                    icon: _loadingMore
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.expand_more),
                                    label: Text(
                                      _loadingMore
                                          ? '加载中…'
                                          : (_loadMoreFailed
                                                ? '加载失败，点击重试'
                                                : '加载更多'),
                                    ),
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ],
                );
        case _SearchType.artist:
          return _artistResults.isEmpty
              ? _EmptyResults(keyword: text)
              : _ArtistResults(
                  artists: _artistResults,
                  api: widget.api,
                  auth: widget.auth,
                  player: widget.player,
                );
        case _SearchType.album:
          return _albumResults.isEmpty
              ? _EmptyResults(keyword: text)
              : _AlbumResults(
                  albums: _albumResults,
                  api: widget.api,
                  auth: widget.auth,
                  player: widget.player,
                );
        case _SearchType.playlist:
          return _playlistResults.isEmpty
              ? _EmptyResults(keyword: text)
              : _PlaylistResults(
                  playlists: _playlistResults,
                  api: widget.api,
                  auth: widget.auth,
                  player: widget.player,
                );
      }
    }

    if (text.isEmpty) {
      final showHotSearch = ThemeController.instance.showHotSearch;
      if (showHotSearch && _hotLoading) {
        return const _HotSearchSkeleton();
      }

      if (showHotSearch && _hotFailed && _hotCategories.isEmpty) {
        return Center(
          child: TextButton.icon(
            onPressed: _loadHotKeywords,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('加载失败，点击重试'),
          ),
        );
      }

      final size = MediaQuery.sizeOf(context);
      final isLandscape = size.width > size.height;

      final isCarMode = isLandscape && ThemeController.instance.carModeEnabled;

      if (isCarMode) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 16),
          children: [
            if (_searchHistory.isNotEmpty) ...[
              Row(
                children: [
                  Text(
                    '搜索历史',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_searchHistory.length > 6) ...[
                    MouseRegion(
                      cursor: isDesktopFormFactor
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(
                          () => _historyExpanded = !_historyExpanded,
                        ),
                        child: Icon(
                          _historyExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  MouseRegion(
                    cursor: isDesktopFormFactor
                        ? SystemMouseCursors.click
                        : MouseCursor.defer,
                    child: GestureDetector(
                      onTap: () async {
                        await _historyService.clear();
                        _loadSearchHistory();
                        if (mounted) {
                          Toast.show('已清空搜索历史', type: ToastType.info);
                        }
                      },
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children:
                    (_historyExpanded ? _searchHistory : _searchHistory.take(6))
                        .map((keyword) {
                          return _HistoryChip(
                            keyword: keyword,
                            onTap: () => _onKeywordTap(keyword),
                            onDelete: () async {
                              await _historyService.remove(keyword);
                              _loadSearchHistory();
                            },
                          );
                        })
                        .toList(),
              ),
              const SizedBox(height: 24),
            ],
            if (showHotSearch && _hotCategories.isNotEmpty) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (
                    var i = 0;
                    i < math.min(3, _hotCategories.length);
                    i++
                  ) ...[
                    Expanded(
                      child: _CarHotSearchColumn(
                        category: _hotCategories[i],
                        onTap: _onKeywordTap,
                      ),
                    ),
                    if (i < math.min(3, _hotCategories.length) - 1)
                      const SizedBox(width: 24),
                  ],
                ],
              ),
            ],
          ],
        );
      }

      final isDark = Theme.of(context).brightness == Brightness.dark;
      final colorScheme = Theme.of(context).colorScheme;
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 10, 24, 160),
        children: [
          if (_searchHistory.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: CqSquircleDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: .06)
                    : Colors.white,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: CqSquircleDecoration(
                          color: colorScheme.primary.withValues(
                            alpha: isDark ? .18 : .10,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.history_rounded,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '搜索历史',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                        ),
                      ),
                      if (_searchHistory.length > 6) ...[
                        MouseRegion(
                          cursor: isDesktopFormFactor
                              ? SystemMouseCursors.click
                              : MouseCursor.defer,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(
                              () => _historyExpanded = !_historyExpanded,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: CqSquircleDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: .08)
                                    : colorScheme.surfaceContainerHighest
                                          .withValues(alpha: .9),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _historyExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      MouseRegion(
                        cursor: isDesktopFormFactor
                            ? SystemMouseCursors.click
                            : MouseCursor.defer,
                        child: GestureDetector(
                          onTap: () async {
                            await _historyService.clear();
                            _loadSearchHistory();
                            if (mounted) {
                              Toast.show('已清空搜索历史', type: ToastType.info);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(6),
                            decoration: CqSquircleDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: .08)
                                  : colorScheme.surfaceContainerHighest
                                        .withValues(alpha: .9),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 16,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children:
                        (_historyExpanded
                                ? _searchHistory
                                : _searchHistory.take(6))
                            .map((keyword) {
                              return _HistoryChip(
                                keyword: keyword,
                                onTap: () => _onKeywordTap(keyword),
                                onDelete: () async {
                                  await _historyService.remove(keyword);
                                  _loadSearchHistory();
                                },
                              );
                            })
                            .toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (!showHotSearch || _hotCategories.isEmpty)
            const SizedBox.shrink()
          else
            Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
              decoration: CqSquircleDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: .06)
                    : Colors.white,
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
              child: _HotSearchPanel(
                categories: _hotCategories,
                onTap: _onKeywordTap,
              ),
            ),
        ],
      );
    }

    return _SuggestionList(
      suggestions: _suggestions,
      keyword: text,
      onTap: _onKeywordTap,
    );
  }
}

class _HotSearchSkeleton extends StatelessWidget {
  const _HotSearchSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 160),
      children: [
        _SkeletonBlock(height: 22, width: 80),
        const SizedBox(height: 14),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: 6,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, _) =>
                const _SkeletonBlock(height: 32, width: 72, radius: 16),
          ),
        ),
        const SizedBox(height: 22),
        for (var i = 0; i < 10; i++) ...[
          Padding(
            padding: EdgeInsets.only(bottom: i < 9 ? 10 : 0),
            child: Row(
              children: [
                const _SkeletonBlock(height: 16, width: 22),
                const SizedBox(width: 14),
                const Expanded(child: _SkeletonBlock(height: 16)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SkeletonBlock extends StatefulWidget {
  const _SkeletonBlock({this.height = 16, this.width, this.radius = 4});

  final double height;
  final double? width;
  final double radius;

  @override
  State<_SkeletonBlock> createState() => _SkeletonBlockState();
}

class _SkeletonBlockState extends State<_SkeletonBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _animation = Tween(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOutSine),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) {
        final alpha = isDark
            ? .06 + _animation.value * .08
            : .08 + _animation.value * .10;
        return Container(
          height: widget.height,
          width: widget.width,
          decoration: CqSquircleDecoration(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: alpha),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        );
      },
    );
  }
}

class _HotSearchPanel extends StatefulWidget {
  const _HotSearchPanel({required this.categories, required this.onTap});

  final List<SearchHotCategory> categories;
  final ValueChanged<String> onTap;

  @override
  State<_HotSearchPanel> createState() => _HotSearchPanelState();
}

class _HotSearchPanelState extends State<_HotSearchPanel> {
  late final PageController _pageController = PageController();
  var _page = 0;

  ScrollController? _tabScrollController;

  final _tabStripKey = GlobalKey();
  var _tabKeys = <GlobalKey>[];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index, int total) {
    final next = index.clamp(0, total - 1);
    if (next == _page) return;
    _pageController.animateToPage(
      next,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _revealActiveTab(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || index != _page) return;
      final controller = _tabScrollController;
      if (controller == null || !controller.hasClients) return;
      if (index < 0 || index >= _tabKeys.length) return;
      final tabBox =
          _tabKeys[index].currentContext?.findRenderObject() as RenderBox?;
      final stripBox =
          _tabStripKey.currentContext?.findRenderObject() as RenderBox?;
      if (tabBox == null || stripBox == null) return;
      final position = controller.position;
      final left = tabBox.localToGlobal(Offset.zero, ancestor: stripBox).dx;
      final right = left + tabBox.size.width;
      const margin = 8.0;
      final width = stripBox.size.width;
      double target;
      if (left < margin) {
        target = position.pixels + left - margin;
      } else if (right > width - margin) {
        target = position.pixels + right - width + margin;
      } else {
        return;
      }
      final clamped = target.clamp(0.0, position.maxScrollExtent);
      if ((clamped - position.pixels).abs() < 0.5) return;
      controller.animateTo(
        clamped,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.categories;
    if (categories.isEmpty) return const SizedBox.shrink();
    final page = _page.clamp(0, categories.length - 1);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_tabKeys.length != categories.length) {
      _tabKeys = List.generate(categories.length, (_) => GlobalKey());
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: CqSquircleDecoration(
                color: colorScheme.primary.withValues(
                  alpha: isDark ? .18 : .10,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.local_fire_department_rounded,
                size: 16,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '热搜',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w900,
                fontSize: 16,
              ),
            ),
            const Spacer(),

            Text(
              '${page + 1} / ${categories.length}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 6),
            _HotPageArrow(
              icon: Icons.chevron_left_rounded,
              enabled: page > 0,
              onTap: () => _goToPage(page - 1, categories.length),
            ),
            const SizedBox(width: 4),
            _HotPageArrow(
              icon: Icons.chevron_right_rounded,
              enabled: page < categories.length - 1,
              onTap: () => _goToPage(page + 1, categories.length),
            ),
          ],
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(4),
          decoration: CqSquircleDecoration(
            color: isDark
                ? Colors.white.withValues(alpha: .06)
                : colorScheme.surfaceContainerHighest.withValues(alpha: .55),
            borderRadius: BorderRadius.circular(14),
          ),
          child: SizedBox(
            key: _tabStripKey,
            height: 34,
            child: HorizontalWheelScroll(
              builder: (context, controller) {
                _tabScrollController = controller;
                return SingleChildScrollView(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < categories.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        KeyedSubtree(
                          key: _tabKeys[i],
                          child: _CategoryTab(
                            label: categories[i].name,
                            active: i == page,
                            onTap: () => _goToPage(i, categories.length),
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
        const SizedBox(height: 12),

        SizedBox(
          height: 360,
          child: HorizontalWheelPageScroll(
            controller: _pageController,
            child: PageView.builder(
              controller: _pageController,
              onPageChanged: (i) {
                setState(() => _page = i);

                _revealActiveTab(i);
              },
              itemCount: categories.length,
              itemBuilder: (context, index) {
                return _CategoryKeywordList(
                  keywords: categories[index].keywords,
                  onTap: widget.onTap,
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _HotPageArrow extends StatelessWidget {
  const _HotPageArrow({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        mouseCursor: enabled
            ? (isDesktopFormFactor ? SystemMouseCursors.click : null)
            : SystemMouseCursors.basic,
        borderRadius: BorderRadius.circular(9),
        onTap: enabled ? onTap : null,
        child: Container(
          width: 28,
          height: 28,
          decoration: CqSquircleDecoration(
            color: enabled
                ? colorScheme.primary.withValues(alpha: isDark ? .18 : .10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            icon,
            size: 18,
            color: enabled
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant.withValues(alpha: .35),
          ),
        ),
      ),
    );
  }
}

class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: CqSquircleDecoration(
        color: active
            ? (isDark
                  ? colorScheme.primary.withValues(alpha: .20)
                  : Colors.white)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: active && !isDark
            ? Border.all(
                color: colorScheme.primary.withValues(alpha: .18),
                width: 1,
              )
            : null,
        boxShadow: active && !isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .06),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: InkWell(
        mouseCursor: isDesktopFormFactor ? SystemMouseCursors.click : null,
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: active
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _CategoryKeywordList extends StatelessWidget {
  const _CategoryKeywordList({required this.keywords, required this.onTap});

  final List<SearchHotKeyword> keywords;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: keywords.length,
      itemBuilder: (context, index) {
        final item = keywords[index];
        final rank = index + 1;
        return InkWell(
          mouseCursor: isDesktopFormFactor ? SystemMouseCursors.click : null,
          onTap: () => onTap(item.keyword),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    '$rank',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: _rankWeight(rank),
                      color: _rankColor(rank, colorScheme),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.keyword,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (rank <= 3 && item.reason != null && item.reason!.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: CqSquircleDecoration(
                      color: _rankColor(
                        rank,
                        colorScheme,
                      ).withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '热',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: _rankColor(rank, colorScheme),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  FontWeight _rankWeight(int rank) {
    return rank <= 3 ? FontWeight.w900 : FontWeight.w600;
  }

  Color _rankColor(int rank, ColorScheme colorScheme) {
    return switch (rank) {
      1 => const Color(0xFFFF2D55),
      2 => const Color(0xFFFF6B35),
      3 => const Color(0xFFFFB020),
      _ => colorScheme.onSurfaceVariant,
    };
  }
}

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({
    required this.suggestions,
    required this.keyword,
    required this.onTap,
  });

  final List<String> suggestions;
  final String keyword;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark
        ? Colors.white.withValues(alpha: .06)
        : Colors.white;
    final query = keyword.trim();

    final items = <String>[];
    final seen = <String>{query};
    for (final suggestion in suggestions) {
      final trimmed = suggestion.trim();
      if (trimmed.isEmpty || !seen.add(trimmed)) continue;
      items.add(suggestion);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Container(
        decoration: CqSquircleDecoration(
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
          color: cardColor,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 6),
            shrinkWrap: true,
            itemCount: items.length + 1,
            separatorBuilder: (_, _) => Divider(
              height: 1,
              indent: 52,
              color: colorScheme.outlineVariant.withValues(alpha: .35),
            ),
            itemBuilder: (context, index) {
              if (index == 0) {
                return ListTile(
                  mouseCursor: isDesktopFormFactor
                      ? SystemMouseCursors.click
                      : null,
                  dense: true,
                  leading: Container(
                    width: 32,
                    height: 32,
                    decoration: CqSquircleDecoration(
                      color: colorScheme.primary.withValues(
                        alpha: isDark ? .18 : .10,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ThemeController.instance.isCoolQuack
                        ? CqSearchGlyph(
                            size: 16,
                            color: colorScheme.primary,
                          )
                        : CqIcon(
                            CqIconKind.search,
                            icon: Icons.search_rounded,
                            size: 16,
                            color: colorScheme.primary,
                          ),
                  ),
                  title: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: '搜索 '),
                        TextSpan(
                          text: query,
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  onTap: query.isEmpty ? null : () => onTap(query),
                );
              }
              final suggestion = items[index - 1];
              return ListTile(
                mouseCursor: isDesktopFormFactor
                    ? SystemMouseCursors.click
                    : null,
                dense: true,
                leading: Container(
                  width: 32,
                  height: 32,
                  decoration: CqSquircleDecoration(
                    color: colorScheme.primary.withValues(
                      alpha: isDark ? .18 : .10,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ThemeController.instance.isCoolQuack
                      ? CqSearchGlyph(size: 16, color: colorScheme.primary)
                      : CqIcon(
                          CqIconKind.search,
                          icon: Icons.search_rounded,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                ),
                title: _highlighted(context, suggestion, query),
                onTap: () => onTap(suggestion),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _highlighted(BuildContext context, String text, String query) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 14);
    if (query.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final spans = <TextSpan>[];
    var start = 0;
    while (start < text.length) {
      final hit = lowerText.indexOf(lowerQuery, start);
      if (hit < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }

      final end = hit + query.length;
      if (hit < start || end > text.length) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (hit > start) {
        spans.add(TextSpan(text: text.substring(start, hit)));
      }
      spans.add(
        TextSpan(
          text: text.substring(hit, end),
          style: TextStyle(
            color: colorScheme.primary,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
      start = end;
    }
    if (spans.isEmpty) spans.add(TextSpan(text: text));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults({required this.keyword});

  final String keyword;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 60, 28, 160),
      child: Column(
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 48,
            color: colorScheme.primary.withValues(alpha: .64),
          ),
          const SizedBox(height: 14),
          Text(
            '没有找到「$keyword」相关内容',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '换个关键词试试',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchErrorView extends StatelessWidget {
  const _SearchErrorView({required this.keyword, required this.onRetry});

  final String keyword;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 60, 28, 160),
      child: Column(
        children: [
          Icon(
            Icons.wifi_off_rounded,
            size: 48,
            color: colorScheme.primary.withValues(alpha: .64),
          ),
          const SizedBox(height: 14),
          Text(
            '「$keyword」搜索失败',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            '网络开小差了，请检查网络后重试',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('重试'),
          ),
        ],
      ),
    );
  }
}

class _HistoryChip extends StatelessWidget {
  const _HistoryChip({
    required this.keyword,
    required this.onTap,
    required this.onDelete,
  });

  final String keyword;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: CqSquircleDecoration(
        color: isDark ? Colors.white.withValues(alpha: .08) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: .10)
              : colorScheme.outlineVariant.withValues(alpha: .45),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .14 : .05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          mouseCursor: isDesktopFormFactor ? SystemMouseCursors.click : null,
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(
              left: 12,
              top: 6,
              bottom: 6,
              right: 4,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  keyword,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 6),
                MouseRegion(
                  cursor: isDesktopFormFactor
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  child: GestureDetector(
                    onTap: onDelete,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: CqSquircleDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: .10)
                            : colorScheme.surfaceContainerHighest.withValues(
                                alpha: .9,
                              ),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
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

class _CarHotSearchColumn extends StatelessWidget {
  const _CarHotSearchColumn({required this.category, required this.onTap});

  final SearchHotCategory category;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          category.name,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w900,
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: math.min(6, category.keywords.length),
          itemBuilder: (context, index) {
            final item = category.keywords[index];
            final rank = index + 1;
            return InkWell(
              onTap: () => onTap(item.keyword),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '$rank',
                        style: TextStyle(
                          fontWeight: rank <= 3
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: rank <= 3
                              ? Colors.redAccent
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        item.keyword,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SourceTab extends StatelessWidget {
  const _SourceTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 24,
              height: 6,
              decoration: CqSquircleDecoration(
                color: selected
                    ? scheme.outline
                    : scheme.outlineVariant.withValues(alpha: .35),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchTypeBar extends StatelessWidget {
  const _SearchTypeBar({required this.current, required this.onChanged});

  final _SearchType current;
  final ValueChanged<_SearchType> onChanged;

  static const Map<_SearchType, (String, IconData)> _meta = {
    _SearchType.song: ('歌曲', Icons.music_note),
    _SearchType.artist: ('歌手', Icons.person_outline),
    _SearchType.album: ('专辑', Icons.album_outlined),
    _SearchType.playlist: ('歌单', Icons.queue_music),
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<_SearchType>(
            showSelectedIcon: false,
            segments: [
              for (final t in _SearchType.values)
                ButtonSegment<_SearchType>(
                  value: t,
                  icon: Icon(_meta[t]!.$2, size: 18),
                  label: Text(_meta[t]!.$1),
                ),
            ],
            selected: {current},
            onSelectionChanged: (values) => onChanged(values.first),
          ),
        ),
      ),
    );
  }
}

class _ArtistResults extends StatelessWidget {
  const _ArtistResults({
    required this.artists,
    required this.api,
    required this.auth,
    required this.player,
  });

  final List<SearchArtistResult> artists;
  final MusicApi api;
  final AuthController auth;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: artists.length,
      itemBuilder: (context, index) {
        final artist = artists[index];
        return MouseRegion(
          cursor: isDesktopFormFactor
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ArtistDetailPage(
                    api: api,
                    auth: auth,
                    artist: ArtistRef(id: artist.id, name: artist.name),
                    player: player,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Artwork(
                    url: artist.avatarUrl,
                    size: 52,
                    borderRadius: 26,
                    icon: Icons.person_rounded,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        if (artist.songCount > 0) ...[
                          const SizedBox(height: 2),
                          Text(
                            '${artist.songCount} 首歌曲',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AlbumResults extends StatelessWidget {
  const _AlbumResults({
    required this.albums,
    required this.api,
    required this.auth,
    required this.player,
  });

  final List<SearchAlbumResult> albums;
  final MusicApi api;
  final AuthController auth;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        return MouseRegion(
          cursor: isDesktopFormFactor
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              final playlist = PlaylistSummary(
                id: album.albumId,
                title: album.albumName,
                subtitle: album.artistName,
                coverUrl: album.coverUrl,

                sourceListId: album.albumId,
              );
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlaylistDetailPage(
                    api: api,
                    auth: auth,
                    player: player,
                    playlist: playlist,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Artwork(url: album.coverUrl, size: 52, borderRadius: 8),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.albumName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (album.artistName.isNotEmpty) album.artistName,
                            if (album.songCount > 0) '${album.songCount} 首',
                          ].join('  '),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PlaylistResults extends StatelessWidget {
  const _PlaylistResults({
    required this.playlists,
    required this.api,
    required this.auth,
    required this.player,
  });

  final List<PlaylistSummary> playlists;
  final MusicApi api;
  final AuthController auth;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: playlists.length,
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        final subtitle = [
          if (playlist.subtitle?.isNotEmpty == true) playlist.subtitle!,
          if ((playlist.songCount ?? 0) > 0) '${playlist.songCount} 首',
        ].join('  ');
        return MouseRegion(
          cursor: isDesktopFormFactor
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PlaylistDetailPage(
                    api: api,
                    auth: auth,
                    player: player,
                    playlist: playlist,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Artwork(url: playlist.coverUrl, size: 52, borderRadius: 8),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BiliFilterBar extends StatelessWidget {
  const _BiliFilterBar({
    required this.order,
    required this.duration,
    required this.onOrder,
    required this.onDuration,
  });

  final String order;
  final String duration;
  final ValueChanged<String> onOrder;
  final ValueChanged<String> onDuration;

  static const _orders = <String, String>{
    '': '综合排序',
    'click': '最多播放',
    'pubdate': '最新发布',
    'dm': '最多弹幕',
    'stow': '最多收藏',
  };
  static const _durations = <String, String>{
    '': '全部时长',
    '1': '10 分钟以下',
    '2': '10-30 分钟',
    '3': '30-60 分钟',
    '4': '60 分钟以上',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          Expanded(child: _menu(context, _orders, order, onOrder)),
          const SizedBox(width: 8),
          Expanded(child: _menu(context, _durations, duration, onDuration)),
        ],
      ),
    );
  }

  Widget _menu(
    BuildContext context,
    Map<String, String> options,
    String value,
    ValueChanged<String> onChanged,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final label = options[value] ?? options.values.first;
    return Builder(
      builder: (ctx) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          minimumSize: const Size.fromHeight(40),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          side: BorderSide(color: scheme.outlineVariant, width: 2),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        onPressed: () async {
          final box = ctx.findRenderObject() as RenderBox;
          final overlay =
              Overlay.of(ctx).context.findRenderObject() as RenderBox;
          final rect = Rect.fromPoints(
            box.localToGlobal(Offset.zero, ancestor: overlay),
            box.localToGlobal(
              box.size.bottomRight(Offset.zero),
              ancestor: overlay,
            ),
          );
          final picked = await showMenu<String>(
            context: ctx,
            position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            items: [
              for (final e in options.entries)
                PopupMenuItem<String>(
                  value: e.key,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: CqSquircleDecoration(
                      color: e.key == value
                          ? scheme.primary.withValues(alpha: .16)
                          : null,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(e.value),
                  ),
                ),
            ],
          );
          if (picked != null) onChanged(picked);
        },
        child: Row(
          children: [
            Expanded(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Icon(Icons.expand_more, size: 20),
          ],
        ),
      ),
    );
  }
}
