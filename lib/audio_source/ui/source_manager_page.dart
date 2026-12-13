import 'package:flutter/material.dart';

import '../adapter/audio_source_adapter.dart';
import '../manager/source_manager.dart';
import '../models.dart';

/// 音源管理页：启用/禁用、能力矩阵、在线/本地导入、删除。
class SourceManagerPage extends StatefulWidget {
  const SourceManagerPage({super.key});

  @override
  State<SourceManagerPage> createState() => _SourceManagerPageState();
}

class _SourceManagerPageState extends State<SourceManagerPage> {
  final _manager = SourceManager.instance;

  @override
  void initState() {
    super.initState();
    _manager.addListener(_onChanged);
  }

  @override
  void dispose() {
    _manager.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final list = _manager.adapters;
    return Scaffold(
      appBar: AppBar(title: const Text('音乐源')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            color: scheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: scheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '推荐与排行榜始终使用主源（酷狗），'
                      '切换音源只影响搜索与播放。',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final adapter in list)
            _SourceTile(
              adapter: adapter,
              enabled: _manager.isEnabled(adapter.sourceId),
              onToggle: (v) => _manager.setEnabled(adapter.sourceId, v),
              onDelete: () => _manager.remove(adapter.sourceId),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _showImportHint,
            icon: const Icon(Icons.add_link),
            label: const Text('导入音源脚本'),
          ),
        ],
      ),
    );
  }

  void _showImportHint() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('导入音源'),
        content: const Text(
          '支持洛雪（LX Music）脚本与 MusicFree 插件。\n'
          '将脚本文件放入手机存储后，通过「本地导入」添加；'
          '或在下一版本使用在线 URL 导入。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.adapter,
    required this.enabled,
    required this.onToggle,
    required this.onDelete,
  });

  final AudioSourceAdapter adapter;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final caps = adapter.capabilities;
    final builtin = adapter.sourceId == SourceId.bilibili ||
        adapter.sourceId == SourceId.primary;
    return Card(
      color: scheme.surfaceContainerLow,
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  adapter.health == SourceHealth.ready
                      ? Icons.check_circle
                      : Icons.error_outline,
                  size: 18,
                  color: adapter.health == SourceHealth.ready
                      ? scheme.primary
                      : scheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    adapter.displayName,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (!builtin)
                  IconButton(
                    tooltip: '删除',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                Switch(value: enabled, onChanged: onToggle),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '状态：${_healthLabel(adapter.health)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _CapChip(label: '搜索', on: caps.search, scheme: scheme),
                _CapChip(label: '播放', on: caps.mediaUrl, scheme: scheme),
                _CapChip(label: '歌词', on: caps.lyric, scheme: scheme),
                _CapChip(label: '推荐', on: caps.recommend, scheme: scheme),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _healthLabel(SourceHealth h) => switch (h) {
    SourceHealth.ready => '初始化成功',
    SourceHealth.failed => '初始化失败',
    SourceHealth.initializing => '初始化中',
    SourceHealth.unknown => '未初始化',
  };
}

class _CapChip extends StatelessWidget {
  const _CapChip({
    required this.label,
    required this.on,
    required this.scheme,
  });

  final String label;
  final bool on;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: on
            ? scheme.primary.withValues(alpha: .12)
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: on ? scheme.primary.withValues(alpha: .4) : scheme.outlineVariant,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: on ? scheme.primary : scheme.onSurfaceVariant.withValues(alpha: .5),
        ),
      ),
    );
  }
}
