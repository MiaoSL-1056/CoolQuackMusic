import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../widgets/liquid_glass_ui.dart';
import '../design_tokens.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../models/music_models.dart';
import '../../services/music_api.dart';
import '../widgets/app_dialog.dart';
import '../widgets/account_switcher_sheet.dart';
import '../widgets/artwork.dart';
import '../widgets/toast.dart';
import 'cloud_drive_page.dart';
import 'downloaded_songs_page.dart';
import 'library_section_controller.dart';
import 'playback_history_page.dart';
import 'playlist_detail_page.dart';
import 'settings_page.dart';
import 'local_songs_page.dart';
import '../../controllers/local_music_controller.dart';
import '../../core/pinyin_utils.dart';
import '../theme/coolquack_ui.dart';
import '../theme/squircle.dart';

import '../cool/cool_sheet.dart';

enum _PlaylistSortMode { defaultOrder, byName, bySongCount, byCreatedTime }

enum LibraryFocus { overview, playlists }

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.downloads,
    required this.theme,
    required this.localMusic,
    this.initialFocus = LibraryFocus.overview,
    this.fixedHeaderInShell = false,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final DownloadController downloads;
  final ThemeController theme;
  final LocalMusicController localMusic;

  final LibraryFocus initialFocus;

  final bool fixedHeaderInShell;

  @override
  State<LibraryPage> createState() => LibraryPageState();
}

class LibraryPageState extends State<LibraryPage> {
  final ScrollController _scrollController = ScrollController();

  bool get isScrolled =>
      _scrollController.hasClients && _scrollController.offset > 8.0;

  Future<void> scrollToTop() async {
    if (!isScrolled) {
      return;
    }
    try {
      await _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    } catch (_) {}
  }

  String? _accountUid;

  late final LibrarySectionController _sections;

  final GlobalKey _quickGridKey = GlobalKey();
  final GlobalKey _groupsKey = GlobalKey();

  Future<void> applyFocus(LibraryFocus focus) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final target = focus == LibraryFocus.playlists ? _groupsKey : _quickGridKey;
    final ctx = target.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    _accountUid = widget.auth.currentUserId;
    widget.auth.addListener(_handleAuthIdentityChanged);
    _sections = LibrarySectionController()..addListener(_handleSectionsChanged);
    unawaited(_sections.load());
  }

  @override
  void dispose() {
    widget.auth.removeListener(_handleAuthIdentityChanged);
    _sections.removeListener(_handleSectionsChanged);
    _sections.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleSectionsChanged() {
    if (mounted) setState(() {});
  }

  void _handleAuthIdentityChanged() {
    final uid = widget.auth.currentUserId;
    if (uid == _accountUid) return;
    _accountUid = uid;
    if (!_multiSelectMode && _selectedIds.isEmpty) return;
    if (!mounted) {
      _multiSelectMode = false;
      _selectedIds.clear();
      return;
    }
    _exitMultiSelect();
  }

  _PlaylistSortMode _sortMode = _PlaylistSortMode.defaultOrder;

  bool _multiSelectMode = false;
  final Set<String> _selectedIds = {};
  String _selectedSection = 'created';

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

  void _openCloudDrive() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CloudDrivePage(
          api: widget.api,
          auth: widget.auth,
          player: widget.player,
        ),
      ),
    );
  }

  bool _isLandscape(BuildContext ctx) {
    final size = MediaQuery.sizeOf(ctx);
    return size.width > size.height;
  }

  List<Widget> _buildSections(
    BuildContext context, {
    required List<PlaylistSummary> created,
    required List<PlaylistSummary> collected,
    required List<PlaylistSummary> albums,
  }) {
    final scheme = Theme.of(context).colorScheme;
    Widget group({
      required String title,
      required int count,
      required bool expanded,
      required VoidCallback onToggle,
      required Widget child,
      List<Widget> trailingActions = const [],
      Key? key,
    }) {
      return SliverToBoxAdapter(
        key: key,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Card(
            color: scheme.surfaceContainerLow,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListTile(
                  leading: Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                  ),
                  title: Text('$title${count > 0 ? '  $count' : ''}'),
                  onTap: onToggle,
                  trailing: trailingActions.isEmpty
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: trailingActions,
                        ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.hardEdge,
                  child: expanded
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Divider(height: 1),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: child,
                            ),
                          ],
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return [
      if (!widget.theme.libraryCloudInQuickGrid)
        group(
          key: const ValueKey('m3_group_cloud'),
          title: '我的云盘',
          count: 0,
          expanded: _sections.cloudExpanded,
          onToggle: () => _sections.setCloudExpanded(!_sections.cloudExpanded),
          child: _CloudDriveSectionItem(onTap: _openCloudDrive),
        ),
      group(
        key: const ValueKey('m3_group_created'),
        title: '我创建的歌单',
        count: created.length,
        expanded: _sections.createdExpanded,
        onToggle: () =>
            _sections.setCreatedExpanded(!_sections.createdExpanded),
        trailingActions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '新建歌单',
            onPressed: _showCreatePlaylistDialog,
          ),
          if (created.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.sort),
              tooltip: '排序方式: $_sortModeLabel',
              onPressed: () => _showSortSheet(context),
            ),
        ],
        child: _multiSelectMode && _selectedSection == 'created'
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MultiSelectBar(
                    selectedCount: _selectedIds.length,
                    onCancel: _exitMultiSelect,
                    onDelete: () => _deleteSelected(created),
                  ),
                  _PlaylistGroup(
                    playlists: created,
                    multiSelectMode: true,
                    selectedIds: _selectedIds,
                    onOpen: _openPlaylist,
                    onTapInMultiSelect: _toggleSelected,
                  ),
                ],
              )
            : (created.isEmpty
                  ? const _EmptyGroup()
                  : _PlaylistGroup(
                      playlists: created,
                      onOpen: _openPlaylist,
                      onLongPress: (playlist) =>
                          _enterMultiSelect('created', playlist),
                    )),
      ),
      group(
        key: const ValueKey('m3_group_collected'),
        title: '我收藏的歌单',
        count: collected.length,
        expanded: _sections.collectedExpanded,
        onToggle: () =>
            _sections.setCollectedExpanded(!_sections.collectedExpanded),
        child: collected.isEmpty
            ? const _EmptyGroup()
            : _PlaylistGroup(playlists: collected, onOpen: _openPlaylist),
      ),
      if (albums.isNotEmpty)
        group(
          key: const ValueKey('m3_group_albums'),
          title: '收藏的专辑',
          count: albums.length,
          expanded: _sections.albumsExpanded,
          onToggle: () =>
              _sections.setAlbumsExpanded(!_sections.albumsExpanded),
          child: albums.isEmpty
              ? const _EmptyGroup()
              : _PlaylistGroup(playlists: albums, onOpen: _openPlaylist),
        ),
    ];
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
          cache: widget.player.cacheService,
          localMusic: widget.localMusic,
        ),
      ),
    );
  }

  Future<void> _showCreatePlaylistDialog() async {
    final name = await showDialog<String>(
      context: context,

      barrierDismissible: false,
      barrierColor: AppDialogStyle.barrierColor(),

      builder: (_) => const _CreatePlaylistDialog(),
    );
    if (name == null) return;

    await widget.auth.createPlaylist(name);
    if (!mounted) return;
    if (widget.auth.errorMessage != null) {
      Toast.error('创建失败：${widget.auth.errorMessage}');
    } else {
      Toast.success('歌单已创建');
    }
  }

  List<PlaylistSummary> _sortedPlaylists(List<PlaylistSummary> playlists) {
    switch (_sortMode) {
      case _PlaylistSortMode.byName:
        final sorted = List<PlaylistSummary>.of(playlists);
        sorted.sort((a, b) => PinyinUtils.comparePinyin(a.title, b.title));
        return sorted;
      case _PlaylistSortMode.bySongCount:
        final sorted = List<PlaylistSummary>.of(playlists);
        sorted.sort((a, b) => (b.songCount ?? 0).compareTo(a.songCount ?? 0));
        return sorted;
      case _PlaylistSortMode.byCreatedTime:
      case _PlaylistSortMode.defaultOrder:
        return playlists;
    }
  }

  String get _sortModeLabel {
    return switch (_sortMode) {
      _PlaylistSortMode.defaultOrder => '默认排序',
      _PlaylistSortMode.byName => '按名称',
      _PlaylistSortMode.bySongCount => '按歌曲数',
      _PlaylistSortMode.byCreatedTime => '按创建时间',
    };
  }

  Future<void> _showSortSheet(BuildContext context) async {
    final selected = await showCoolBottomSheet<_PlaylistSortMode>(
      context: context,
      showDragHandle: true,
      backgroundColor: ThemeController.instance.isCoolQuack
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        final options = [
          (_PlaylistSortMode.defaultOrder, '默认排序'),
          (_PlaylistSortMode.byName, '按名称'),
          (_PlaylistSortMode.bySongCount, '按歌曲数'),
          (_PlaylistSortMode.byCreatedTime, '按创建时间'),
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
                  borderRadius: BorderRadius.circular(AppRadius.lg),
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

  void _enterMultiSelect(String section, PlaylistSummary playlist) {
    setState(() {
      _selectedSection = section;
      _multiSelectMode = true;
      _selectedIds
        ..clear()
        ..add(playlist.id);
    });
  }

  void _toggleSelected(PlaylistSummary playlist) {
    setState(() {
      if (_selectedIds.contains(playlist.id)) {
        _selectedIds.remove(playlist.id);
        if (_selectedIds.isEmpty) {
          _multiSelectMode = false;
        }
      } else {
        _selectedIds.add(playlist.id);
      }
    });
  }

  void _exitMultiSelect() {
    setState(() {
      _multiSelectMode = false;
      _selectedIds.clear();
    });
  }

  Future<void> _deleteSelected(List<PlaylistSummary> currentList) async {
    final targets = currentList
        .where((playlist) => _selectedIds.contains(playlist.id))
        .toList();
    if (targets.isEmpty) return;

    final confirmed = await showAppConfirmDialog(
      context,
      title: '删除歌单',
      message: '确定要删除选中的 ${targets.length} 个歌单吗？',
      confirmText: '删除',
    );
    if (confirmed != true) return;

    if (!mounted || widget.auth.currentUserId != _accountUid) {
      if (mounted) {
        Toast.info('账号已切换，已取消本次删除');
      }
      return;
    }

    var deleted = 0;
    var failed = 0;
    String? firstError;
    for (final playlist in targets) {
      try {
        await widget.auth.deleteOrUncollectPlaylist(playlist);

        final error = widget.auth.errorMessage;
        if (error != null) {
          failed++;
          firstError ??= error;
          debugPrint('[library] 歌单删除失败: $error');
        } else {
          deleted++;
        }
      } catch (error) {
        failed++;
        firstError ??= error.toString();
        debugPrint('[library] 歌单删除失败: $error');
      }
    }
    if (!mounted) return;
    if (failed == 0) {
      Toast.success('已删除 ${targets.length} 个歌单');
    } else if (deleted == 0) {
      Toast.error('删除失败：${firstError ?? '未知错误'}');
    } else {
      Toast.info('已删除 $deleted 个歌单，$failed 个失败');
    }
    _exitMultiSelect();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final hasGlobalBackground =
        widget.theme.backgroundEnabled &&
        widget.theme.backgroundImagePath != null;
    return Scaffold(
      backgroundColor: widget.theme.isCoolQuack || hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 8, 12),

              child: widget.fixedHeaderInShell
                  ? const SizedBox(height: 48)
                  : Row(
                      children: [
                        Text(
                          '我的',
                          style: Theme.of(context).textTheme.headlineMedium
                              ?.copyWith(
                                fontSize: 30,
                                fontWeight: FontWeight.w500,
                                color: scheme.onSurface,
                              ),
                        ),
                        const Spacer(),
                        if (!(_isLandscape(context) &&
                            widget.theme.carModeEnabled))
                          IconButton(
                            tooltip: '设置',
                            onPressed: _openSettings,
                            icon: const Icon(Icons.settings_outlined),
                          ),
                      ],
                    ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      widget.auth,
                      widget.downloads,
                      widget.localMusic,
                    ]),
                    builder: (context, _) {
                      final created = widget.auth.createdPlaylists;
                      final collected = widget.auth.collectedPlaylists;
                      final albums = widget.auth.collectedAlbums;
                      final sortedCreated = _sortedPlaylists(created);
                      final sortedCollected = _sortedPlaylists(collected);
                      final sortedAlbums = _sortedPlaylists(albums);

                      return CustomScrollView(
                        controller: _scrollController,
                        slivers: [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => showAccountSwitcherSheet(
                                  context,
                                  widget.auth,
                                  widget.api,
                                ),
                                child: Card(
                                  color: scheme.surfaceContainerHigh,
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: _UserProfileHeader(
                                      auth: widget.auth,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),

                          SliverToBoxAdapter(
                            key: _quickGridKey,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                              child: _LibraryQuickGrid(
                                auth: widget.auth,
                                downloads: widget.downloads,
                                localMusic: widget.localMusic,
                                onOpenLiked: widget.auth.likedPlaylist == null
                                    ? null
                                    : () => _openPlaylist(
                                        widget.auth.likedPlaylist!,
                                      ),
                                onOpenRecent: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => PlaybackHistoryPage(
                                      api: widget.api,
                                      auth: widget.auth,
                                      player: widget.player,
                                    ),
                                  ),
                                ),
                                onOpenLocal: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => LocalSongsPage(
                                      player: widget.player,
                                      auth: widget.auth,
                                      localMusic: widget.localMusic,
                                    ),
                                  ),
                                ),
                                onOpenDownloads: () =>
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => DownloadedSongsPage(
                                          api: widget.api,
                                          auth: widget.auth,
                                          player: widget.player,
                                          downloads: widget.downloads,
                                        ),
                                      ),
                                    ),
                                onOpenCloud:
                                    widget.theme.libraryCloudInQuickGrid
                                    ? _openCloudDrive
                                    : null,
                              ),
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 8)),

                          SliverMainAxisGroup(
                            key: _groupsKey,
                            slivers: _buildSections(
                              context,
                              created: sortedCreated,
                              collected: sortedCollected,
                              albums: sortedAlbums,
                            ),
                          ),

                          const SliverToBoxAdapter(
                            child: SizedBox(height: 120),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserProfileHeader extends StatelessWidget {
  const _UserProfileHeader({required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final profile = auth.profile;
    final vipInfo = auth.vipInfo;
    final hasVip = vipInfo?.hasVip ?? false;
    final expiry = vipInfo?.expiryDisplay;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 54,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: CqSquircleDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? .35 : .08,
                        ),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                ),
                ClipOval(
                  child: profile?.avatarUrl == null
                      ? Center(
                          child: Icon(
                            Icons.person_rounded,
                            color: colorScheme.primary,
                            size: 30,
                          ),
                        )
                      : RetryableNetworkImage(
                          url: profile!.avatarUrl!,
                          fit: BoxFit.cover,

                          cacheWidth: decodeSizeFor(54),
                          cacheHeight: decodeSizeFor(54),
                          errorBuilder: (_, _, _) => Center(
                            child: Icon(
                              Icons.person_rounded,
                              color: colorScheme.primary,
                              size: 30,
                            ),
                          ),
                        ),
                ),

                IgnorePointer(
                  child: DecoratedBox(
                    decoration: CqSquircleDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: .24)
                            : Colors.white.withValues(alpha: .95),
                        width: 1.8,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile?.nickname ?? 'CoolQuack 用户',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 22,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Container(
                      width: 7.5,
                      height: 7.5,
                      decoration: CqSquircleDecoration(
                        shape: BoxShape.circle,
                        color: auth.isLoggedIn
                            ? const Color(0xFF4CAF50)
                            : colorScheme.onSurfaceVariant.withValues(
                                alpha: .45,
                              ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hasVip && expiry != null
                            ? expiry
                            : (auth.isLoggedIn ? '已登录' : '未登录'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryQuickGrid extends StatelessWidget {
  const _LibraryQuickGrid({
    required this.auth,
    required this.downloads,
    required this.localMusic,
    required this.onOpenLiked,
    required this.onOpenRecent,
    required this.onOpenLocal,
    required this.onOpenDownloads,
    required this.onOpenCloud,
  });

  final AuthController auth;
  final DownloadController downloads;
  final LocalMusicController localMusic;
  final VoidCallback? onOpenLiked;
  final VoidCallback onOpenRecent;
  final VoidCallback onOpenLocal;
  final VoidCallback onOpenDownloads;

  final VoidCallback? onOpenCloud;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _QuickHubTile(
                icon: Icons.favorite_rounded,
                cqIcon: CqIconKind.favorite,
                title: '收藏',
                subtitle: '${auth.likedCount} 首',
                gradientColors: null,
                onTap: onOpenLiked,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _QuickHubTile(
                icon: Icons.access_time_filled_rounded,
                cqIcon: CqIconKind.recent,
                title: '最近',
                subtitle: '播放历史',
                gradientColors: null,
                onTap: onOpenRecent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        Row(
          children: [
            Expanded(
              child: AnimatedBuilder(
                animation: localMusic,
                builder: (context, _) => _QuickHubTile(
                  compact: onOpenCloud != null,

                  icon: Icons.save_rounded,
                  cqIcon: CqIconKind.local,
                  title: '本地',
                  subtitle: '${localMusic.songs.length} 首',
                  gradientColors: null,
                  onTap: onOpenLocal,
                ),
              ),
            ),
            SizedBox(width: onOpenCloud != null ? 10 : 12),
            Expanded(
              child: AnimatedBuilder(
                animation: downloads,
                builder: (context, _) => _QuickHubTile(
                  compact: onOpenCloud != null,

                  icon: Icons.download_rounded,
                  cqIcon: CqIconKind.downloaded,
                  title: '已下载',
                  subtitle: '${downloads.downloadedSongs.length} 首',
                  gradientColors: null,
                  onTap: onOpenDownloads,
                ),
              ),
            ),
            if (onOpenCloud != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: _QuickHubTile(
                  compact: true,
                  icon: Icons.cloud_rounded,
                  title: '云盘',
                  subtitle: '云端音乐',
                  gradientColors: null,
                  onTap: onOpenCloud,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _QuickHubTile extends StatefulWidget {
  const _QuickHubTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.gradientColors,
    required this.onTap,
    this.compact = false,
    this.cqIcon,
  });

  final IconData icon;

  final CqIconKind? cqIcon;
  final String title;
  final String subtitle;

  final List<Color>? gradientColors;
  final VoidCallback? onTap;

  final bool compact;

  @override
  State<_QuickHubTile> createState() => _QuickHubTileState();
}

class _QuickHubTileState extends State<_QuickHubTile> {
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final primaryColor = colorScheme.onSecondaryContainer;

    final cardBgColor = _isHovered
        ? colorScheme.surfaceContainerHighest
        : colorScheme.surfaceContainerLow;
    final cardBorderColor = _isHovered
        ? colorScheme.outline
        : colorScheme.outlineVariant;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _isPressed ? 0.95 : (_isHovered ? 1.015 : 1.0),
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final useCompactLayout =
                  widget.compact && constraints.maxWidth < 200;
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              return AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,

                height: useCompactLayout
                    ? math.max(104.0, 56.0 * textScale + 56.0)
                    : math.max(84.0, 48.0 * textScale + 34.0),
                padding: useCompactLayout
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
                    : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: ShapeDecoration(
                  color: cardBgColor,

                  shape: squircle(
                    22,
                    side: BorderSide(color: cardBorderColor, width: 3),
                  ),
                ),
                child: useCompactLayout
                    ? _buildCompactContent(
                        theme,
                        colorScheme,
                        isDark,
                        primaryColor,
                      )
                    : _buildWideContent(
                        theme,
                        colorScheme,
                        isDark,
                        primaryColor,
                      ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildIcon({
    required double size,
    required double radius,
    required double iconSize,
    required bool isDark,
    required Color primaryColor,
    required ColorScheme colorScheme,
  }) {
    if (widget.icon == Icons.cloud_rounded ||
        widget.icon == Icons.cloud_outlined) {
      return Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: Color.alphaBlend(
            colorScheme.primary.withValues(alpha: .16),
            colorScheme.surface,
          ),
          shape: squircle(radius),
        ),
        child: Icon(
          Icons.cloud_outlined,
          color: colorScheme.primary,
          size: size * .78,
        ),
      );
    }

    final cqAsset = ThemeController.instance.isCoolQuack
        ? switch (widget.cqIcon) {
            CqIconKind.favorite => 'lib/assets/coolquack/favorite.png',
            CqIconKind.recent => 'lib/assets/coolquack/recent.png',
            CqIconKind.local => 'lib/assets/coolquack/local.png',
            CqIconKind.downloaded => 'lib/assets/coolquack/downloaded.png',
            _ => null,
          }
        : null;
    if (cqAsset != null) {
      return ClipPath(
        clipper: ShapeBorderClipper(shape: squircle(radius)),
        child: Image.asset(
          cqAsset,
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: colorScheme.secondaryContainer,
        shape: squircle(radius),
      ),
      child: Builder(
        builder: (_) {
          final kind = widget.cqIcon ?? cqKindForIcon(widget.icon);
          if (kind == null) {
            return Icon(
              widget.icon,
              color: colorScheme.onSecondaryContainer,
              size: iconSize,
            );
          }
          return CqIcon(
            kind,
            icon: widget.icon,
            size: iconSize,
            color: colorScheme.onSecondaryContainer,
          );
        },
      ),
    );
  }

  Widget _buildWideContent(
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    Color primaryColor,
  ) {
    return Row(
      children: [
        _buildIcon(
          size: 56,

          radius: 12,
          iconSize: 30,
          isDark: isDark,
          primaryColor: primaryColor,
          colorScheme: colorScheme,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                  letterSpacing: -0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                widget.subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompactContent(
    ThemeData theme,
    ColorScheme colorScheme,
    bool isDark,
    Color primaryColor,
  ) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildIcon(
          size: 40,
          radius: 12,
          iconSize: 22,
          isDark: isDark,
          primaryColor: primaryColor,
          colorScheme: colorScheme,
        ),
        const SizedBox(height: 6),
        Text(
          widget.title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            letterSpacing: -0.2,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 1),
        Text(
          widget.subtitle,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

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
      mouseCursor: SystemMouseCursors.click,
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

class _CloudDriveSectionItem extends StatelessWidget {
  const _CloudDriveSectionItem({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return LiquidGlassCard(
      borderRadius: AppRadius.lg,
      padding: EdgeInsets.zero,
      enableTouchFlex: false,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: CqSquircleDecoration(
                    color: Color.alphaBlend(
                      colorScheme.primary.withValues(alpha: .16),
                      colorScheme.surface,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.cloud_outlined,
                    color: colorScheme.primary,
                    size: 38,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '云盘音乐',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '随时随地，同步云端音乐资产',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: colorScheme.outline,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MultiSelectBar extends StatelessWidget {
  const _MultiSelectBar({
    required this.selectedCount,
    required this.onCancel,
    required this.onDelete,
  });

  final int selectedCount;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: '取消',
            onPressed: onCancel,
            icon: const Icon(Icons.close_rounded),
          ),
          Expanded(
            child: Text(
              '已选中 $selectedCount 项',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: selectedCount > 0 ? onDelete : null,
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('删除'),
            style: FilledButton.styleFrom(foregroundColor: colorScheme.error),
          ),
        ],
      ),
    );
  }
}

class _EmptyGroup extends StatelessWidget {
  const _EmptyGroup();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.library_music_outlined,
              size: 42,
              color: colorScheme.outline,
            ),
            const SizedBox(height: 10),
            Text(
              '这里还没有内容',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistGroup extends StatelessWidget {
  const _PlaylistGroup({
    required this.playlists,
    required this.onOpen,
    this.multiSelectMode = false,
    this.selectedIds = const {},
    this.onLongPress,
    this.onTapInMultiSelect,
  });

  final List<PlaylistSummary> playlists;
  final void Function(PlaylistSummary) onOpen;
  final bool multiSelectMode;
  final Set<String> selectedIds;
  final void Function(PlaylistSummary playlist)? onLongPress;
  final void Function(PlaylistSummary playlist)? onTapInMultiSelect;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 720;
    final isUltraWide = size.width >= 1200;

    if (isWide) {
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: isUltraWide ? 280 : 340,
          mainAxisExtent: 72,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: playlists.length,
        itemBuilder: (context, i) {
          return LiquidGlassCard(
            borderRadius: AppRadius.lg,
            padding: EdgeInsets.zero,
            child: _PlaylistRow(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              playlist: playlists[i],
              selected:
                  multiSelectMode && selectedIds.contains(playlists[i].id),
              multiSelectMode: multiSelectMode,
              onTap: multiSelectMode
                  ? () => onTapInMultiSelect?.call(playlists[i])
                  : () => onOpen(playlists[i]),
              onLongPress: () => onLongPress?.call(playlists[i]),
            ),
          );
        },
      );
    }

    return LiquidGlassCard(
      borderRadius: AppRadius.lg,
      padding: EdgeInsets.zero,
      enableTouchFlex: false,
      child: Column(
        children: [
          for (var i = 0; i < playlists.length; i++) ...[
            _PlaylistRow(
              borderRadius: BorderRadius.circular(AppRadius.md),
              playlist: playlists[i],
              selected:
                  multiSelectMode && selectedIds.contains(playlists[i].id),
              multiSelectMode: multiSelectMode,
              onTap: multiSelectMode
                  ? () => onTapInMultiSelect?.call(playlists[i])
                  : () => onOpen(playlists[i]),
              onLongPress: () => onLongPress?.call(playlists[i]),
            ),
            if (i < playlists.length - 1)
              Divider(
                height: 1,
                indent: 62,
                color: colorScheme.outlineVariant.withValues(alpha: .3),
              ),
          ],
        ],
      ),
    );
  }
}

class _PlaylistRow extends StatefulWidget {
  const _PlaylistRow({
    required this.playlist,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.multiSelectMode = false,
    this.borderRadius,
  });

  final PlaylistSummary playlist;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool multiSelectMode;
  final BorderRadius? borderRadius;

  @override
  State<_PlaylistRow> createState() => _PlaylistRowState();
}

class _PlaylistRowState extends State<_PlaylistRow> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final hoverColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : colorScheme.surfaceContainerHigh;
    final effectiveRadius =
        widget.borderRadius ?? BorderRadius.circular(AppRadius.md);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: CqSquircleDecoration(
          color: _isHovered ? hoverColor : Colors.transparent,
          borderRadius: effectiveRadius,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: effectiveRadius,
            mouseCursor: SystemMouseCursors.click,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  if (widget.multiSelectMode)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 150),
                        child: widget.selected
                            ? Icon(
                                Icons.check_circle_rounded,
                                key: const ValueKey('checked'),
                                size: 26,
                                color: colorScheme.primary,
                              )
                            : Icon(
                                Icons.radio_button_unchecked_rounded,
                                key: const ValueKey('unchecked'),
                                size: 26,
                                color: colorScheme.outline,
                              ),
                      ),
                    )
                  else
                    Artwork(
                      url: widget.playlist.coverUrl,
                      size: 44,
                      borderRadius: 8,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.playlist.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.playlist.songCount == null
                              ? (widget.playlist.subtitle ?? '歌单')
                              : '${widget.playlist.songCount} 首歌',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!widget.multiSelectMode)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: colorScheme.outline,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CreatePlaylistDialog extends StatefulWidget {
  const _CreatePlaylistDialog();

  @override
  State<_CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<_CreatePlaylistDialog> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  var _canSubmit = false;
  var _focused = false;

  var _resolved = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTextChanged);
    _focusNode.addListener(_handleFocusChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTextChanged);
    _focusNode.removeListener(_handleFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChanged() {
    final focused = _focusNode.hasFocus;
    if (focused != _focused && mounted) {
      setState(() => _focused = focused);
    }
  }

  void _handleTextChanged() {
    final canSubmit = _controller.text.trim().isNotEmpty;
    if (canSubmit != _canSubmit && mounted) {
      setState(() => _canSubmit = canSubmit);
    }
  }

  void _submit([String? value]) {
    final trimmed = (value ?? _controller.text).trim();
    if (trimmed.isEmpty) return;
    _close(trimmed);
  }

  void _close([String? value]) {
    if (_resolved) return;
    _resolved = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppDialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppDialogTitle('创建歌单'),
          const SizedBox(height: 16),
          Container(
            decoration: CqSquircleDecoration(
              color: isDark
                  ? colorScheme.surfaceContainerHighest
                  : const Color(0xFFF7F8FA),
              borderRadius: BorderRadius.circular(12),

              border: Border.all(
                color: _focused
                    ? colorScheme.primary.withValues(alpha: 0.6)
                    : (isDark
                          ? colorScheme.outlineVariant.withValues(alpha: 0.5)
                          : const Color(0xFFE2E5EA)),
                width: _focused ? 1.4 : 1,
              ),
            ),
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              autofocus: true,
              maxLength: 40,
              textInputAction: TextInputAction.done,
              textAlignVertical: TextAlignVertical.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                hintText: '请输入歌单名称',
                hintStyle: TextStyle(
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                ),

                counterText: '',

                filled: false,
                fillColor: Colors.transparent,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 13,
                ),
              ),
              onSubmitted: _submit,
            ),
          ),
          const SizedBox(height: 20),
          AppDialogPillActions(
            confirmText: '创建',
            confirmEnabled: _canSubmit,
            onCancel: () => _close(),
            onConfirm: _submit,
          ),
        ],
      ),
    );
  }
}
