import 'dart:async';

import 'package:flutter/material.dart';

import '../m3/m3_global_search_bar.dart';
import 'package:flutter/services.dart';

import '../../config/app_config.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../controllers/player_controller.dart';
import '../../core/pinyin_utils.dart';
import '../../models/music_models.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_song_row.dart';
import '../widgets/app_section.dart';
import '../widgets/artwork.dart';
import '../widgets/desktop_song_table_row.dart';
import '../widgets/expandable_intro.dart';
import '../widgets/import_playlist_sheet.dart';
import '../widgets/locate_current_song_button.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/toast.dart';
import '../adaptive_layout.dart';
import '../design_tokens.dart';
import '../form_factor.dart';
import '../player/song_tap_handler.dart';
import 'artist_detail_page.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';
import '../cool/cool_widgets.dart';

const _fullSongsCacheSuffix = '_full';

String formatPlaybackError(String message) {
  final prefix = RegExp(
    r'^(Exception|Bad state|ApiException(?:\([^)]*\))?'
    r'|DioException(?: \[[^\]]*\])?):\s*',
  );
  var cleaned = message.trim();
  for (var i = 0; i < 3; i++) {
    final next = cleaned.replaceFirst(prefix, '').trim();
    if (next == cleaned) break;
    cleaned = next;
  }

  return cleaned.isEmpty ? '播放失败，请稍后重试' : cleaned;
}

class PlaylistDetailPage extends StatefulWidget {
  const PlaylistDetailPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.playlist,
    this.initialSongs,
    this.readOnly = false,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final PlaylistSummary playlist;

  final List<Song>? initialSongs;

  final bool readOnly;

  @override
  State<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends State<PlaylistDetailPage> {
  static const _pageSize = 50;

  static const _heroExpandedHeightMobile = 412.0;
  static const _heroExpandedHeightDesktop = 236.0;
  static const _stickyHeaderHeight = 68.0;

  static const _miniPlayerExtent = MiniPlayer.podSize;

  double get _heroExpandedHeight => isDesktopFormFactor
      ? _heroExpandedHeightDesktop
      : _heroExpandedHeightMobile;

  final _scrollController = ScrollController();
  final _searchController = TextEditingController();

  final _songs = <Song>[];

  final _orderedSongs = <Song>[];
  final _cache = CacheService();

  PlaylistSummary? _info;

  ArtistAlbum? _albumDetail;
  var _nextPage = 1;
  var _hasMore = true;
  var _isInitialLoading = true;
  var _isLoadingMore = false;
  String? _errorMessage;
  String? _loadMoreError;
  bool _isMutating = false;
  bool _isSearching = false;
  bool _isLoadingAllSongs = false;

  int _unavailableSongCount = 0;

  bool _isExpandingQueue = false;

  bool _isStartingPlayback = false;
  bool _allSongsLoaded = false;

  int _loadGeneration = 0;
  bool _disposed = false;

  static const int _cacheChunkSize = 500;
  bool _isSelecting = false;
  bool _selectAllMode = false;
  final Set<String> _selectedKeys = {};
  final Set<String> _excludedKeys = {};
  String _searchQuery = '';
  _SongSortMode _sortMode = _SongSortMode.defaultOrder;
  String? _focusedSongKey;

  bool _showUnavailableSongs = false;

  int _filteredVersion = 0;
  List<Song>? _filteredCache;
  int? _filteredCacheVersion;
  String? _filteredCacheQuery;
  _SongSortMode? _filteredCacheSort;
  List<Song>? _visibleCache;
  int? _visibleCacheVersion;
  String? _visibleCacheQuery;
  _SongSortMode? _visibleCacheSort;
  bool? _visibleCacheIncludeUnavailable;

  bool get _showDesktopTableHeader =>
      isDesktopFormFactor && _visibleSongs.isNotEmpty;

  double get _stickyHeaderDelegateHeight => _showDesktopTableHeader
      ? _stickyHeaderHeight + 36.0
      : _stickyHeaderHeight;

  List<PlaylistSummary> _similarPlaylists = const [];

  bool _isBatchDownloading = false;

  bool _isLocating = false;
  int? _locateTargetIndex;
  final GlobalKey _locateRowKey = GlobalKey();

  String get _sortModeLabel {
    return switch (_sortMode) {
      _SongSortMode.defaultOrder => '默认排序',
      _SongSortMode.byTitle => '按歌名',
      _SongSortMode.byArtist => '按歌手',
      _SongSortMode.byAlbum => '按专辑',
    };
  }

  Future<void> _showSortSheet(BuildContext context) async {
    final selected = await showCoolBottomSheet<_SongSortMode>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        final options = [
          (_SongSortMode.defaultOrder, '默认排序'),
          (_SongSortMode.byTitle, '按歌名'),
          (_SongSortMode.byArtist, '按歌手'),
          (_SongSortMode.byAlbum, '按专辑'),
        ];
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '排序方式',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 12),
                Material(
                  color: colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < options.length; i++) ...[
                        _SortOptionTile(
                          label: options[i].$2,
                          selected: _sortMode == options[i].$1,
                          onTap: () =>
                              Navigator.of(sheetContext).pop(options[i].$1),
                        ),
                        if (i < options.length - 1)
                          Divider(
                            height: 1,
                            indent: 16,
                            color: colorScheme.outlineVariant.withValues(
                              alpha: .3,
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (selected != null && selected != _sortMode) {
      setState(() => _sortMode = selected);
    }
  }

  bool get _isStaticCollection => widget.initialSongs?.isNotEmpty == true;

  bool get _isAlbum => !_isStaticCollection && widget.playlist.isCollectedAlbum;
  bool get _isDailyRecommend => widget.playlist.id == 'daily_recommend';

  @override
  void initState() {
    super.initState();
    _showUnavailableSongs = widget.player.showUnavailableSongs;
    _scrollController.addListener(_maybeLoadMore);
    widget.player.addListener(_onPlayerChanged);
    if (widget.playlist.isLikedPlaylist) {
      widget.auth.addListener(_onLikedChanged);
    }
    _loadInitial();
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    final show = widget.player.showUnavailableSongs;
    if (show == _showUnavailableSongs) return;
    setState(() => _showUnavailableSongs = show);

    if (show) {
      unawaited(_ensureShieldedMeta());
    }
  }

  Future<void> _ensureShieldedMeta() async {
    if (_isStaticCollection || _isDailyRecommend) return;
    final needsMeta = _orderedSongs.any(
      (song) =>
          song.hash.isEmpty && (song.title == '未知歌曲' || song.artist == '未知艺人'),
    );
    if (!needsMeta) return;
    try {
      final meta = await widget.api.playlistUnavailableMeta(
        widget.playlist.id,
        listId: widget.playlist.listId,
      );
      if (!mounted || meta.isEmpty) return;
      setState(() {
        for (var i = 0; i < _orderedSongs.length; i++) {
          final song = _orderedSongs[i];
          if (song.hash.isEmpty) {
            final enriched = meta[song.id];
            if (enriched != null) _orderedSongs[i] = enriched;
          }
        }
      });
    } catch (_) {}
  }

  @override
  void setState(VoidCallback fn) {
    _filteredVersion++;
    super.setState(fn);
  }

  @override
  void dispose() {
    _disposed = true;

    _loadGeneration++;
    if (widget.playlist.isLikedPlaylist) {
      widget.auth.removeListener(_onLikedChanged);
    }
    widget.player.removeListener(_onPlayerChanged);
    _scrollController
      ..removeListener(_maybeLoadMore)
      ..dispose();
    _searchController.dispose();
    _songs.clear();
    _orderedSongs.clear();
    _info = null;
    super.dispose();
  }

  void _onLikedChanged() {
    if (!mounted) return;
    final before = _songs.length;
    final removedKeys = <String>{
      for (final song in _songs)
        if (!widget.auth.isLiked(song)) _entryKey(song),
    };
    _songs.removeWhere((song) => removedKeys.contains(_entryKey(song)));
    _orderedSongs.removeWhere((song) => removedKeys.contains(_entryKey(song)));
    if (_songs.length != before) {
      setState(() {});
    }
  }

  String _entryKey(Song song) => song.id.isNotEmpty
      ? 'f:${song.id}'
      : song.hash.isNotEmpty
      ? 'h:${song.hash}'
      : 'u:${song.title}|${song.artist}';

  bool _orderedEquals(List<Song> a, List<Song> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (_entryKey(a[i]) != _entryKey(b[i]) ||
          a[i].title != b[i].title ||
          a[i].artist != b[i].artist) {
        return false;
      }
    }
    return true;
  }

  void _resetSongsFrom(Iterable<Song> ordered) {
    _songs.clear();
    _orderedSongs.clear();
    final seen = <String>{};
    for (final song in ordered) {
      if (!seen.add(_entryKey(song))) continue;
      _orderedSongs.add(song);
      if (song.hash.isNotEmpty) _songs.add(song);
    }
  }

  void _appendSongsFrom(Iterable<Song> ordered) {
    final seen = _orderedSongs.map(_entryKey).toSet();
    for (final song in ordered) {
      if (!seen.add(_entryKey(song))) continue;
      _orderedSongs.add(song);
      if (song.hash.isNotEmpty) _songs.add(song);
    }
  }

  void _mergeSongsFrom(Iterable<Song> incoming) {
    final indexByIdentity = <String, int>{};
    for (var i = 0; i < _orderedSongs.length; i++) {
      indexByIdentity[_entryKey(_orderedSongs[i])] = i;
    }
    for (final song in incoming) {
      final key = _entryKey(song);
      final index = indexByIdentity[key];
      if (index != null) {
        _orderedSongs[index] = song;
      } else {
        indexByIdentity[key] = _orderedSongs.length;
        _orderedSongs.add(song);
      }
    }
    _songs
      ..clear()
      ..addAll(_orderedSongs.where((song) => song.hash.isNotEmpty));
  }

  List<Song> _computeDisplayList(List<Song> source) {
    List<Song> list;
    if (_searchQuery.isEmpty) {
      list = List<Song>.of(source);
    } else {
      final q = _searchQuery.toLowerCase();
      list = source.where((song) {
        return song.title.toLowerCase().contains(q) ||
            song.artist.toLowerCase().contains(q) ||
            (song.albumName?.toLowerCase().contains(q) ?? false);
      }).toList();
    }

    switch (_sortMode) {
      case _SongSortMode.byTitle:
        list.sort((a, b) => PinyinUtils.comparePinyin(a.title, b.title));
        break;
      case _SongSortMode.byArtist:
        list.sort((a, b) => PinyinUtils.comparePinyin(a.artist, b.artist));
        break;
      case _SongSortMode.byAlbum:
        list.sort(
          (a, b) =>
              PinyinUtils.comparePinyin(a.albumName ?? '', b.albumName ?? ''),
        );
        break;
      case _SongSortMode.defaultOrder:
        break;
    }
    return list;
  }

  List<Song> get _filteredSongs {
    final cached = _filteredCache;
    if (cached != null &&
        _filteredCacheVersion == _filteredVersion &&
        _filteredCacheQuery == _searchQuery &&
        _filteredCacheSort == _sortMode) {
      return cached;
    }
    final list = _computeDisplayList(_songs);
    _filteredCache = list;
    _filteredCacheVersion = _filteredVersion;
    _filteredCacheQuery = _searchQuery;
    _filteredCacheSort = _sortMode;
    return list;
  }

  List<Song> get _visibleSongs {
    final includeUnavailable = _showUnavailableSongs;
    if (!includeUnavailable) return _filteredSongs;
    final cached = _visibleCache;
    if (cached != null &&
        _visibleCacheVersion == _filteredVersion &&
        _visibleCacheQuery == _searchQuery &&
        _visibleCacheSort == _sortMode &&
        _visibleCacheIncludeUnavailable == includeUnavailable) {
      return cached;
    }
    final list = _computeDisplayList(_orderedSongs);
    _visibleCache = list;
    _visibleCacheVersion = _filteredVersion;
    _visibleCacheQuery = _searchQuery;
    _visibleCacheSort = _sortMode;
    _visibleCacheIncludeUnavailable = includeUnavailable;
    return list;
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchQuery = '';
        _searchController.clear();
      }
    });
    if (_isSearching && !_allSongsLoaded) {
      _loadAllSongs();
    }
  }

  void _releaseAllSongsFlags(int gen, {bool silent = false}) {
    if (gen != _loadGeneration) return;
    _isExpandingQueue = false;
    _isLoadingAllSongs = false;
    if (!silent && mounted) setState(() {});
  }

  Future<void> _loadAllSongs({bool silent = false}) async {
    if (_isStaticCollection ||
        _isLoadingAllSongs ||
        _isExpandingQueue ||
        _allSongsLoaded) {
      return;
    }
    if (_disposed) return;
    final gen = _loadGeneration;
    if (silent) {
      _isExpandingQueue = true;
    } else {
      setState(() => _isLoadingAllSongs = true);
    }
    try {
      final id = _isAlbum
          ? (widget.playlist.albumId ?? widget.playlist.id)
          : widget.playlist.id;

      final fullCacheKey = _isAlbum
          ? 'cache_album_${widget.playlist.albumId ?? widget.playlist.id}$_fullSongsCacheSuffix'
          : 'cache_playlist_${widget.playlist.id}$_fullSongsCacheSuffix';

      CacheResult<Map<String, dynamic>>? fullCached;
      try {
        fullCached = await _cache.read<Map<String, dynamic>>(
          fullCacheKey,
          decode: (json) => json,
          ttl: AppConfig.playlistDetailTtl,
        );
      } catch (_) {}
      if (_disposed || gen != _loadGeneration) return;

      List<Song> allSongs;

      var unavailableCount = 0;

      final cacheHasOrdered = fullCached?.data['ordered'] == true;
      final cacheHasShieldedMeta = fullCached?.data['shieldedMeta'] == true;
      final cacheUsable =
          fullCached != null &&
          !fullCached.isStale &&
          cacheHasOrdered &&
          (!_showUnavailableSongs || _isAlbum || cacheHasShieldedMeta);
      if (cacheUsable) {
        final raw = (fullCached.data['songs'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
        unavailableCount = fullCached.data['unavailableCount'] as int? ?? 0;
        allSongs = [];
        for (var i = 0; i < raw.length; i += _cacheChunkSize) {
          if (_disposed || gen != _loadGeneration) return;
          final end = (i + _cacheChunkSize).clamp(0, raw.length);
          for (var j = i; j < end; j++) {
            allSongs.add(Song.fromCache(raw[j]));
          }

          if (end < raw.length) {
            await Future<void>.delayed(Duration.zero);
          }
        }
      } else {
        final songPage = _isAlbum
            ? await widget.api.albumSongsPageAll(id)
            : await widget.api.playlistSongsPageAll(
                id,

                includeShieldedMeta: true,
                listId: widget.playlist.listId,
              );
        if (_disposed || gen != _loadGeneration) return;
        allSongs = songPage.orderedSongs;
        unavailableCount = songPage.unavailableCount;

        final cacheList = <Map<String, dynamic>>[];
        for (var i = 0; i < allSongs.length; i += _cacheChunkSize) {
          if (_disposed || gen != _loadGeneration) return;
          final end = (i + _cacheChunkSize).clamp(0, allSongs.length);
          for (var j = i; j < end; j++) {
            cacheList.add(allSongs[j].toCache());
          }
          if (end < allSongs.length) {
            await Future<void>.delayed(Duration.zero);
          }
        }

        await _cache.write(fullCacheKey, {
          'songs': cacheList,
          'unavailableCount': unavailableCount,
          'ordered': true,
          'shieldedMeta': !_isAlbum,
        });
        if (_disposed || gen != _loadGeneration) return;
      }

      if (!mounted || _disposed || gen != _loadGeneration) {
        _releaseAllSongsFlags(gen, silent: silent);
        return;
      }
      setState(() {
        _mergeSongsFrom(allSongs);
        _allSongsLoaded = true;
        _hasMore = false;
        _isLoadingAllSongs = false;
        _isExpandingQueue = false;

        _unavailableSongCount = unavailableCount;
      });
    } catch (error) {
      debugPrint('[KGGM][playlist] 全量歌曲加载失败: $error');

      _releaseAllSongsFlags(gen, silent: silent);
    }
  }

  List<Song> _playbackQueueNow() {
    if (_searchQuery.isNotEmpty) return List<Song>.of(_filteredSongs);
    return _songs.where((s) => s.hash.isNotEmpty).toList();
  }

  Future<void> _loadAlbumDetail() async {
    if (!_isAlbum) return;
    final albumId = widget.playlist.albumId ?? widget.playlist.id;
    if (albumId.isEmpty) return;
    try {
      final detail = await widget.api.albumDetail(albumId);
      if (!mounted || detail == null) return;
      setState(() {
        _albumDetail = detail;
        final info = _info ?? widget.playlist;
        final cover = detail.coverUrl ?? '';
        final currentCover = info.coverUrl ?? '';

        if (currentCover.isEmpty && cover.isNotEmpty) {
          _info = info.copyWith(coverUrl: cover);
        }
      });
    } catch (error) {
      debugPrint('[playlist] 专辑详情加载失败（忽略）: $error');
    }
  }

  static List<String> _queueKeys(List<Song> songs) => [
    for (final song in songs) song.hash.isNotEmpty ? song.hash : song.id,
  ];

  static bool _sameQueueKeys(List<Song> songs, List<String> expected) {
    final keys = _queueKeys(songs);
    if (keys.length != expected.length) return false;
    for (var i = 0; i < expected.length; i++) {
      if (keys[i] != expected[i]) return false;
    }
    return true;
  }

  void _expandQueueInBackgroundIfNeeded({required Song startedWith}) {
    if (_searchQuery.isNotEmpty) return;
    if (_allSongsLoaded || !_hasMore) return;
    final startedKey = startedWith.hash.isNotEmpty
        ? startedWith.hash
        : startedWith.id;

    final expectedQueue = _playbackQueueNow();
    final expectedQueueLength = expectedQueue.length;
    final expectedQueueKeys = _queueKeys(expectedQueue);
    unawaited(() async {
      await _loadAllSongs(silent: true);
      if (!mounted || _disposed || startedKey.isEmpty) return;
      final current = widget.player.currentSong;
      if (current == null) return;
      final currentKey = current.hash.isNotEmpty ? current.hash : current.id;
      final queueStillOurs = widget.player.queue.any((s) {
        final k = s.hash.isNotEmpty ? s.hash : s.id;
        return k == startedKey;
      });

      if (currentKey != startedKey && !queueStillOurs) return;

      if (widget.player.queue.length != expectedQueueLength) return;
      if (!_sameQueueKeys(widget.player.queue, expectedQueueKeys)) return;

      final expanded = _playbackQueueNow();
      if (expanded.length <= widget.player.queue.length) return;
      await widget.player.replaceQueue(expanded);
    }());
  }

  Future<void> _loadInitial() async {
    _loadGeneration++;
    _isLoadingAllSongs = false;
    _isExpandingQueue = false;
    setState(() {
      _isInitialLoading = true;
      _isLoadingMore = false;
      _errorMessage = null;
      _loadMoreError = null;
      _nextPage = 1;
      _hasMore = true;
      _info = null;
      _albumDetail = null;
      _unavailableSongCount = 0;
      _resetSongsFrom(const <Song>[]);
    });

    if (_isStaticCollection) {
      final songs = List<Song>.of(widget.initialSongs!);
      setState(() {
        _info = widget.playlist;
        _resetSongsFrom(songs);
        _isInitialLoading = false;
        _allSongsLoaded = true;
        _hasMore = false;
      });
      return;
    }

    if (_isDailyRecommend) {
      try {
        final daily = await widget.api.dailyRecommend();
        if (!mounted) return;
        setState(() {
          _info = widget.playlist.copyWith(
            songCount: daily.songs.length,
            coverUrl:
                daily.coverUrl ??
                (daily.songs.isNotEmpty ? daily.songs.first.coverUrl : null),
          );
          _resetSongsFrom(daily.songs);
          _isInitialLoading = false;
          _allSongsLoaded = true;
          _hasMore = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _errorMessage = '加载失败: $e';
          _isInitialLoading = false;
        });
      }
      return;
    }

    final cacheKey = _isAlbum
        ? 'cache_album_${widget.playlist.albumId ?? widget.playlist.id}'
        : 'cache_playlist_${widget.playlist.id}';

    CacheResult<Map<String, dynamic>>? cached;
    try {
      cached = await _cache.read<Map<String, dynamic>>(
        cacheKey,
        decode: (json) => json,
        ttl: AppConfig.playlistDetailTtl,
      );
    } catch (_) {}
    if (cached != null && mounted) {
      final cacheData = cached.data;
      final infoJson = cacheData['info'];
      setState(() {
        if (infoJson is Map<String, dynamic>) {
          final library =
              widget.auth.findUserPlaylist(widget.playlist) ?? widget.playlist;
          _info = library.mergeWithDetail(PlaylistSummary.fromCache(infoJson));
        }
        _songs.clear();
        _orderedSongs.clear();
        for (final song
            in (cacheData['songs'] as List? ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(Song.fromCache)) {
          _orderedSongs.add(song);
          if (song.hash.isNotEmpty) _songs.add(song);
        }
        _isInitialLoading = false;

        _nextPage = 2;
      });
    }

    try {
      if (_isAlbum) {
        unawaited(_loadAlbumDetail());
        final songPage = await widget.api.albumSongPage(
          widget.playlist.albumId ?? widget.playlist.id,
          page: 1,
          pageSize: _pageSize,
        );
        if (!mounted) return;

        setState(() {
          final orderedSongs = songPage.orderedSongs;

          final changed = !_orderedEquals(_orderedSongs, orderedSongs);
          if (changed) {
            _resetSongsFrom(orderedSongs);
          }
          _nextPage = 2;
          _hasMore =
              _songs.length < (widget.playlist.songCount ?? 1 << 31) &&
              songPage.rawItemCount == _pageSize;
          if (!_hasMore) {
            _allSongsLoaded = true;
          }
          _unavailableSongCount = songPage.unavailableCount;
          _isInitialLoading = false;
        });
        await _cache.write(cacheKey, {
          'songs': songPage.orderedSongs.map((s) => s.toCache()).toList(),
        });
      } else {
        final results = await Future.wait([
          widget.api.playlistInfo(widget.playlist.id),
          widget.api.playlistSongPage(
            widget.playlist.id,
            page: 1,
            pageSize: _pageSize,
            includeShieldedMeta: _showUnavailableSongs,
            listId: widget.playlist.listId,
          ),
        ]);
        if (!mounted) return;

        final info = results[0] as PlaylistSummary;
        final songPage = results[1] as SongPage;
        setState(() {
          final library =
              widget.auth.findUserPlaylist(widget.playlist) ?? widget.playlist;
          _info = library.mergeWithDetail(info);

          final orderedSongs = songPage.orderedSongs;
          final changed = !_orderedEquals(_orderedSongs, orderedSongs);
          if (changed) {
            _resetSongsFrom(orderedSongs);
          }
          _nextPage = 2;
          _hasMore =
              _songs.length < (info.songCount ?? 1 << 31) &&
              songPage.rawItemCount == _pageSize;
          if (!_hasMore) {
            _allSongsLoaded = true;
          }
          _unavailableSongCount = songPage.unavailableCount;
          _isInitialLoading = false;
        });
        await _cache.write(cacheKey, {
          'info': info.toCache(),
          'songs': songPage.orderedSongs.map((s) => s.toCache()).toList(),
        });
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _hasMore && !_allSongsLoaded) {
          _loadAllSongs(silent: true);
        }
      });
    } catch (error) {
      if (!mounted) return;
      if (cached == null) {
        setState(() {
          _errorMessage = error.toString();
          _isInitialLoading = false;
        });
        return;
      }
    }
    unawaited(_loadSimilarPlaylists());
  }

  Future<void> _loadSimilarPlaylists() async {
    if (_isStaticCollection) return;
    try {
      final similar = await widget.api.similarPlaylists(widget.playlist.id);
      if (!mounted || similar.isEmpty) return;
      setState(() => _similarPlaylists = similar);
    } catch (_) {}
  }

  final _navThrottleTimes = <String, DateTime>{};

  bool _isNavThrottled(String key) {
    final now = DateTime.now();
    final last = _navThrottleTimes[key];
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 600)) {
      return true;
    }
    _navThrottleTimes[key] = now;
    return false;
  }

  void _openSimilarPlaylist(PlaylistSummary playlist) {
    if (_isNavThrottled('similar_${playlist.id}')) return;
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

  void _maybeLoadMore() {
    if (!_scrollController.hasClients ||
        !_hasMore ||
        _isLoadingMore ||
        _isInitialLoading ||
        _isLoadingAllSongs ||
        _isExpandingQueue) {
      return;
    }

    final position = _scrollController.position;
    if (position.extentAfter < 520) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore || !_hasMore) return;

    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    try {
      final songPage = _isAlbum
          ? await widget.api.albumSongPage(
              widget.playlist.albumId ?? widget.playlist.id,
              page: _nextPage,
              pageSize: _pageSize,
            )
          : await widget.api.playlistSongPage(
              widget.playlist.id,
              page: _nextPage,
              pageSize: _pageSize,
              includeShieldedMeta: _showUnavailableSongs,
              listId: widget.playlist.listId,
            );
      if (!mounted) return;

      setState(() {
        _appendSongsFrom(songPage.orderedSongs);
        _nextPage++;
        _hasMore =
            songPage.rawItemCount == _pageSize &&
            _songs.length < (_currentPlaylist.songCount ?? 1 << 31);
        if (!_hasMore) {
          _allSongsLoaded = true;
        }
        _unavailableSongCount += songPage.unavailableCount;
        _isLoadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadMoreError = error.toString();
        _isLoadingMore = false;
      });
    }
  }

  Future<void> _locateCurrentSong() async {
    if (_isLocating) return;
    final current = widget.player.currentSong;
    if (current == null) return;
    _isLocating = true;
    try {
      var index = _visibleSongs.indexWhere((s) => s.hash == current.hash);
      if (index < 0 && _shouldSearchForCurrentSong(current)) {
        var pages = 0;
        while (index < 0 &&
            pages++ < 24 &&
            _hasMore &&
            _loadMoreError == null) {
          await _loadMore();
          if (!mounted) return;
          index = _visibleSongs.indexWhere((s) => s.hash == current.hash);
        }
      }
      if (index >= 0 && mounted) {
        await _scrollToSong(index);
      }
    } finally {
      _isLocating = false;
    }
  }

  bool _shouldSearchForCurrentSong(Song current) {
    if (_songs.isEmpty) return false;

    if (_isAlbum) {
      final targetAlbumId = widget.playlist.albumId ?? widget.playlist.id;
      if (current.albumId != null && current.albumId == targetAlbumId) {
        return true;
      }
      if (current.albumName != null &&
          current.albumName!.isNotEmpty &&
          current.albumName == widget.playlist.title) {
        return true;
      }
    }

    final queueHashes = widget.player.queue.map((s) => s.hash).toSet();
    if (queueHashes.contains(current.hash)) {
      if (_songs.any((s) => queueHashes.contains(s.hash))) {
        return true;
      }
      final total = _currentPlaylist.songCount;
      if (total != null && (total - widget.player.queue.length).abs() <= 10) {
        return true;
      }
    }
    return false;
  }

  bool get _canShowLocateButton {
    final current = widget.player.currentSong;
    if (current == null) return false;
    if (_filteredSongs.any((s) => s.hash == current.hash)) return true;
    if (_searchQuery.isNotEmpty) return false;
    return _shouldSearchForCurrentSong(current);
  }

  Future<void> _scrollToSong(int displayIndex) async {
    if (displayIndex < 0 || displayIndex >= _visibleSongs.length) return;
    if (!_scrollController.hasClients) {
      for (var i = 0; i < 20 && !_scrollController.hasClients && mounted; i++) {
        await WidgetsBinding.instance.endOfFrame;
      }
      if (!mounted || !_scrollController.hasClients) return;
    }

    final topInset = MediaQuery.paddingOf(context).top;

    final actionsHeight = _showDesktopTableHeader ? 104.0 : 68.0;
    const listTopPadding = 4.0;
    final rowExtent = isDesktopFormFactor
        ? _DesktopSongTableRow.rowHeight
        : 80.0;
    final targetOffset =
        kToolbarHeight +
        topInset +
        actionsHeight +
        listTopPadding +
        displayIndex * rowExtent;

    setState(() => _locateTargetIndex = displayIndex);

    final position = _scrollController.position;
    _scrollController.jumpTo(targetOffset.clamp(0.0, position.maxScrollExtent));

    var probe = 0;
    for (var attempt = 0; attempt < 10; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final rowContext = _locateRowKey.currentContext;
      if (rowContext != null && rowContext.mounted) {
        await Scrollable.ensureVisible(
          rowContext,
          alignment: 0.25,
          duration: const Duration(milliseconds: 220),
        );
        if (mounted) setState(() => _locateTargetIndex = null);
        return;
      }
      final currentPosition = _scrollController.position;
      final remaining = targetOffset - currentPosition.pixels;
      if (remaining.abs() > 4) {
        _scrollController.jumpTo(
          (currentPosition.pixels + remaining).clamp(
            0.0,
            currentPosition.maxScrollExtent,
          ),
        );
        continue;
      }
      if (probe == 0) {
        probe = 1;
        _scrollController.jumpTo(
          (currentPosition.pixels - currentPosition.viewportDimension * 0.9)
              .clamp(0.0, currentPosition.maxScrollExtent),
        );
      } else if (probe == 1) {
        probe = 2;
        _scrollController.jumpTo(
          (currentPosition.pixels + currentPosition.viewportDimension * 0.9)
              .clamp(0.0, currentPosition.maxScrollExtent),
        );
      } else {
        break;
      }
    }
    if (mounted) setState(() => _locateTargetIndex = null);
  }

  PlaylistSummary get _currentPlaylist => _info ?? widget.playlist;

  PlaylistSummary get _libraryPlaylist {
    return widget.auth.findUserPlaylist(_currentPlaylist) ?? _currentPlaylist;
  }

  bool get _isInLibrary =>
      !widget.readOnly && widget.auth.isPlaylistInLibrary(_currentPlaylist);

  bool get _canEdit =>
      !widget.readOnly && widget.auth.canEditPlaylist(_libraryPlaylist);

  String _songKey(Song song) => song.hash.isNotEmpty ? song.hash : song.id;

  bool _isSongSelected(Song song) {
    final key = _songKey(song);
    if (key.isEmpty) return false;
    if (_selectAllMode) {
      return !_excludedKeys.contains(key);
    }
    return _selectedKeys.contains(key);
  }

  int get _selectedCount {
    if (!_isSelecting) return 0;
    if (_selectAllMode) {
      if (_searchQuery.isEmpty &&
          !_allSongsLoaded &&
          _currentPlaylist.songCount != null) {
        return (_currentPlaylist.songCount! - _excludedKeys.length).clamp(
          0,
          _currentPlaylist.songCount!,
        );
      }
      final pool = _selectPool;
      return pool.where((s) => !_excludedKeys.contains(_songKey(s))).length;
    }
    return _selectedKeys.length;
  }

  List<Song> get _selectPool => _filteredSongs;

  bool get _isAllSelected {
    final pool = _selectPool;
    if (pool.isEmpty) return false;
    if (_selectAllMode) {
      return pool.every((s) => !_excludedKeys.contains(_songKey(s)));
    }
    return pool.every((s) => _selectedKeys.contains(_songKey(s)));
  }

  void _enterSelectMode() {
    setState(() {
      _focusedSongKey = null;
      _isSelecting = true;
      _selectAllMode = false;
      _selectedKeys.clear();
      _excludedKeys.clear();
      if (_isSearching) {
        _isSearching = false;
        _searchQuery = '';
        _searchController.clear();
      }
    });
  }

  void _exitSelectMode() {
    setState(() {
      _focusedSongKey = null;
      _isSelecting = false;
      _selectAllMode = false;
      _selectedKeys.clear();
      _excludedKeys.clear();
    });
  }

  void _toggleSongSelection(Song song) {
    final key = _songKey(song);
    if (key.isEmpty) return;
    setState(() {
      if (_selectAllMode) {
        if (_excludedKeys.contains(key)) {
          _excludedKeys.remove(key);
        } else {
          _excludedKeys.add(key);
        }
      } else {
        if (_selectedKeys.contains(key)) {
          _selectedKeys.remove(key);
        } else {
          _selectedKeys.add(key);
        }
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_isAllSelected) {
        _selectAllMode = false;
        _selectedKeys.clear();
        _excludedKeys.clear();
      } else {
        _selectAllMode = true;
        _selectedKeys.clear();
        _excludedKeys.clear();
      }
    });
  }

  Future<List<Song>> _resolveSelectedSongs() async {
    if (_selectAllMode &&
        _searchQuery.isEmpty &&
        !_allSongsLoaded &&
        _hasMore) {
      Toast.info('正在加载完整列表…');
      await _loadAllSongs();
      if (!_allSongsLoaded) {
        Toast.error('完整歌单加载失败，仅对已加载的歌曲生效');
      }
    }
    final pool = _selectPool;
    if (_selectAllMode) {
      return pool.where((s) => !_excludedKeys.contains(_songKey(s))).toList();
    }
    return pool.where((s) => _selectedKeys.contains(_songKey(s))).toList();
  }

  Future<void> _batchPlayNext() async {
    final songs = await _resolveSelectedSongs();
    if (songs.isEmpty || !mounted) return;
    try {
      final n = await widget.player.addSongsToQueue(songs);
      Toast.success(n > 0 ? '已添加 $n 首到下一首播放' : '所选歌曲已在播放中');
      _exitSelectMode();
    } catch (e) {
      Toast.error('添加失败：$e');
    }
  }

  Future<void> _batchAddToPlaylist() async {
    final songs = await _resolveSelectedSongs();
    if (songs.isEmpty || !mounted) return;
    final ok = await showAddSongsToPlaylistSheet(
      context: context,
      auth: widget.auth,
      songs: songs,
    );
    if (ok && mounted) _exitSelectMode();
  }

  Future<void> _batchDelete() async {
    if (!_canEdit) return;
    final songs = await _resolveSelectedSongs();
    if (songs.isEmpty || !mounted) return;
    final isLiked = _libraryPlaylist.isLikedPlaylist;
    final confirmed = await _confirm(
      title: '删除歌曲',
      message: isLiked
          ? '确定将选中的 ${songs.length} 首歌曲从“我喜欢”中移除？'
          : '确定从当前歌单中移除选中的 ${songs.length} 首歌曲？',
      confirmText: '删除',
    );
    if (confirmed != true) return;
    await _runMutation(() async {
      await widget.auth.removeSongsFromPlaylist(_libraryPlaylist, songs);

      if (widget.auth.errorMessage != null) return;
      if (!mounted) return;
      final keys = songs.map(_songKey).toSet();
      setState(() {
        _songs.removeWhere((s) => keys.contains(_songKey(s)));
        _orderedSongs.removeWhere((s) => keys.contains(_songKey(s)));
      });
      _exitSelectMode();
    });
  }

  Future<void> _batchDownload() async {
    final downloads = widget.player.downloadController;
    if (downloads == null) {
      Toast.error('下载功能不可用');
      return;
    }
    if (_isBatchDownloading) return;

    setState(() => _isBatchDownloading = true);
    final songs = await _resolveSelectedSongs();
    if (songs.isEmpty || !mounted) {
      if (mounted) setState(() => _isBatchDownloading = false);
      return;
    }

    try {
      final result = await downloads.enqueueBatch(
        songs,
        widget.player.audioQuality,
      );
      final parts = <String>['已加入下载队列 ${result.enqueued} 首'];
      if (result.skipped > 0) {
        parts.add('已跳过 ${result.skipped} 首（已下载/下载中）');
      }
      if (result.failed > 0) {
        parts.add('失败 ${result.failed} 首');
      }
      Toast.success(parts.join('，'));
    } catch (_) {
      Toast.error('加入下载队列失败');
    } finally {
      if (mounted) {
        setState(() => _isBatchDownloading = false);
        _exitSelectMode();
      }
    }
  }

  Future<void> _collectPlaylist() async {
    if (_isAlbum) return;
    await _runMutation(() => widget.auth.collectPlaylist(_currentPlaylist));
  }

  Future<void> _deleteOrUncollectPlaylist() async {
    final target = _libraryPlaylist;
    final title = target.isCollectedAlbum
        ? '取消收藏专辑'
        : target.isCreatedPlaylist
        ? '删除歌单'
        : '取消收藏';
    final message = target.isCollectedAlbum
        ? '确定取消收藏这个专辑吗？'
        : target.isCreatedPlaylist
        ? '确定删除「${target.title}」吗？'
        : '确定取消收藏「${target.title}」吗？';
    final confirmText = target.isCollectedAlbum || !target.isCreatedPlaylist
        ? '取消收藏'
        : '删除歌单';
    final confirmed = await _confirm(
      title: title,
      message: message,
      confirmText: confirmText,
    );
    if (confirmed != true) return;

    final ok = await _runMutation(
      () => widget.auth.deleteOrUncollectPlaylist(target),
    );
    if (ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _removeSong(Song song) async {
    final isLiked = _libraryPlaylist.isLikedPlaylist;
    final confirmed = await _confirm(
      title: '删除歌曲',
      message: isLiked ? '确定将该歌曲从“我喜欢”中移除？' : '确定从当前歌单中移除该歌曲？',
      confirmText: '删除',
    );
    if (confirmed != true) return;
    await _runMutation(() async {
      await widget.auth.removeSongFromPlaylist(_libraryPlaylist, song);

      if (widget.auth.errorMessage != null) return;
      if (mounted) {
        setState(() {
          _songs.removeWhere((item) => item.id == song.id);
          _orderedSongs.removeWhere((item) => item.id == song.id);
        });
      }
    });
  }

  Future<void> _addSongToPlaylist(Song song) async {
    await showAddToPlaylistSheet(
      context: context,
      auth: widget.auth,
      song: song,
    );
  }

  void _openArtist(Song song) {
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

  void _showSongMenu(Song song, {Offset? anchor}) {
    showSongActionSheet(
      context: context,
      song: song,
      anchor: anchor,
      actions: [
        SongSheetAction(
          icon: Icons.queue_music_rounded,
          title: '下一首播放',
          onTap: () => addSongToQueueWithFeedback(
            context: context,
            player: widget.player,
            song: song,
          ),
        ),
        SongSheetAction(
          icon: Icons.playlist_add_rounded,
          title: '添加到歌单',
          onTap: () => _addSongToPlaylist(song),
        ),
        SongSheetAction(
          icon: Icons.person_rounded,
          title: '查看歌手',
          onTap: () => _openArtist(song),
        ),
        if (_canEdit)
          SongSheetAction(
            icon: Icons.delete_outline_rounded,
            title: '从歌单删除',
            danger: true,
            onTap: () => _removeSong(song),
          ),
        if (widget.player.downloadController != null)
          SongSheetAction(
            icon: widget.player.downloadController!.isDownloaded(song)
                ? Icons.download_done_rounded
                : Icons.download_rounded,
            title: widget.player.downloadController!.isDownloaded(song)
                ? '已下载'
                : '下载',
            onTap: () => widget.player.downloadController!.download(
              song,
              widget.player.audioQuality,
            ),
          ),
      ],
    );
  }

  void _sharePlaylist() {
    final info = _currentPlaylist;
    final songs = _songs;
    final buffer = StringBuffer();
    buffer.writeln('🎵 ${info.title}');
    if (info.subtitle != null && info.subtitle!.trim().isNotEmpty) {
      buffer.writeln('by ${info.subtitle}');
    }
    buffer.writeln('共 ${songs.length} 首');
    buffer.writeln('---');
    for (var i = 0; i < songs.length; i++) {
      final song = songs[i];
      buffer.writeln('${i + 1}. ${song.title} - ${song.artist}');
    }
    Clipboard.setData(ClipboardData(text: buffer.toString()));
    Toast.success('歌单信息已复制到剪贴板');
  }

  Future<void> _playAll() async {
    if (_isStartingPlayback) return;

    final queue = _playbackQueueNow();
    if (queue.isEmpty) return;
    setState(() => _isStartingPlayback = true);
    try {
      await _playFromVisibleQueue(queue.first, queue);
    } finally {
      if (mounted) setState(() => _isStartingPlayback = false);
    }
  }

  Future<void> _playFromVisibleQueue(Song song, List<Song> queue) async {
    _expandQueueInBackgroundIfNeeded(startedWith: song);
    await widget.player.playSong(song, queue: List<Song>.of(queue));

    if (!mounted || _disposed) return;
    _showPlaybackErrorIfNeeded();
  }

  void _showUnavailableSongTip() {
    Toast.info('该歌曲已下架或暂无版权，可在搜索中寻找其他版本');
  }

  void _showPlaybackErrorIfNeeded() {
    final friendly = widget.player.lastPlaybackFailureToast;
    if (friendly != null && friendly.isNotEmpty) return;
    final error = widget.player.errorMessage;
    if (error == null || error.isEmpty) return;
    final message = formatPlaybackError(error);

    Toast.error(message.startsWith('播放失败') ? message : '播放失败：$message');
  }

  Future<void> _downloadAll() async {
    final downloads = widget.player.downloadController;
    if (downloads == null) {
      Toast.error('下载功能不可用');
      return;
    }
    if (_isBatchDownloading) return;
    setState(() => _isBatchDownloading = true);
    try {
      if (!_allSongsLoaded && _hasMore) {
        Toast.info('正在加载完整列表…');
        await _loadAllSongs();
      }
      if (!mounted) return;
      final songs = _playbackQueueNow();
      if (songs.isEmpty) {
        Toast.error('暂无可下载歌曲');
        return;
      }
      final result = await downloads.enqueueBatch(
        songs,
        widget.player.audioQuality,
      );
      final parts = <String>['已加入下载队列 ${result.enqueued} 首'];
      if (result.skipped > 0) {
        parts.add('已跳过 ${result.skipped} 首（已下载/下载中）');
      }
      if (result.failed > 0) {
        parts.add('失败 ${result.failed} 首');
      }
      Toast.success(parts.join('，'));
    } catch (_) {
      Toast.error('加入下载队列失败');
    } finally {
      if (mounted) setState(() => _isBatchDownloading = false);
    }
  }

  void _showPlaylistActionSheet() {
    final options = <_ActionOption>[];
    options.add(
      _ActionOption(
        icon: Icons.playlist_add_rounded,
        title: '通过 ID 导入歌单',
        onTap: () => showImportPlaylistSheet(
          context: context,
          api: widget.api,
          auth: widget.auth,
        ),
      ),
    );
    if (!_isAlbum && !_isInLibrary) {
      options.add(
        _ActionOption(
          icon: Icons.bookmark_add_outlined,
          title: '收藏歌单',
          onTap: _collectPlaylist,
        ),
      );
    }
    if (_isInLibrary &&
        !_libraryPlaylist.isLikedPlaylist &&
        !_libraryPlaylist.isSystemDefaultCollect) {
      final isAlbum = _libraryPlaylist.isCollectedAlbum;
      final isCreated = _libraryPlaylist.isCreatedPlaylist;
      options.add(
        _ActionOption(
          icon: isCreated
              ? Icons.delete_outline_rounded
              : Icons.bookmark_remove_outlined,
          title: isAlbum
              ? '取消收藏专辑'
              : isCreated
              ? '删除歌单'
              : '取消收藏',
          danger: isCreated,
          onTap: _deleteOrUncollectPlaylist,
        ),
      );
    }
    if (options.isEmpty) return;

    showCoolBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '歌单操作',
                  style: Theme.of(
                    sheetContext,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 12),
                Material(
                  color: colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < options.length; i++) ...[
                        _ActionOptionTile(option: options[i]),
                        if (i < options.length - 1)
                          Divider(
                            height: 1,
                            indent: 58,
                            color: colorScheme.outlineVariant.withValues(
                              alpha: .3,
                            ),
                          ),
                      ],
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

  // ignore: unused_element
  static Future<void> importPlaylistById({
    required BuildContext context,
    required MusicApi api,
    required AuthController auth,
    required PlayerController player,
    required String playlistId,
  }) async {
    Toast.info('正在导入歌单...');
    try {
      final info = await api.playlistInfo(playlistId);
      if (!context.mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PlaylistDetailPage(
            api: api,
            auth: auth,
            player: player,
            playlist: info,
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) Toast.error('导入失败：$e');
    }
  }

  Future<bool> _runMutation(Future<void> Function() action) async {
    if (_isMutating) return false;
    setState(() => _isMutating = true);
    try {
      await action();
      if (widget.auth.errorMessage != null) {
        throw Exception(widget.auth.errorMessage);
      }
      Toast.success('操作完成');
      return true;
    } catch (error) {
      Toast.error('操作失败：$error');
      return false;
    } finally {
      if (mounted) {
        setState(() => _isMutating = false);
      }
    }
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    String confirmText = '删除',
  }) {
    return showAppConfirmDialog(
      context,
      title: title,
      message: message,
      confirmText: confirmText,
      barrierDismissible: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final totalCount = (!_hasMore || _allSongsLoaded)
        ? _songs.length
        : (_info?.songCount ?? _songs.length);
    final stickyTitle = _searchQuery.isNotEmpty
        ? '搜索结果  ${_visibleSongs.length} 首'
        : _allSongsLoaded || !_hasMore
        ? '${_songs.length} 首歌曲'
        : '共 $totalCount 首  已加载 ${_songs.length} 首';
    final stickySubtitle = _isLoadingAllSongs
        ? '正在加载全部歌曲…'
        : _searchQuery.isNotEmpty
        ? _sortModeLabel
        : _allSongsLoaded || !_hasMore
        ? _sortModeLabel
        : '$_sortModeLabel  继续下滑加载更多';

    return PopScope(
      canPop: !_isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isSelecting) {
          _exitSelectMode();
        }
      },
      child: Scaffold(
        extendBody: true,
        body: AdaptiveContentPadding(
          child: Stack(
            children: [
              ExcludeSemantics(
                excluding: isDesktopPlatform,
                child: CustomScrollView(
                  controller: _scrollController,
                  slivers: [
                    SliverAppBar(
                      pinned: true,
                      stretch: !_isSearching,
                      centerTitle: true,
                      expandedHeight: _isSearching ? 0 : _heroExpandedHeight,
                      surfaceTintColor: Colors.transparent,
                      elevation: 0,
                      scrolledUnderElevation: 1,
                      shadowColor: Colors.black.withValues(alpha: .08),

                      backgroundColor: ThemeController.instance.isCoolQuack
                          ? Colors.transparent
                          : Theme.of(context).colorScheme.surface,

                      title: _isSearching
                          ? M3GlobalSearchBar.input(
                              controller: _searchController,
                              autofocus: true,
                              hintText: _isLoadingAllSongs
                                  ? '正在加载全部歌曲…'
                                  : '搜索歌曲名或歌手名',
                              onChanged: (value) =>
                                  setState(() => _searchQuery = value),
                              onSubmitted: (_) =>
                                  FocusScope.of(context).unfocus(),
                            )
                          : AnimatedBuilder(
                              animation: _scrollController,
                              builder: (context, _) {
                                var collapsed = false;
                                if (_scrollController.hasClients) {
                                  final delta =
                                      _heroExpandedHeight - kToolbarHeight;
                                  collapsed =
                                      delta <= 0 ||
                                      _scrollController.offset > delta - 48;
                                }
                                return AnimatedOpacity(
                                  opacity: collapsed ? 1 : 0,
                                  duration: const Duration(milliseconds: 180),
                                  child: Text(
                                    (_info ?? widget.playlist).title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                );
                              },
                            ),

                      actions: [
                        if (_isSelecting)
                          const SizedBox.shrink()
                        else if (!_isSearching) ...[
                          if (_isMutating)
                            const Padding(
                              padding: EdgeInsets.only(right: 16),
                              child: Center(
                                child: SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                  ),
                                ),
                              ),
                            )
                          else if (!widget.readOnly)
                            IconButton(
                              tooltip: '更多',
                              onPressed: _showPlaylistActionSheet,
                              icon: const Icon(Icons.more_vert_rounded),
                            ),
                        ] else
                          IconButton(
                            tooltip: '关闭搜索',
                            onPressed: _toggleSearch,
                            icon: const Icon(Icons.close_rounded),
                          ),
                      ],
                      flexibleSpace: _isSearching
                          ? null
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                FlexibleSpaceBar(
                                  stretchModes: const [
                                    StretchMode.zoomBackground,
                                  ],
                                  background: _HeroHeader(
                                    info: _info ?? widget.playlist,
                                    isInLibrary: _isInLibrary,
                                    showCollect:
                                        !widget.readOnly &&
                                        !_isAlbum &&
                                        !_isDailyRecommend,
                                    mutating: _isMutating,
                                    downloading: _isBatchDownloading,
                                    downloadAvailable:
                                        widget.player.downloadController !=
                                        null,
                                    onShare: _sharePlaylist,
                                    onCollect: _collectPlaylist,
                                    onMore: _showPlaylistActionSheet,
                                    onDownloadAll: _downloadAll,
                                  ),
                                ),
                                if (ThemeController.instance.isCoolQuack)
                                  AnimatedBuilder(
                                    animation: _scrollController,
                                    builder: (context, _) {
                                      final delta =
                                          _heroExpandedHeight - kToolbarHeight;
                                      final collapsed =
                                          _scrollController.hasClients &&
                                          (delta <= 0 ||
                                              _scrollController.offset >
                                                  delta - 48);
                                      return IgnorePointer(
                                        child: AnimatedOpacity(
                                          opacity: collapsed ? 1 : 0,
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          child: const CoolFrostedBar(
                                            child: SizedBox.expand(),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                    ),
                    if (_isInitialLoading)
                      const _PlaylistDetailSkeleton()
                    else if (_errorMessage case final message?)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _DetailError(
                          title: _isAlbum ? '专辑加载失败' : '歌单加载失败',
                          message: message,
                          onRetry: _loadInitial,
                        ),
                      )
                    else ...[
                      if (!_isSearching &&
                          _isAlbum &&
                          (_albumDetail?.intro?.trim().isNotEmpty ?? false))
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: ExpandableIntro(
                              title: '专辑简介',
                              text: _albumDetail!.intro!.trim(),
                            ),
                          ),
                        ),

                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _StickyHeaderDelegate(
                          height: _stickyHeaderDelegateHeight,
                          scrollController: _scrollController,
                          heroExpandedHeight: _isSearching
                              ? 0.0
                              : _heroExpandedHeight,
                          builder: (context, _) {
                            if (isDesktopFormFactor) {
                              return Container(
                                color: Theme.of(context).colorScheme.surface,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      height: _stickyHeaderHeight,
                                      child: ListStickyBar(
                                        flatTop: true,
                                        topRadiusOverride: 0.0,
                                        selecting: _isSelecting,
                                        selectedCount: _selectedCount,
                                        allSelected: _isAllSelected,
                                        onToggleSelectAll: _selectPool.isEmpty
                                            ? null
                                            : _toggleSelectAll,
                                        onDone: _exitSelectMode,
                                        title: stickyTitle,
                                        subtitle: stickySubtitle,
                                        canPlay:
                                            _playbackQueueNow().isNotEmpty &&
                                            !_isStartingPlayback,
                                        starting: _isStartingPlayback,
                                        onPlay: _playAll,
                                        onSearch: _toggleSearch,
                                        onSort: () => _showSortSheet(context),
                                        selectEnabled:
                                            _songs.isNotEmpty || _hasMore,
                                        onSelect: _enterSelectMode,
                                        showSelect: !widget.readOnly,
                                      ),
                                    ),
                                    if (_showDesktopTableHeader)
                                      SizedBox(
                                        height: 36.0,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: _DesktopSongTableHeader(
                                            selecting: _isSelecting,
                                            allSelected: _isAllSelected,
                                            onToggleSelectAll:
                                                _selectPool.isEmpty
                                                ? null
                                                : _toggleSelectAll,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            }
                            return ListStickyBar(
                              flatTop: true,
                              topRadiusOverride: 0.0,
                              selecting: _isSelecting,
                              selectedCount: _selectedCount,
                              allSelected: _isAllSelected,
                              onToggleSelectAll: _selectPool.isEmpty
                                  ? null
                                  : _toggleSelectAll,
                              onDone: _exitSelectMode,
                              title: stickyTitle,
                              subtitle: stickySubtitle,
                              canPlay:
                                  _playbackQueueNow().isNotEmpty &&
                                  !_isStartingPlayback,
                              starting: _isStartingPlayback,
                              onPlay: _playAll,
                              onSearch: _toggleSearch,
                              onSort: () => _showSortSheet(context),
                              selectEnabled: _songs.isNotEmpty || _hasMore,
                              onSelect: _enterSelectMode,
                              showSelect: !widget.readOnly,
                            );
                          },
                        ),
                      ),

                      if (_isLoadingAllSongs && _visibleSongs.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Column(
                                children: [
                                  CircularProgressIndicator(strokeWidth: 2.4),
                                  SizedBox(height: 12),
                                  Text('正在加载全部歌曲…'),
                                ],
                              ),
                            ),
                          ),
                        )
                      else if (_searchQuery.isNotEmpty &&
                          _visibleSongs.isEmpty &&
                          !_isLoadingAllSongs)
                        const SliverToBoxAdapter(child: _SearchEmpty())
                      else ...[
                        if (_allSongsLoaded &&
                            _unavailableSongCount > 0 &&
                            _searchQuery.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 4, 18, 2),
                              child: Text(
                                widget.player.showUnavailableSongs
                                    ? '$_unavailableSongCount 首歌曲已下架或暂无版权，已置灰显示'
                                    : '$_unavailableSongCount 首歌曲已下架或暂无版权，未在列表中显示',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                            ),
                          ),
                        if (_isLoadingAllSongs)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                              child: Center(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Text('正在加载全部歌曲…'),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (isDesktopFormFactor)
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              16,
                              4,
                              16,
                              _isSelecting ? 110 : 16,
                            ),
                            sliver: SliverFixedExtentList(
                              itemExtent: _DesktopSongTableRow.rowHeight,
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                final song = _visibleSongs[index];
                                final unavailable = song.hash.isEmpty;
                                return _DesktopSongTableRow(
                                  key: _locateTargetIndex == index
                                      ? _locateRowKey
                                      : null,
                                  song: song,
                                  index: index + 1,
                                  player: widget.player,
                                  auth: widget.auth,
                                  unavailable: unavailable,
                                  canDelete: _canEdit && !unavailable,
                                  selecting: _isSelecting,
                                  selected:
                                      !unavailable && _isSongSelected(song),
                                  isFocused:
                                      !unavailable &&
                                      _focusedSongKey == _songKey(song),
                                  onTap: () {
                                    if (unavailable) {
                                      _showUnavailableSongTip();
                                      return;
                                    }
                                    if (_isSelecting) {
                                      _toggleSongSelection(song);
                                      return;
                                    }
                                    setState(
                                      () => _focusedSongKey = _songKey(song),
                                    );
                                  },
                                  onDoubleTap: () async {
                                    if (unavailable) {
                                      _showUnavailableSongTip();
                                      return;
                                    }
                                    if (_isSelecting) return;
                                    final queue = _playbackQueueNow();
                                    if (queue.isEmpty) return;
                                    await _playFromVisibleQueue(song, queue);
                                  },
                                  onPlay: () async {
                                    if (unavailable) {
                                      _showUnavailableSongTip();
                                      return;
                                    }
                                    final queue = _playbackQueueNow();
                                    if (queue.isEmpty) return;
                                    await _playFromVisibleQueue(song, queue);
                                  },
                                  onAddToPlaylist: () => unavailable
                                      ? _showUnavailableSongTip()
                                      : _addSongToPlaylist(song),
                                  onDelete: () => _removeSong(song),
                                  onViewArtist: () => unavailable
                                      ? _showUnavailableSongTip()
                                      : _openArtist(song),
                                  onMore: () => unavailable
                                      ? _showUnavailableSongTip()
                                      : _showSongMenu(song),
                                  onSecondaryMore: (position) => unavailable
                                      ? _showUnavailableSongTip()
                                      : _showSongMenu(song, anchor: position),
                                );
                              }, childCount: _visibleSongs.length),
                            ),
                          )
                        else
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              0,
                              4,
                              0,
                              _isSelecting ? 110 : 16,
                            ),
                            sliver: SliverList.separated(
                              itemCount: _visibleSongs.length,

                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 2),
                              itemBuilder: (context, index) {
                                final song = _visibleSongs[index];
                                final unavailable = song.hash.isEmpty;
                                return _SongRow(
                                  key: _locateTargetIndex == index
                                      ? _locateRowKey
                                      : null,
                                  song: song,
                                  unavailable: unavailable,
                                  player: widget.player,
                                  canDelete: _canEdit && !unavailable,
                                  selecting: _isSelecting,
                                  selected:
                                      !unavailable && _isSongSelected(song),
                                  onTap: () async {
                                    if (unavailable) {
                                      _showUnavailableSongTip();
                                      return;
                                    }
                                    if (_isSelecting) {
                                      _toggleSongSelection(song);
                                      return;
                                    }

                                    if (openPlayerIfSameSong(
                                      context,
                                      player: widget.player,
                                      auth: widget.auth,
                                      song: song,
                                    )) {
                                      return;
                                    }
                                    final queue = _playbackQueueNow();
                                    if (queue.isEmpty) return;
                                    await _playFromVisibleQueue(song, queue);
                                  },
                                  onAddToPlaylist: () => unavailable
                                      ? _showUnavailableSongTip()
                                      : _addSongToPlaylist(song),
                                  onDelete: () => _removeSong(song),
                                  onViewArtist: () => unavailable
                                      ? _showUnavailableSongTip()
                                      : _openArtist(song),
                                );
                              },
                            ),
                          ),
                        if (_searchQuery.isEmpty)
                          SliverToBoxAdapter(
                            child: _LoadMoreFooter(
                              hasMore: _hasMore,
                              isLoading: _isLoadingMore,
                              errorMessage: _loadMoreError,
                              onRetry: _loadMore,
                            ),
                          ),
                        if (_searchQuery.isEmpty &&
                            _similarPlaylists.isNotEmpty)
                          SliverToBoxAdapter(
                            child: _SimilarPlaylistsSection(
                              playlists: _similarPlaylists,
                              onTap: _openSimilarPlaylist,
                            ),
                          ),
                      ],
                    ],
                  ],
                ),
              ),
              if (_isSelecting)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: bottomInset > 0 ? bottomInset + 10 : 16,
                  child: _SelectionBottomBar(
                    canDelete: _canEdit,
                    downloading: _isBatchDownloading,
                    onPlayNext: _selectedCount > 0 ? _batchPlayNext : null,
                    onAddToPlaylist: _selectedCount > 0
                        ? _batchAddToPlaylist
                        : null,
                    onDownload: _selectedCount > 0 && !_isBatchDownloading
                        ? _batchDownload
                        : null,
                    onDelete: _canEdit && _selectedCount > 0
                        ? _batchDelete
                        : null,
                  ),
                )
              else
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset + 10,
                  child: MiniPlayerSlot(
                    player: widget.player,
                    auth: widget.auth,
                  ),
                ),

              if (!_isSelecting)
                Positioned(
                  right: isDesktopFormFactor
                      ? 24.0
                      : bottomInset + 10 + (MiniPlayer.podSize - 52) / 2,
                  bottom: isDesktopFormFactor
                      ? bottomInset + 16
                      : bottomInset + _miniPlayerExtent + 10 + 26,
                  child: AnimatedBuilder(
                    animation: widget.player,
                    builder: (context, _) {
                      if (!_canShowLocateButton) {
                        return const SizedBox.shrink();
                      }
                      return LocateCurrentSongButton(
                        onPressed: _locateCurrentSong,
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
}

class _SimilarPlaylistsSection extends StatelessWidget {
  const _SimilarPlaylistsSection({
    required this.playlists,
    required this.onTap,
  });

  final List<PlaylistSummary> playlists;
  final ValueChanged<PlaylistSummary> onTap;

  @override
  Widget build(BuildContext context) {
    return AppHorizontalRail<PlaylistSummary>(
      title: '相似歌单',
      items: playlists,
      height: 170,
      itemWidth: 120,
      topPadding: 20,
      itemBuilder: (context, playlist) => _SimilarPlaylistCard(
        playlist: playlist,
        onTap: () => onTap(playlist),
      ),
    );
  }
}

class _SimilarPlaylistCard extends StatelessWidget {
  const _SimilarPlaylistCard({required this.playlist, required this.onTap});

  final PlaylistSummary playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDesktop = isDesktopFormFactor;
    final cardRadius = isDesktop ? 8.0 : 14.0;
    final hoverRadius = isDesktop ? 10.0 : cardRadius;
    const desktopInset = 6.0;
    final imageSize = isDesktop ? (120.0 - desktopInset * 2) : 120.0;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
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
              url: playlist.coverUrl,
              size: imageSize,
              borderRadius: cardRadius,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          playlist.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        Text(
          playlist.creatorName ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
      ],
    );

    final padded = isDesktop
        ? Padding(padding: const EdgeInsets.all(desktopInset), child: column)
        : column;

    final inkCard = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(hoverRadius),
      child: SizedBox(width: 120, child: padded),
    );

    if (isDesktop) {
      return Align(alignment: Alignment.topCenter, child: inkCard);
    }
    return inkCard;
  }
}

class _SelectionBottomBar extends StatelessWidget {
  const _SelectionBottomBar({
    required this.canDelete,
    required this.downloading,
    required this.onPlayNext,
    required this.onAddToPlaylist,
    required this.onDownload,
    required this.onDelete,
  });

  final bool canDelete;
  final bool downloading;
  final VoidCallback? onPlayNext;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onDownload;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: CqSquircleDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: .12)
              : colorScheme.outlineVariant.withValues(alpha: .5),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? .28 : .12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: isDark ? const Color(0xFF1E2433) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: _SelectionActionButton(
                  icon: Icons.queue_music_rounded,
                  label: '下一首',
                  onTap: onPlayNext,
                ),
              ),
              Expanded(
                child: _SelectionActionButton(
                  icon: Icons.playlist_add_rounded,
                  label: '加歌单',
                  onTap: onAddToPlaylist,
                ),
              ),
              Expanded(
                child: _SelectionActionButton(
                  icon: Icons.download_rounded,
                  label: downloading ? '加入中…' : '下载',
                  busy: downloading,
                  onTap: onDownload,
                ),
              ),
              if (canDelete)
                Expanded(
                  child: _SelectionActionButton(
                    icon: Icons.delete_outline_rounded,
                    label: '删除',
                    danger: true,
                    onTap: onDelete,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectionActionButton extends StatelessWidget {
  const _SelectionActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isEnabled = onTap != null && !busy;

    final color = !isEnabled
        ? colorScheme.onSurface.withValues(alpha: isDark ? .28 : .32)
        : danger
        ? colorScheme.error
        : colorScheme.onSurface;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        mouseCursor: isEnabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        borderRadius: BorderRadius.circular(14),
        splashColor: (danger ? colorScheme.error : colorScheme.primary)
            .withValues(alpha: .12),
        highlightColor: (danger ? colorScheme.error : colorScheme.primary)
            .withValues(alpha: .06),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: color,
                  ),
                )
              else
                Icon(icon, color: color, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: isEnabled ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionOption {
  const _ActionOption({
    required this.icon,
    required this.title,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool danger;
}

class _ActionOptionTile extends StatelessWidget {
  const _ActionOptionTile({required this.option});

  final _ActionOption option;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = option.danger ? colorScheme.error : colorScheme.onSurface;
    return InkWell(
      onTap: () {
        Navigator.of(context).pop();
        option.onTap();
      },
      mouseCursor: SystemMouseCursors.click,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(option.icon, size: 22, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                option.title,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({
    required this.info,
    required this.isInLibrary,
    required this.showCollect,
    required this.mutating,
    required this.downloading,
    required this.downloadAvailable,
    required this.onShare,
    required this.onCollect,
    required this.onMore,
    required this.onDownloadAll,
  });

  final PlaylistSummary info;
  final bool isInLibrary;
  final bool showCollect;
  final bool mutating;
  final bool downloading;
  final bool downloadAvailable;
  final VoidCallback onShare;
  final VoidCallback onCollect;
  final VoidCallback onMore;
  final VoidCallback onDownloadAll;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (isDesktopFormFactor) {
      return DecoratedBox(
        decoration: CqSquircleDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark
                ? const [
                    Color(0xFF1B2E49),
                    Color(0xFF0D121E),
                    Color(0xFF06070A),
                  ]
                : const [
                    Color(0xFFD3E8FF),
                    Color(0xFFEDF4FF),
                    Color(0xFFFFFFFF),
                  ],
            stops: isDark ? const [0, 0.55, 1] : const [0, 0.62, 1],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, kToolbarHeight + 8, 24, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  decoration: CqSquircleDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? .35 : .18,
                        ),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Artwork(
                    url: info.coverUrl,
                    size: 120,
                    borderRadius: 18,
                  ),
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (info.subtitle?.trim().isNotEmpty == true)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            info.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _HeroPillAction(
                            icon: Icons.share_rounded,
                            label: '分享',
                            onTap: onShare,
                          ),
                          if (showCollect) ...[
                            const SizedBox(width: 10),
                            _HeroPillAction(
                              icon: isInLibrary
                                  ? Icons.bookmark_added_rounded
                                  : Icons.bookmark_add_outlined,
                              label: mutating
                                  ? '请稍候'
                                  : (isInLibrary ? '已收藏' : '收藏'),
                              onTap: isInLibrary ? onMore : onCollect,
                            ),
                          ],
                          const SizedBox(width: 10),
                          _HeroPillAction(
                            icon: downloading
                                ? Icons.downloading_rounded
                                : Icons.download_rounded,
                            label: downloading ? '下载中' : '下载',
                            onTap: downloadAvailable && !downloading
                                ? onDownloadAll
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: CqSquircleDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [Color(0xFF1B2E49), Color(0xFF0D121E), Color(0xFF06070A)]
              : const [Color(0xFFD3E8FF), Color(0xFFEDF4FF), Color(0xFFFFFFFF)],
          stops: isDark ? const [0, 0.55, 1] : const [0, 0.62, 1],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, kToolbarHeight + 2, 24, 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                decoration: CqSquircleDecoration(
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? .35 : .18),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Artwork(url: info.coverUrl, size: 132, borderRadius: 26),
              ),
              const SizedBox(height: 10),
              Text(
                info.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  height: 1.2,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              if (info.subtitle?.trim().isNotEmpty == true)
                Text(
                  info.subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              const SizedBox(height: 6),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _HeroCircleAction(
                    icon: Icons.share_rounded,
                    label: '分享',
                    onTap: onShare,
                  ),
                  if (showCollect) ...[
                    const SizedBox(width: 24),
                    _HeroCircleAction(
                      icon: isInLibrary
                          ? Icons.bookmark_added_rounded
                          : Icons.bookmark_add_outlined,
                      label: mutating ? '请稍候' : (isInLibrary ? '已收藏' : '收藏'),
                      onTap: isInLibrary ? onMore : onCollect,
                    ),
                  ],
                  const SizedBox(width: 24),
                  _HeroCircleAction(
                    icon: downloading
                        ? Icons.downloading_rounded
                        : Icons.download_rounded,
                    label: downloading ? '下载中' : '下载',
                    onTap: downloadAvailable && !downloading
                        ? onDownloadAll
                        : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCircleAction extends StatelessWidget {
  const _HeroCircleAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onTap != null;
    final fg = enabled
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: .38);

    return Opacity(
      opacity: enabled ? 1 : .55,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: isDark
                ? Colors.white.withValues(alpha: .10)
                : Colors.white.withValues(alpha: .78),
            shape: const CircleBorder(),
            elevation: 0,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              mouseCursor: enabled
                  ? SystemMouseCursors.click
                  : SystemMouseCursors.basic,
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Icon(icon, size: 22, color: fg),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: enabled
                  ? colorScheme.onSurfaceVariant
                  : colorScheme.onSurfaceVariant.withValues(alpha: .5),
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPillAction extends StatelessWidget {
  const _HeroPillAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = onTap != null;
    final fg = enabled
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: .38);

    return Opacity(
      opacity: enabled ? 1 : .55,
      child: Material(
        color: isDark
            ? Colors.white.withValues(alpha: .10)
            : Colors.white.withValues(alpha: .78),
        borderRadius: BorderRadius.circular(20),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          mouseCursor: enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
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

class _PlaylistDetailSkeleton extends StatelessWidget {
  const _PlaylistDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 118),
      sliver: SliverList.list(
        children: [
          Row(
            children: [
              const _SkeletonBox(width: 108, height: 18, radius: 7),
              const Spacer(),
              _SkeletonBox(width: 104, height: 40, radius: 20),
            ],
          ),
          const SizedBox(height: 20),
          for (var index = 0; index < 10; index++) ...[
            const _PlaylistSkeletonSongRow(),
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}

class _PlaylistSkeletonSongRow extends StatelessWidget {
  const _PlaylistSkeletonSongRow();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        _SkeletonBox(width: 50, height: 50, radius: 9),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SkeletonBox(width: double.infinity, height: 16, radius: 6),
              SizedBox(height: 8),
              _SkeletonBox(width: 142, height: 14, radius: 6),
            ],
          ),
        ),
        SizedBox(width: 12),
        _SkeletonBox(width: 38, height: 14, radius: 6),
        SizedBox(width: 18),
        _SkeletonBox(width: 24, height: 24, radius: 12),
      ],
    );
  }
}

class _SkeletonBox extends StatelessWidget {
  const _SkeletonBox({
    required this.width,
    required this.height,
    required this.radius,
  });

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

@visibleForTesting
class StickyHeaderDelegate extends SliverPersistentHeaderDelegate {
  StickyHeaderDelegate({
    required this.height,
    this.child,
    this.builder,
    this.scrollController,
    this.heroExpandedHeight,
  }) : assert(
         child != null || builder != null,
         'Either child or builder must be provided',
       );

  final double height;
  final Widget? child;
  final Widget Function(BuildContext context, double topRadius)? builder;
  final ScrollController? scrollController;
  final double? heroExpandedHeight;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  double _computeTopRadius() {
    return 0.0;
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    if (builder != null) {
      if (scrollController != null) {
        return AnimatedBuilder(
          animation: scrollController!,
          builder: (context, _) {
            final radius = _computeTopRadius();
            return SizedBox.expand(child: builder!(context, radius));
          },
        );
      }
      final radius = _computeTopRadius();
      return SizedBox.expand(child: builder!(context, radius));
    }
    return SizedBox.expand(child: child!);
  }

  @override
  bool shouldRebuild(covariant StickyHeaderDelegate oldDelegate) {
    return oldDelegate.height != height ||
        oldDelegate.child != child ||
        oldDelegate.builder != builder ||
        oldDelegate.scrollController != scrollController ||
        oldDelegate.heroExpandedHeight != heroExpandedHeight;
  }
}

typedef _StickyHeaderDelegate = StickyHeaderDelegate;

@visibleForTesting
class ListStickyBar extends StatelessWidget {
  const ListStickyBar({
    super.key,
    required this.selecting,
    required this.selectedCount,
    required this.allSelected,
    required this.onToggleSelectAll,
    required this.onDone,
    required this.title,
    required this.subtitle,
    required this.canPlay,
    required this.onPlay,
    required this.onSearch,
    required this.onSort,
    required this.selectEnabled,
    required this.onSelect,
    this.starting = false,
    this.flatTop = false,
    this.topRadiusOverride,
    this.showSelect = true,
  });

  final bool selecting;
  final int selectedCount;
  final bool allSelected;
  final VoidCallback? onToggleSelectAll;
  final VoidCallback onDone;
  final String title;
  final String subtitle;
  final bool canPlay;

  final bool starting;

  final VoidCallback onPlay;
  final VoidCallback onSearch;
  final VoidCallback onSort;
  final bool selectEnabled;
  final VoidCallback onSelect;
  final bool flatTop;
  final double? topRadiusOverride;

  final bool showSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final effectiveRadius =
        (topRadiusOverride ?? (flatTop ? 0.0 : AppRadius.lg)).clamp(
          0.0,
          AppRadius.lg,
        );
    final cool = ThemeController.instance.isCoolQuack;

    final bar = Container(
      decoration: CqSquircleDecoration(
        color: cool ? Colors.transparent : colorScheme.surface,
        borderRadius: effectiveRadius <= 0
            ? BorderRadius.zero
            : BorderRadius.vertical(top: Radius.circular(effectiveRadius)),
        boxShadow: cool || effectiveRadius <= 0
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? .25 : .07),
                  blurRadius: 12,
                  offset: const Offset(0, -4),
                ),
              ],
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),

      child: selecting
          ? Row(
              children: [
                MusicCircleCheckbox(
                  value: allSelected,
                  onChanged: onToggleSelectAll == null
                      ? null
                      : (_) => onToggleSelectAll!(),
                ),
                const SizedBox(width: 8),
                Text(
                  '全选',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '已选 $selectedCount 首',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Material(
                  color: colorScheme.primary.withValues(
                    alpha: isDark ? .22 : .12,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onDone,
                    mouseCursor: SystemMouseCursors.click,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.center,
                      child: Text(
                        '完成',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Material(
                  color: canPlay && !starting
                      ? colorScheme.primary
                      : colorScheme.primary.withValues(alpha: .38),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: canPlay && !starting ? onPlay : null,
                    mouseCursor: canPlay && !starting
                        ? SystemMouseCursors.click
                        : SystemMouseCursors.basic,
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: 40,
                      child: Center(
                        child: starting
                            ? const SizedBox.square(
                                dimension: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.play_arrow_rounded,
                                size: 24,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          fontSize: 11.5,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StickyHeaderIconButton(
                  icon: Icons.search_rounded,
                  tooltip: '搜索',
                  onTap: onSearch,
                ),
                const SizedBox(width: 8),
                _StickyHeaderIconButton(
                  icon: Icons.sort_rounded,
                  tooltip: '排序',
                  onTap: onSort,
                ),
                if (showSelect) ...[
                  const SizedBox(width: 8),
                  _StickyHeaderIconButton(
                    icon: Icons.checklist_rounded,
                    tooltip: '多选',
                    onTap: selectEnabled ? onSelect : null,
                  ),
                ],
              ],
            ),
    );
    if (cool) {
      return CoolFrostedBar(radius: effectiveRadius, child: bar);
    }
    return bar;
  }
}

class _StickyHeaderIconButton extends StatelessWidget {
  const _StickyHeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? Colors.white.withValues(alpha: .08)
        : Colors.black.withValues(alpha: .04);
    final iconColor = onTap == null
        ? colorScheme.onSurface.withValues(alpha: .38)
        : colorScheme.onSurface;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bgColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          mouseCursor: onTap != null
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: 36,
            child: Center(child: Icon(icon, size: 20, color: iconColor)),
          ),
        ),
      ),
    );
  }
}

class _SearchEmpty extends StatelessWidget {
  const _SearchEmpty();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 40, 18, 160),
      child: Column(
        children: [
          Icon(
            Icons.search_off_rounded,
            size: 48,
            color: colorScheme.onSurfaceVariant.withValues(alpha: .5),
          ),
          const SizedBox(height: 12),
          Text(
            '没有找到匹配的歌曲',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter({
    required this.hasMore,
    required this.isLoading,
    required this.errorMessage,
    required this.onRetry,
  });

  final bool hasMore;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 118),
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('加载失败，点击重试'),
          ),
        ),
      );
    }

    if (isLoading) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(18, 14, 18, 118),
        child: Center(
          child: SizedBox.square(
            dimension: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 118),
      child: Center(
        child: Text(
          hasMore ? '继续下滑加载更多' : '已加载全部',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    super.key,
    required this.song,
    required this.player,
    required this.unavailable,
    required this.canDelete,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onAddToPlaylist,
    required this.onDelete,
    required this.onViewArtist,
  });

  final Song song;
  final PlayerController player;

  final bool unavailable;
  final bool canDelete;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onDelete;
  final VoidCallback onViewArtist;

  @override
  Widget build(BuildContext context) {
    return AppSongRow(
      song: song,
      player: player,
      unavailable: unavailable,
      onTap: onTap,
      onLongPress: selecting ? null : () => _showMenu(context),
      excludeSemantics: isDesktopPlatform,
      highlighted: selecting && selected,
      leading: selecting
          ? MusicCircleCheckbox(
              value: selected,
              onChanged: unavailable ? null : (_) => onTap(),
            )
          : null,
      trailing: selecting || unavailable
          ? const []
          : [AppSongRowMenuButton(onPressed: () => _showMenu(context))],
    );
  }

  void _showMenu(BuildContext context) {
    showSongActionSheet(
      context: context,
      song: song,
      actions: [
        SongSheetAction(
          icon: Icons.queue_music_rounded,
          title: '下一首播放',
          onTap: () => addSongToQueueWithFeedback(
            context: context,
            player: player,
            song: song,
          ),
        ),
        SongSheetAction(
          icon: Icons.playlist_add_rounded,
          title: '添加到歌单',
          onTap: onAddToPlaylist,
        ),
        SongSheetAction(
          icon: Icons.person_rounded,
          title: '查看歌手',
          onTap: onViewArtist,
        ),
        if (canDelete)
          SongSheetAction(
            icon: Icons.delete_outline_rounded,
            title: '从歌单删除',
            danger: true,
            onTap: onDelete,
          ),
        if (player.downloadController != null)
          SongSheetAction(
            icon: player.downloadController!.isDownloaded(song)
                ? Icons.download_done_rounded
                : Icons.download_rounded,
            title: player.downloadController!.isDownloaded(song) ? '已下载' : '下载',
            onTap: () =>
                player.downloadController!.download(song, player.audioQuality),
          ),
      ],
    );
  }
}

typedef _DesktopSongTableHeader = DesktopSongTableHeader;
typedef _DesktopSongTableRow = DesktopSongTableRow;

class _DetailError extends StatelessWidget {
  const _DetailError({
    required this.title,
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline_rounded, size: 42),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 16),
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

enum _SongSortMode { defaultOrder, byTitle, byArtist, byAlbum }

class _SortOptionTile extends StatelessWidget {
  const _SortOptionTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: selected ? colorScheme.primary : null,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_rounded, size: 20, color: colorScheme.primary),
          ],
        ),
      ),
    );
  }
}
