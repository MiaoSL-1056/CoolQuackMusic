import 'dart:convert';
import '../../ui/cool/cool_sheet.dart';
import '../../ui/cool/cool_widgets.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../adapter/audio_source_adapter.dart';
import '../bilibili/bilibili_source.dart';
import '../hoilai/hoilai_source.dart';
import '../ui/hoilai_login_page.dart';
import '../manager/source_manager.dart';
import '../models.dart';
import 'source_script_downloader.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// 音源管理页：启用/禁用、能力矩阵、在线/本地导入、删除。
class SourceManagerPage extends StatefulWidget {
  const SourceManagerPage({super.key});

  @override
  State<SourceManagerPage> createState() => _SourceManagerPageState();
}

class _SourceManagerPageState extends State<SourceManagerPage> {
  final _manager = SourceManager.instance;
  bool _importing = false;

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
    return CoolSettingsScaffold(
      title: '音乐源',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          CoolGlassPanel(
            scrollSafe: true,
            radius: 26,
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
          const SizedBox(height: 12),
          for (final adapter in list)
            _SourceTile(
              adapter: adapter,
              enabled: _manager.isEnabled(adapter.sourceId),
              onToggle: (v) => _manager.setEnabled(adapter.sourceId, v),
              onDelete: () => _manager.remove(adapter.sourceId),
              onEditKey: _editBiliKey,
              onLoginHoilai: _loginHoilai,
            ),
          const SizedBox(height: 12),
          CoolDialogButton(
            label: '在线导入（URL）',
            icon: Icons.link_rounded,
            primary: true,
            onPressed: _importOnline,
          ),
          const SizedBox(height: 10),
          CoolDialogButton(
            label: '本地导入（.js 文件）',
            icon: Icons.folder_open_rounded,
            onPressed: _importLocal,
          ),
        ],
      ),
    );
  }

  Future<void> _importOnline() async {
    final controller = TextEditingController();
    final url = await showCoolDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => CoolDialogPanel(
        title: '在线导入',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'https://example.com/source.js',
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: CoolDialogButton(
                  label: '取消',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CoolDialogButton(
                  label: '导入',
                  primary: true,
                  onPressed: () =>
                      Navigator.of(dialogContext).pop(controller.text.trim()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (url == null || url.isEmpty) return;
    setState(() => _importing = true);
    try {
      final script = await downloadSourceScript(url);
      final error = await _manager.registerScript(script: script);
      if (!mounted) return;
      setState(() => _importing = false);
      _toast(error ?? '导入成功');
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      _toast('下载失败：$e');
    }
  }

  Future<void> _importLocal() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.any,
        withData: true,
      );
      final bytes = result?.files.single.bytes;
      if (bytes == null) return;
      final script = utf8.decode(bytes);
      final error = await _manager.registerScript(script: script);
      if (!mounted) return;
      _toast(error ?? '导入成功');
    } catch (e) {
      if (!mounted) return;
      _toast('读取失败：$e');
    }
  }

  /// B 站访问密钥：输入框 + 「获取密钥」跳转。
  Future<void> _editBiliKey() async {
    final controller = TextEditingController(text: BilibiliSource.accessKey);
    final result = await showCoolDialog<String>(
      context: context,
      builder: (dialogContext) => CoolDialogPanel(
        title: 'B站访问密钥',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'wisp-xxxxxxxxxxxxxxxx',
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                final uri = Uri.parse(
                  'https://miaosl-1056.github.io/pw/blm.html',
                );
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              },
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('获取密钥'),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: CoolDialogButton(
                  label: '取消',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CoolDialogButton(
                  label: '保存',
                  primary: true,
                  onPressed: () =>
                      Navigator.of(dialogContext).pop(controller.text.trim()),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    await BilibiliSource.saveAccessKey(result);
    // 重新初始化以带上新密钥。
    await _manager.reinitialize(SourceId.bilibili);
    if (mounted) _toast(result.isEmpty ? '已清除密钥' : '密钥已保存');
  }

  Future<void> _loginHoilai() async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const HoilaiLoginPage()),
    );
    if (!mounted) return;
    if (ok == true) {
      await _manager.reinitialize('hoilai');
      _toast('花濑音乐登录成功');
    }
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.adapter,
    required this.enabled,
    required this.onToggle,
    required this.onDelete,
    required this.onEditKey,
    required this.onLoginHoilai,
  });

  final AudioSourceAdapter adapter;
  final bool enabled;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  /// 设置访问密钥（仅 B 站源使用）。
  final VoidCallback onEditKey;

  /// 花濑音乐登录。
  final VoidCallback onLoginHoilai;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final caps = adapter.capabilities;
    final builtin = adapter.sourceId == SourceId.bilibili ||
        adapter.sourceId == SourceId.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: CoolGlassPanel(
        scrollSafe: true,
        radius: 26,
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
            Builder(builder: (_) {
              final err = adapter is SourceErrorReporter
                  ? (adapter as SourceErrorReporter).lastError
                  : null;
              return Text(
              err != null && adapter.health == SourceHealth.failed
                  ? '状态：${_healthLabel(adapter.health)}（$err）'
                  : '状态：${_healthLabel(adapter.health)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: adapter.health == SourceHealth.failed
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
              );
            }),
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
            // 花濑音乐需要登录后才能取播放地址。
            if (adapter.sourceId == 'hoilai') ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      HoilaiSource.isLoggedIn ? '已登录' : '未登录（只能搜索）',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: HoilaiSource.isLoggedIn
                            ? scheme.onSurfaceVariant
                            : scheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onLoginHoilai,
                    child: const Text('登录'),
                  ),
                ],
              ),
            ],
            // B站源需要访问密钥。
            if (adapter.sourceId == SourceId.bilibili) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      BilibiliSource.accessKey.isEmpty
                          ? '未设置访问密钥'
                          : '密钥已设置',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: BilibiliSource.accessKey.isEmpty
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: onEditKey,
                    child: const Text('设置密钥'),
                  ),
                ],
              ),
            ],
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
      decoration: CqSquircleDecoration(
        color: on
            ? scheme.primary.withValues(alpha: .12)
            : scheme.onSurface.withValues(alpha: .06),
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
