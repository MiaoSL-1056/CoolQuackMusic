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
import 'package:shiyin_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';
/// 歌单排序模式。
enum _PlaylistSortMode { defaultOrder, byName, bySongCount, byCreatedTime }

/// 本页的两个落点（曲库 / 我的 共用同一页面）。
enum LibraryFocus {
  /// 账号与快捷入口（「我的」目的地）。
  overview,

  /// 歌单分组（「曲库」目的地）。
  playlists,
}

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

  /// 进入本页时的落点：曲库=歌单分组，我的=账号/入口网格。
  final LibraryFocus initialFocus;

  /// 壳层固定标题/设置时隐藏页内标题行。
  final bool fixedHeaderInShell;

  @override
  State<LibraryPage> createState() => LibraryPageState();
}

class LibraryPageState extends State<LibraryPage> {
  final ScrollController _scrollController = ScrollController();

  /// 是否已滚动（供车机顶栏点中当前「我的」时判断）。
  bool get isScrolled =>
      _scrollController.hasClients && _scrollController.offset > 8.0;

  /// 车机顶栏点中当前「我的」时回到顶部（无刷新）。
  /// 未滚动时直接返回，避免无意义动画。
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
    } catch (_) {
      // 滚动中页面已销毁时忽略。
    }
  }

  /// 当前账号身份（null = 未登录）：只用于识别「换人了」。
  String? _accountUid;

  /// 分组折叠状态的记忆（issue #43）：设备级持久化，冷启动读回上次状态。
  late final LibrarySectionController _sections;

  /// 曲库 / 我的 两个一级目的地共用本页：进入时滚到对应落点。
  final GlobalKey _quickGridKey = GlobalKey();
  final GlobalKey _groupsKey = GlobalKey();

  Future<void> applyFocus(LibraryFocus focus) async {
    // 等首帧布局完成再滚，避免 getOffsetToReveal 在未布局时报错。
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

  /// 切号/登出后退出多选。
  ///
  /// 选中集合存的是**上一个账号**的歌单 ID：切号后它们在新账号的列表里解析
  /// 不出对象（[_deleteSelected] 拿到空 targets 直接 return），界面却还显示
  /// 「已选 N 项」——用户点删除毫无反应、也没有任何提示。多选是「当前这一屏
  /// 的操作」，换人即失效。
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
  // 歌单排序模式
  _PlaylistSortMode _sortMode = _PlaylistSortMode.defaultOrder;

  // 多选管理状态（存歌单 ID 而非下标：列表会因 auth 通知重排/重建，
  // 下标会被后台重排静默映射到别的歌单，导致误删）。
  bool _multiSelectMode = false;
  final Set<String> _selectedIds = {};
  String _selectedSection = 'created'; // 'created' | 'collected' | 'albums'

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

  /// 打开云盘页（快捷网格卡片与底部折叠分组共用）。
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

  /// M3 分区列表：每个分组 = 一个 filled 卡片容器（group container），
  /// 组头用 ListTile（图标 + 标题 + 尾部动作），展开后列出内容。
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
                  leading: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                  title: Text('$title${count > 0 ? '  $count' : ''}'),
                  onTap: onToggle,
                  trailing: trailingActions.isEmpty
                      ? null
                      : Row(mainAxisSize: MainAxisSize.min, children: trailingActions),
                ),
                if (expanded) ...[
                  const Divider(height: 1),
                  Padding(padding: const EdgeInsets.all(12), child: child),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return [
      // 云盘放在「我创建的歌单」上方。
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
        onToggle: () => _sections.setCreatedExpanded(!_sections.createdExpanded),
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
                    onLongPress: (playlist) => _enterMultiSelect('created', playlist),
                  )),
      ),
      group(
        key: const ValueKey('m3_group_collected'),
        title: '我收藏的歌单',
        count: collected.length,
        expanded: _sections.collectedExpanded,
        onToggle: () => _sections.setCollectedExpanded(!_sections.collectedExpanded),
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
          onToggle: () => _sections.setAlbumsExpanded(!_sections.albumsExpanded),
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
      // 输入型弹窗不允许点遮罩关闭：误触会丢掉已输入的歌单名；
      // 纯确认型弹窗（playlist_detail 的 _confirm）保持可点遮罩取消。
      barrierDismissible: false,
      barrierColor: AppDialogStyle.barrierColor(),
      // Dialog 内部已按 viewInsets + insetPadding 避让键盘（与删除确认
      // 弹窗同写法），外层禁止再包 AnimatedPadding：双倍吃掉垂直空间后
      // 内容 Column 约束只剩几十 px，按钮溢出画到白卡外面（键盘弹起必现）。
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
                  style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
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
                            color: colorScheme.outlineVariant
                                .withValues(alpha: .3),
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
    // 按当前列表把 ID 解析回对象；列表已刷新导致条目消失时跳过。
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
    // 确认弹窗是 await 点：期间可能切号（面板/登录页入口都在别处）。
    // 换人后这些 id 属于上一个账号，绝不能拿新会话去删——_playlistListId
    // 会把 `collection_3_{uid}_{listid}_0` 剥成裸数字，最坏命中新账号同号歌单。
    if (!mounted || widget.auth.currentUserId != _accountUid) {
      if (mounted) {
        // 静默 return 会让用户以为「删除键坏了」，给一句明确反馈。
        Toast.info('账号已切换，已取消本次删除');
      }
      return;
    }

    // 逐个删除并统计：批量操作部分失败必须可见，否则用户会误以为全部删掉了。
    var deleted = 0;
    var failed = 0;
    String? firstError;
    for (final playlist in targets) {
      try {
        await widget.auth.deleteOrUncollectPlaylist(playlist);
        // deleteOrUncollectPlaylist 内部经 _run 执行：API 失败只写
        // errorMessage 不抛出（_run 每次开头会清空它），因此它是唯一
        // 可靠的成败信号；同步守卫（系统歌单/缺 listid）才会走 catch。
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
    // —— M3「我的」页 ——
    // 旧实现：Stack + 左上角大字标题 + 设置图标散在行内，内容满宽铺开。
    // 新实现用 M3 large app bar 语义：标题区（headline）独立一行、
    // 动作收进 AppBar 动作位（最多 2 个），内容限宽 1200 并留 expanded
    // 边距；分区标题与卡片均由主题里的 M3 组件语义驱动。
    final hasGlobalBackground =
        widget.theme.backgroundEnabled &&
        widget.theme.backgroundImagePath != null;
    return Scaffold(
      // 启用自定义背景或 CoolQuack 液态玻璃主题时透明。
      backgroundColor: widget.theme.isCoolQuack || hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 设计稿我的页：[50,49] 标题「我的」30px / w500 / onSurface。
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 8, 12),
              // 与首页一致：壳层固定标题+设置时只保留占位。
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
                          // 2. 用户资料头部（M3 filled card 形态）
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
                                    child: _UserProfileHeader(auth: widget.auth),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // 3. M3 四大入口：2×2 的 filled card 网格
                          //（我喜欢 / 最近播放 / 本地音乐 / 已下载）。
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
                                    : () => _openPlaylist(widget.auth.likedPlaylist!),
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
                                onOpenDownloads: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => DownloadedSongsPage(
                                      api: widget.api,
                                      auth: widget.auth,
                                      player: widget.player,
                                      downloads: widget.downloads,
                                    ),
                                  ),
                                ),
                                onOpenCloud: widget.theme.libraryCloudInQuickGrid
                                    ? _openCloudDrive
                                    : null,
                              ),
                            ),
                          ),
                          const SliverToBoxAdapter(child: SizedBox(height: 8)),
                          // 4–7. 分区列表（创建 / 收藏 / 专辑 / 云盘）
                          SliverMainAxisGroup(
                            key: _groupsKey,
                            slivers: _buildSections(
                              context,
                              created: sortedCreated,
                              collected: sortedCollected,
                              albums: sortedAlbums,
                            ),
                          ),
                          // 导航栏留白
                          const SliverToBoxAdapter(child: SizedBox(height: 120)),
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
// --- 1. 用户资料头部 (User Profile Header) ---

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
    final vipLabel = vipInfo?.activeVip?.typeLabel ?? 'VIP';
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
                        color: Colors.black.withValues(alpha: isDark ? .35 : .08),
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
                          // 54dp 圆形头像按档位解码（桌面 1.5x 档 /
                          // 移动 2x 档，见 decodeSizeFor），避免整图解码白占内存。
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
                // 边框环必须叠在头像之上：画在底层装饰上时头像作为 child
                // 会铺满整个圆，把边框内半圈盖住。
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
                    // 名字右侧不再显示「概念版VIP」徽标。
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
                            : colorScheme.onSurfaceVariant.withValues(alpha: .45),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        hasVip && expiry != null ? expiry : (auth.isLoggedIn ? '已登录' : '未登录'),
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

class _VipBadge extends StatelessWidget {
  const _VipBadge({required this.label, required this.isDark});

  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    // 清新淡雅的香槟金配色，避免土黄/亮金
    final bgGradient = isDark
        ? null
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFFF9E8), Color(0xFFFFECB8)],
          );
    final bgColor = isDark ? const Color(0xFF3E3522) : null;
    final borderColor = isDark
        ? const Color(0xFFFFE2A6).withValues(alpha: .32)
        : const Color(0xFFEAD9AE);
    final textColor = isDark ? const Color(0xFFFFE2A6) : const Color(0xFF7A5D2E);
    final iconColor = isDark ? const Color(0xFFFFD68A) : const Color(0xFFC2984A);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: CqSquircleDecoration(
        gradient: bgGradient,
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.diamond_rounded, size: 11, color: iconColor),
          const SizedBox(width: 3.5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: textColor,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

// --- 2. 同款 2x2 核心功能卡片网格 (2x2 Quick Grid) ---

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

  /// null = 云盘入口不在快捷网格（默认，留在页面底部的折叠分组里）。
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
        // 本地 / 下载（/ 云盘）一排。
        //
        // 云盘入口在这里时才是三列：手机宽度下横排 44px 图标 + 文字每格只剩
        // 约 30px，必溢出，所以三列改用 compact 竖排卡片（issue #45 口径）；
        // 云盘不在快捷区（默认）时回到改动前的两列横排卡片，间距也从 10 还原
        // 成 12——「默认还是原来的样子」不只是位置，还有这张卡片的形态。
        Row(
          children: [
            Expanded(
              child: AnimatedBuilder(
                animation: localMusic,
                builder: (context, _) => _QuickHubTile(
                  compact: onOpenCloud != null,
                  // 软盘图标表示本地存储。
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
                  // 向下箭头 + 横线表示下载。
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

  /// 可选的 CoolQuack 图标覆盖（如「已下载」用 downloaded 素材）。
  final CqIconKind? cqIcon;
  final String title;
  final String subtitle;
  /// 旧的多色渐变已取消（图标颜色「归一」）：统一由主题的
  /// secondaryContainer / onSecondaryContainer 承担。
  final List<Color>? gradientColors;
  final VoidCallback? onTap;

  /// 三列紧凑形态（issue #45）：图标在上、文字在下。
  /// 默认的横向形态在 1/3 屏宽下放不下 44px 图标 + 标题 + 副标题。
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
    // 归一：卡片底色走主题色阶（悬停升一级），不再用写死的白/黑透明。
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
              // 紧凑三列只在小宽度下竖排；宽窗（桌面「我的」页）每格仍有
              // 200px+，继续竖排会显得空，回退横向布局。
              final useCompactLayout =
                  widget.compact && constraints.maxWidth < 200;
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              return AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                // 两行文字（标题 15 + 副标题 11.5）在大字号下会超过写死的 68：
                // 「特大」(1.2) 实测溢出 3.2px，车机模式补档后同样会撞上。
                // 42 × 字号 + 20 内边距在 1.0 时仍取 68，字号变大才真正长高。
                // 紧凑形态多一个图标行，基准高度另算（同理随字号增长）。
                // 高度跟随字号线性增长并留 8dp 余量（曾在大字号/车机下溢出）。
                // 高度保证内部图标块（56）呈正方形并留出上下内边距。
                height: useCompactLayout
                    ? math.max(104.0, 56.0 * textScale + 56.0)
                    : math.max(84.0, 48.0 * textScale + 34.0),
                padding: useCompactLayout
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
                    : const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                decoration: ShapeDecoration(
                  color: cardBgColor,
                  // 连续曲率圆角，与内部图标块同心。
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
    // 云盘入口：白色底 + 主题色云，云朵放大。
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
    // CoolQuack 主题：我的页四个入口直接用原始鸭子图（不抠图），
    // 其余入口保持 Material 图标。图标容器不再带阴影（两个主题都去掉）。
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
        // 归一：不再每格一个饱和渐变，统一 secondaryContainer 底 +
        // onSecondaryContainer 图标色（深浅色主题自动一致）；无阴影。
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
          // 与外层圆角同心：22 - 10(内边距) = 12。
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

// --- 3. 折叠分组组件 (Collapsible Section) ---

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
              Icon(
                Icons.check_rounded,
                size: 20,
                color: colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}

// --- 5. 云盘独立列表项组件 (Cloud Drive Section Item) ---

/// 「我的云盘」折叠分组里的入口卡片（云盘入口的默认位置）。
///
/// issue #45 曾把这个入口前移到顶部快捷网格；现在改为设置项
/// （`ThemeController.libraryCloudInQuickGrid`），默认仍回到这里。
class _CloudDriveSectionItem extends StatelessWidget {
  const _CloudDriveSectionItem({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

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

// --- 6. 多选模式操作栏 (Multi-Select Bar) ---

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
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: selectedCount > 0 ? onDelete : null,
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('删除'),
            style: FilledButton.styleFrom(
              foregroundColor: colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }
}

// --- 7. 空态提示组件 (Empty Group) ---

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

// --- 8. 歌单卡片分组 (Playlist Group) ---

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
              selected: multiSelectMode && selectedIds.contains(playlists[i].id),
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
              selected: multiSelectMode && selectedIds.contains(playlists[i].id),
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

// --- 9. 歌单列表单项 (Playlist Row) ---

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

// --- 10. 创建歌单 Dialog（与删除确认弹窗同语言：18 圆角居中 + 双药丸按钮）---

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

  /// 弹窗结局一次性消费标记：键盘 submit 与「创建/取消」按钮多入口，先到
  /// 的 pop 之后弹窗进入退出动画，迟到的第二次提交会把弹窗之下的路由顺带
  /// pop 掉（或触发两次创建回调），首点后短路。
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
              // 常态浅灰描边保证盒子结构可见；聚焦时染主题色，
              // 与搜索胶囊的聚焦细边框同语言。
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
                // 计数器直接隐藏（参考 QQ 样式：只留盒内 hint）；
                // maxLength 仍硬限制 40 字。
                counterText: '',
                // 全局 InputDecorationTheme 是 filled 白底，盖住外层灰底圆角盒
                // 还会露出白色直角（四个角花的元凶），必须显式关掉。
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
