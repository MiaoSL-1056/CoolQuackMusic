import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        ValueListenable,
        defaultTargetPlatform,
        visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../player/bilibili_download.dart';
import '../../controllers/player_controller.dart';
import '../../models/music_models.dart';
import '../../services/folder_launcher.dart';
import '../../services/music_api.dart';
import '../form_factor.dart';
import '../widgets/app_song_row.dart';
import '../widgets/app_dialog.dart';
import '../widgets/artwork.dart';
import '../widgets/audio_quality_badge.dart';
import '../widgets/desktop_song_table_row.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_action_sheets.dart';
import '../widgets/toast.dart';
import '../adaptive_layout.dart';
import '../player/song_tap_handler.dart';
import 'artist_detail_page.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

import '../cool/cool_sheet.dart';

class DownloadedSongsPage extends StatefulWidget {
  const DownloadedSongsPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.downloads,
    this.activationRevision,
    this.isActive,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final DownloadController downloads;

  final ValueListenable<int>? activationRevision;

  final bool Function()? isActive;

  @override
  State<DownloadedSongsPage> createState() => _DownloadedSongsPageState();
}

class _DownloadedSongsPageState extends State<DownloadedSongsPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _reconciling = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) => _reconcileOnOpen());

    widget.activationRevision?.addListener(_onActivationRevision);
  }

  @override
  void dispose() {
    widget.activationRevision?.removeListener(_onActivationRevision);
    _tabController.dispose();
    super.dispose();
  }

  void _onActivationRevision() {
    if (widget.isActive?.call() ?? false) {
      _reconcileOnOpen();
    }
  }

  Future<void> _reconcileOnOpen() async {
    if (_reconciling) return;
    _reconciling = true;
    try {
      final removed = await widget.downloads.reconcileDownloads();
      if (removed > 0 && mounted) {
        Toast.show('检测到 $removed 首下载文件已被移动或删除，已从下载列表移除');
      }
    } finally {
      _reconciling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('已下载'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: '已下载'),
            Tab(text: '视频'),
          ],
        ),
      ),
      body: AdaptiveContentPadding(
        child: Stack(
          children: [
            TabBarView(
              controller: _tabController,
              children: [
                _DownloadedList(
                  api: widget.api,
                  auth: widget.auth,
                  player: widget.player,
                  downloads: widget.downloads,
                ),
                _VideoDownloadList(),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.paddingOf(context).bottom + 10,
              child: MiniPlayerSlot(player: widget.player, auth: widget.auth),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadedList extends StatelessWidget {
  const _DownloadedList({
    required this.api,
    required this.auth,
    required this.player,
    required this.downloads,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final DownloadController downloads;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([downloads, player]),
      builder: (context, _) {
        final entries = downloads.downloadEntries;
        final completed = entries
            .where((e) => e.status == DownloadStatus.downloaded)
            .toList();
        final downloading = entries
            .where((e) => e.status == DownloadStatus.downloading)
            .toList();
        final failed = entries
            .where((e) => e.status == DownloadStatus.failed)
            .toList();

        if (entries.isEmpty) {
          return _emptyState(context, '还没有已下载歌曲', '下载歌曲后可离线播放');
        }

        if (isDesktopFormFactor) {
          return _buildDesktopResults(
            context,
            completed: completed,
            downloading: downloading,
            failed: failed,
          );
        }

        return ListView(
          children: [
            if (completed.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                child: Row(
                  children: [
                    Text(
                      '已下载 ${completed.length} 首',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => _confirmClearAll(context),
                      child: const Text('清空全部'),
                    ),
                  ],
                ),
              ),
              ...completed.map(
                (entry) => _DownloadedSongRow(
                  entry: entry,
                  api: api,
                  auth: auth,
                  player: player,
                  downloads: downloads,
                ),
              ),
            ],
            if (downloading.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
                child: Text(
                  '下载中 ${downloading.length} 首',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ...downloading.map((entry) => _DownloadingRow(entry: entry)),
            ],
            if (failed.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
                child: Text(
                  '下载失败 ${failed.length} 首',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
              ...failed.map(
                (entry) => _FailedRow(entry: entry, downloads: downloads),
              ),
            ],

            const SizedBox(height: 84),
          ],
        );
      },
    );
  }

  Widget _buildDesktopResults(
    BuildContext context, {
    required List<DownloadEntry> completed,
    required List<DownloadEntry> downloading,
    required List<DownloadEntry> failed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
            child: Row(
              children: [
                Text(
                  '已下载 ${completed.length} 首',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => _confirmClearAll(context),
                  child: const Text('清空全部'),
                ),
              ],
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: DesktopSongTableStickyHeaderDelegate(
            child: Container(
              color: colorScheme.surface,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: const DesktopSongTableHeader(
                selecting: false,
                allSelected: false,
                onToggleSelectAll: null,
              ),
            ),
          ),
        ),
        SliverFixedExtentList(
          itemExtent: DesktopSongTableRow.rowHeight,
          delegate: SliverChildBuilderDelegate((context, index) {
            final entry = completed[index];
            return DesktopSongTableRow(
              song: entry.song,

              trailingBadge: AudioQualityBadge(quality: entry.quality),
              index: index + 1,
              player: player,
              auth: auth,
              canDelete: false,
              selecting: false,
              selected: false,
              isFocused: false,
              onTap: () {},
              onDoubleTap: () => player.playSong(entry.song),
              onPlay: () => player.playSong(entry.song),
              onAddToPlaylist: () => showAddToPlaylistSheet(
                context: context,
                auth: auth,
                song: entry.song,
              ),
              onDelete: () {},
              onViewArtist: () => _openArtistPage(context, entry.song),
              onMore: () => _showDesktopEntryMenu(context, entry),
              onSecondaryMore: (position) =>
                  _showDesktopEntryMenu(context, entry, anchor: position),
            );
          }, childCount: completed.length),
        ),
        if (downloading.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
              child: Text(
                '下载中 ${downloading.length} 首',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: downloading
                  .map((entry) => _DownloadingRow(entry: entry))
                  .toList(),
            ),
          ),
        ],
        if (failed.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
              child: Text(
                '下载失败 ${failed.length} 首',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: failed
                  .map(
                    (entry) => _FailedRow(entry: entry, downloads: downloads),
                  )
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }

  void _showDesktopEntryMenu(
    BuildContext context,
    DownloadEntry entry, {
    Offset? anchor,
  }) {
    final song = entry.song;
    final filePath = entry.filePath;
    showSongActionSheet(
      context: context,
      song: song,
      anchor: anchor,
      actions: [
        SongSheetAction(
          icon: Icons.delete_outline_rounded,
          title: '删除下载',
          danger: true,
          onTap: () => downloads.deleteDownload(song),
        ),
        if (filePath != null && filePath.isNotEmpty) ...[
          SongSheetAction(
            icon: Icons.folder_open_rounded,
            title: '打开文件夹',
            onTap: () => _openContainingFolder(
              context,
              filePath,
              downloads: downloads,
              song: song,
            ),
          ),
          SongSheetAction(
            icon: Icons.copy_rounded,
            title: '复制文件路径',
            onTap: () {
              Clipboard.setData(ClipboardData(text: filePath));

              Toast.show('路径已复制到剪贴板', type: ToastType.success);
            },
          ),
        ],
      ],
    );
  }

  void _openArtistPage(BuildContext context, Song song) {
    final artist = song.artists.firstWhere(
      (a) => a.name.isNotEmpty,
      orElse: () => const ArtistRef(id: '', name: ''),
    );
    if (artist.name.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtistDetailPage(
          api: api,
          auth: auth,
          artist: artist,
          player: player,
        ),
      ),
    );
  }

  void _confirmClearAll(BuildContext context) {
    unawaited(() async {
      final confirmed = await showAppConfirmDialog(
        context,
        title: '清空全部下载',
        message: '确定要删除所有已下载的歌曲吗？此操作不可撤销。',
        confirmText: '清空',
      );
      if (confirmed) {
        await downloads.clearAllDownloads();
      }
    }());
  }
}

class _DownloadedSongRow extends StatelessWidget {
  const _DownloadedSongRow({
    required this.entry,
    required this.api,
    required this.auth,
    required this.player,
    required this.downloads,
  });

  final DownloadEntry entry;
  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final DownloadController downloads;

  @override
  Widget build(BuildContext context) {
    final song = entry.song;

    void play() {
      if (openPlayerIfSameSong(
        context,
        player: player,
        auth: auth,
        song: song,
      )) {
        return;
      }
      player.playSong(song);
    }

    return AppSongRow(
      song: song,
      player: player,
      onTap: play,
      onLongPress: () => _showActions(context, song),

      showDownloadedBadge: false,
      trailing: [
        AudioQualityBadge(quality: entry.quality),
        AppSongRowMenuButton(onPressed: () => _showActions(context, song)),
      ],
    );
  }

  void _showActions(BuildContext context, Song song) {
    final filePath = entry.filePath;

    showCoolBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('删除下载'),
              onTap: () {
                Navigator.pop(ctx);
                downloads.deleteDownload(song);
              },
            ),
            if (filePath != null && filePath.isNotEmpty) ...[
              ListTile(
                leading: const Icon(Icons.folder_open_rounded),
                title: const Text('打开文件夹'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openContainingFolder(
                    context,
                    filePath,
                    downloads: downloads,
                    song: song,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('复制文件路径'),
                subtitle: Text(
                  filePath,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: filePath));

                  Toast.show('路径已复制到剪贴板', type: ToastType.success);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _openContainingFolder(
  BuildContext context,
  String filePath, {
  required DownloadController downloads,
  required Song song,
}) async {
  var path = filePath;
  if (!File(path).existsSync()) {
    await downloads.reconcileDownloads();
    final refreshed = downloads.entryFor(song)?.filePath;
    if (refreshed != null && File(refreshed).existsSync()) {
      path = refreshed;
    } else {
      Toast.show('文件已被移动或删除，已同步下载列表');
      return;
    }
  }
  final file = File(path);
  final dir = file.parent.path;
  try {
    final platform = defaultTargetPlatform;
    if (platform == TargetPlatform.windows) {
      final winPath = path.replaceAll('/', '\\');

      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-Command',
        buildExplorerSelectCommand(winPath),
      ]);
      if (result.exitCode != 0) {
        await Process.run('explorer', [dir.replaceAll('/', '\\')]);
      }
    } else if (platform == TargetPlatform.macOS) {
      await Process.run('open', ['-R', path]);
    } else if (platform == TargetPlatform.linux) {
      await Process.run('xdg-open', [dir]);
    } else if (platform == TargetPlatform.android) {
      final outcome = await FolderLauncher.openDirectory(dir);
      if (outcome == FolderOpenOutcome.opened ||
          outcome == FolderOpenOutcome.picker) {
        return;
      }
      if (!context.mounted) {
        await Clipboard.setData(ClipboardData(text: dir));
        Toast.error('无法打开文件管理器，路径已复制到剪贴板');
        return;
      }
      await _showOpenFolderFallback(context, dir, outcome);
      return;
    } else {
      Toast.error('当前平台暂不支持打开所在目录');
    }
  } catch (e) {
    debugPrint('[已下载] 打开所在目录失败: $e');
    Toast.error('打开目录失败，请手动前往：$dir');
  }
}

Future<void> _showOpenFolderFallback(
  BuildContext context,
  String dir,
  FolderOpenOutcome outcome,
) async {
  final (title, reason) = switch (outcome) {
    FolderOpenOutcome.appPrivate => (
      '该目录其他应用无法浏览',
      '当前下载位置在应用专属空间（Android/data/…），Android 不允许其他应用'
          '访问。\n\n'
          '想用文件管理器直接看到歌曲，可在「设置 → 存储与下载 → 下载位置」'
          '改选「下载」「音乐」这类公共文件夹（系统提示不支持时，说明该版本'
          '禁止按路径写公共目录）。',
    ),
    FolderOpenOutcome.unsupported => (
      '无法定位该目录',
      '该目录不在系统共享存储里（外接存储或厂商自定义挂载点），系统文件'
          '管理器无法按标准路径打开。',
    ),
    _ => ('没有可用的文件管理器', '这台设备上没有能显示该目录的应用（部分车机系统没有文件管理器）。'),
  };
  final confirmed = await showAppConfirmDialog(
    context,
    title: title,
    message: '$reason\n\n路径：$dir',
    confirmText: '复制路径',
    cancelText: '知道了',
    barrierDismissible: true,
  );
  if (!confirmed) return;
  await Clipboard.setData(ClipboardData(text: dir));
  Toast.show('路径已复制到剪贴板', type: ToastType.success);
}

@visibleForTesting
String buildExplorerSelectCommand(String winPath) {
  final psEscaped = winPath.replaceAll("'", "''");
  return "Start-Process explorer.exe -ArgumentList '/select,\"$psEscaped\"'";
}

class _DownloadingRow extends StatelessWidget {
  const _DownloadingRow({required this.entry});

  final DownloadEntry entry;

  @override
  Widget build(BuildContext context) {
    final song = entry.song;
    return ListTile(
      leading: Artwork(url: song.coverUrl, size: 48, borderRadius: 8),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        song.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: SizedBox(
        width: 28,
        height: 28,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CircularProgressIndicator(
              value: entry.progress > 0 ? entry.progress : null,
              strokeWidth: 2.5,
            ),
            if (entry.progress > 0)
              Text(
                '${(entry.progress * 100).round()}',
                style: const TextStyle(fontSize: 9),
              ),
          ],
        ),
      ),
    );
  }
}

class _FailedRow extends StatelessWidget {
  const _FailedRow({required this.entry, required this.downloads});

  final DownloadEntry entry;
  final DownloadController downloads;

  @override
  Widget build(BuildContext context) {
    final song = entry.song;
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Artwork(url: song.coverUrl, size: 48, borderRadius: 8),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        entry.error ?? '下载失败',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: colorScheme.error.withValues(alpha: .85)),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '重新下载',
            icon: const Icon(Icons.refresh_rounded),
            color: colorScheme.primary,
            onPressed: () => downloads.download(
              song,
              entry.quality,

              respectQualityOverride: false,
            ),
          ),
          IconButton(
            tooltip: '移除',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => downloads.removeFailed(song),
          ),
        ],
      ),
    );
  }
}

Widget _emptyState(BuildContext context, String title, String subtitle) {
  final colorScheme = Theme.of(context).colorScheme;
  return Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.download_done_rounded,
            size: 64,
            color: colorScheme.outline,
          ),
          const SizedBox(height: 16),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );
}

class _VideoDownloadList extends StatefulWidget {
  const _VideoDownloadList();

  @override
  State<_VideoDownloadList> createState() => _VideoDownloadListState();
}

class _VideoDownloadListState extends State<_VideoDownloadList> {
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await BilibiliVideoStore.load();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_items.isEmpty) {
      return const Center(child: Text('还没有下载的视频'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount: _items.length,
      itemBuilder: (context, i) {
        final e = _items[i];
        return ListTile(
          leading: CqClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 72,
              height: 48,
              child: (e['cover'] ?? '').toString().isEmpty
                  ? const ColoredBox(color: Colors.black12)
                  : RetryableNetworkImage(
                      url: e['cover'].toString(),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: Colors.black12),
                    ),
            ),
          ),
          title: Text('${e['name'] ?? ''}'),
          subtitle: Text(
            '${e['artist'] ?? ''}  ${e['path'] ?? ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await BilibiliVideoStore.removeAt(i);
              _load();
            },
          ),
        );
      },
    );
  }
}
