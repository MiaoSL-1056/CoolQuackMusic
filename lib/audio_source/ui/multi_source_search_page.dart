import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../bilibili/bilibili_source.dart';
import '../bilibili/bilibili_video_page.dart';
import '../manager/source_manager.dart';
import '../models.dart';
import 'source_badge.dart';

/// 多源聚合搜索页。
///
/// 与主搜索页解耦：这里只搜「非主源」（B站 + 已启用脚本源），
/// 结果按源分组展示，点击即用页面内置的轻量播放器播放，
/// 不接入主播放器，避免影响既有播放链路。
class MultiSourceSearchPage extends StatefulWidget {
  const MultiSourceSearchPage({
    super.key,
    this.initialKeyword = '',
    this.autoPlay,
  });

  final String initialKeyword;

  /// 直接播放指定结果（从搜索页点进来时用）。
  final SongResult? autoPlay;

  @override
  State<MultiSourceSearchPage> createState() => _MultiSourceSearchPageState();
}

class _MultiSourceSearchPageState extends State<MultiSourceSearchPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialKeyword,
  );
  final _audio = AudioPlayer();

  List<SourceResultGroup> _groups = const [];
  final Set<String> _hidden = {};
  bool _loading = false;
  String? _error;
  SongResult? _playing;
  bool _audioBusy = false;

  @override
  void initState() {
    super.initState();
    final auto = widget.autoPlay;
    if (auto != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play(auto));
    } else if (widget.initialKeyword.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _search());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _audio.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final keyword = _controller.text.trim();
    if (keyword.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final groups = await SourceManager.instance.aggregateSearch(
        keyword,
        onlySourceIds: SourceManager.instance.activeSources
            .where((a) => a.sourceId != SourceId.primary)
            .map((a) => a.sourceId)
            .toSet(),
      );
      if (!mounted) return;
      setState(() {
        _groups = groups;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _play(SongResult item) async {
    setState(() {
      _playing = item;
      _audioBusy = true;
    });
    try {
      var resolved = await SourceManager.instance.resolvePlayback(item);
      try {
        await _audio.setUrl(
          resolved.media.url,
          headers: resolved.media.headers.isEmpty
              ? null
              : resolved.media.headers,
        );
      } catch (_) {
        // B站直链有效期很短，失败时重新取一次流再试。
        resolved = await SourceManager.instance.resolvePlayback(item);
        await _audio.setUrl(
          resolved.media.url,
          headers: resolved.media.headers.isEmpty
              ? null
              : resolved.media.headers,
        );
      }
      await _audio.play();
      if (!mounted) return;
      setState(() => _audioBusy = false);
      if (resolved.switched && resolved.sourceId != item.sourceId) {
        _toast('已切换至 ${resolved.sourceId} 源播放');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _audioBusy = false);
      _toast('无法播放（${item.sourceId}）：$e');
    }
  }

  /// B站条目：打开视频播放页（音视频合流）。
  Future<void> _watchVideo(SongResult item) async {
    try {
      final source = SourceManager.instance.registry.byId(SourceId.bilibili);
      if (source is! BilibiliSource) {
        _toast('B站源不可用');
        return;
      }
      _toast('正在解析视频…');
      final media = await source.resolveVideoUrl(item);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BilibiliVideoPage(
            title: item.name,
            url: media.url,
            coverUrl: item.coverUrl,
            headers: media.headers,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _toast('视频加载失败：$e');
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final manager = SourceManager.instance;
    final sources = manager.activeSources
        .where((a) => a.sourceId != SourceId.primary && a.capabilities.search)
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('多源搜索')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      hintText: '搜索 B站 / 自定义源',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _loading ? null : _search,
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          if (sources.isEmpty)
            const Expanded(
              child: Center(
                child: Text('未启用任何音源，请前往音源管理开启'),
              ),
            )
          else ...[
            // 源筛选芯片
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final s in sources)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(s.displayName),
                        selected: !_hidden.contains(s.sourceId),
                        onSelected: (v) => setState(() {
                          if (v) {
                            _hidden.remove(s.sourceId);
                          } else {
                            _hidden.add(s.sourceId);
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: _buildResults(scheme)),
          ],
          if (_playing != null) _buildPlayerBar(scheme),
        ],
      ),
    );
  }

  Widget _buildResults(ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text('搜索失败：$_error'));
    }
    final visible = _groups
        .where((g) => !_hidden.contains(g.sourceId))
        .toList(growable: false);
    if (visible.isEmpty) {
      return const Center(child: Text('输入关键词开始搜索'));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        for (final g in visible) _buildGroup(g, scheme),
      ],
    );
  }

  Widget _buildGroup(SourceResultGroup group, ColorScheme scheme) {
    if (group.failed) {
      return _GroupHeader(
        title: group.sourceName,
        child: Text(
          '源不可用',
          style: TextStyle(color: scheme.error, fontSize: 13),
        ),
      );
    }
    if (group.timedOut) {
      return _GroupHeader(
        title: group.sourceName,
        child: const Text('未响应', style: TextStyle(fontSize: 13)),
      );
    }
    if (group.isEmpty) {
      return _GroupHeader(
        title: group.sourceName,
        child: const Text('该源无结果', style: TextStyle(fontSize: 13)),
      );
    }
    return _GroupHeader(
      title: '${group.sourceName}（${group.items.length}）',
      child: Column(
        children: [
          for (final item in group.items)
            _ResultTile(
              item: item,
              playing: _playing?.id == item.id &&
                  _playing?.sourceId == item.sourceId,
              busy: _audioBusy,
              onTap: () => _play(item),
              onWatchVideo: item.isVideo ? () => _watchVideo(item) : null,
            ),
        ],
      ),
    );
  }

  Widget _buildPlayerBar(ColorScheme scheme) {
    final item = _playing!;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          children: [
            if (item.coverUrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  item.coverUrl!,
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(width: 44),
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
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    item.artist,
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
            if (_audioBusy)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              StreamBuilder<PlayerState>(
                stream: _audio.playerStateStream,
                builder: (context, snap) {
                  final playing = snap.data?.playing ?? false;
                  return IconButton(
                    onPressed: () => playing ? _audio.pause() : _audio.play(),
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    ),
                  );
                },
              ),
            IconButton(
              onPressed: () => setState(() => _playing = null),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.primary,
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.item,
    required this.playing,
    required this.busy,
    required this.onTap,
    this.onWatchVideo,
  });

  final SongResult item;
  final bool playing;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onWatchVideo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            // B站条目用 16:9 视频封面，其余用方形。
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: item.isVideo ? 72 : 48,
                height: 48,
                child: item.coverUrl == null
                    ? ColoredBox(color: scheme.surfaceContainerHighest)
                    : Image.network(
                        item.coverUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: scheme.surfaceContainerHighest),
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
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: playing ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.isVideo
                        ? '${item.upName ?? item.artist}  ${_playCount(item.playCount)}'
                        : item.artist,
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
            if (item.isVideo)
              IconButton(
                tooltip: '看视频',
                onPressed: busy ? null : onWatchVideo,
                icon: const Icon(Icons.play_circle_outline, size: 20),
              ),
            const SizedBox(width: 4),
            SourceBadge(sourceId: item.sourceId, label: _label(item.sourceId)),
          ],
        ),
      ),
    );
  }

  static String _label(String id) => switch (id) {
    SourceId.bilibili => 'B站',
    SourceId.primary => '酷狗',
    _ => '自定义',
  };

  static String _playCount(int? n) {
    if (n == null) return '';
    if (n >= 10000) return '${(n / 10000).toStringAsFixed(1)} 万播放';
    return '$n 播放';
  }
}
