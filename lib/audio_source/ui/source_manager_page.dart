import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../adapter/audio_source_adapter.dart';
import '../bilibili/bilibili_source.dart';
import '../hoilai/hoilai_source.dart';
import '../ui/hoilai_login_page.dart';
import '../manager/source_manager.dart';
import '../models.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';
import '../../ui/cool/cool_sheet.dart';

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
    return Scaffold(
      appBar: AppBar(title: const Text('音乐源')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: CqSquircleDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(30),
            ),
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
                      fontSize: 13,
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
          _BigRoundButton(
            label: '在线导入（URL）',
            icon: Icons.link_rounded,
            primary: true,
            onTap: _importOnline,
          ),
          const SizedBox(height: 10),
          _BigRoundButton(
            label: '本地导入（.js 文件）',
            icon: Icons.folder_open_rounded,
            onTap: _importLocal,
          ),
        ],
      ),
    );
  }

  Future<void> _importOnline() async {
    final controller = TextEditingController();
    final url = await showCoolRoundedDialog<String>(
      context: context,
      title: '在线导入',
      barrierDismissible: true,
      child: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'https://example.com/source.js',
        ),
      ),
      actions: const [
        CoolDialogActionSpec<String>(label: '取消', value: null),
        CoolDialogActionSpec<String>(
          label: '导入',
          value: '#confirm#',
          primary: true,
        ),
      ],
    );
    final resolvedUrl = url == '#confirm#' ? controller.text.trim() : url;
    if (resolvedUrl == null || resolvedUrl.isEmpty) return;
    if (resolvedUrl == null || resolvedUrl.isEmpty) return;
    setState(() => _importing = true);
    try {
      final script = await _downloadScript(resolvedUrl);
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

  /// 在线下载脚本：GitHub raw 在部分网络不可达时自动换镜像重试。
  Future<String> _downloadScript(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) throw const FormatException('URL 格式不正确');
    final candidates = <String>[url];
    if (uri.host == 'raw.githubusercontent.com') {
      final rest = url.replaceFirst('https://raw.githubusercontent.com/', '');
      // jsDelivr：gh/user/repo/branch/path
      final parts = rest.split('/');
      if (parts.length >= 4) {
        final repo = parts[0];
        final name = parts[1];
        final branch = parts[2];
        final path = parts.sublist(3).join('/');
        candidates.add('https://cdn.jsdelivr.net/gh/$repo/$name@$branch/$path');
      }
      candidates.add('https://raw.gitmirror.com/$rest');
    }
    Object? lastError;
    for (final u in candidates) {
      try {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        try {
          final req = await client.getUrl(Uri.parse(u));
          req.headers.set(
            'User-Agent',
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36',
          );
          final resp = await req.close();
          if (resp.statusCode < 200 || resp.statusCode >= 300) {
            throw HttpException('HTTP ${resp.statusCode}');
          }
          final bytes = await resp.fold<List<int>>(
            <int>[],
            (p, e) => p..addAll(e),
          );
          return utf8.decode(bytes);
        } finally {
          client.close(force: true);
        }
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? '下载失败';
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
    final result = await showCoolRoundedDialog<String>(
      context: context,
      title: 'B站访问密钥',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
        ],
      ),
      actions: const [
        CoolDialogActionSpec<String>(label: '取消', value: null),
        CoolDialogActionSpec<String>(
          label: '保存',
          value: '#confirm#',
          primary: true,
        ),
      ],
    );
    final resolvedKey = result == '#confirm#' ? controller.text.trim() : result;
    if (resolvedKey == null) return;
    await BilibiliSource.saveAccessKey(resolvedKey);
    // 重新初始化以带上新密钥。
    await _manager.reinitialize(SourceId.bilibili);
    if (mounted) {
      _toast(resolvedKey.isEmpty ? '已清除密钥' : '密钥已保存');
    }
  }

  Future<void> _loginHoilai() async {
    final ok = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const HoilaiLoginPage()));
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
    final builtin =
        adapter.sourceId == SourceId.bilibili ||
        adapter.sourceId == SourceId.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: CqSquircleDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(30),
      ),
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
          Builder(
            builder: (_) {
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
            },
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
                TextButton(onPressed: onLoginHoilai, child: const Text('登录')),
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
                    BilibiliSource.accessKey.isEmpty ? '未设置访问密钥' : '密钥已设置',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: BilibiliSource.accessKey.isEmpty
                          ? scheme.error
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton(onPressed: onEditKey, child: const Text('设置密钥')),
              ],
            ),
          ],
        ],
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
  const _CapChip({required this.label, required this.on, required this.scheme});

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
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: on
              ? scheme.primary.withValues(alpha: .4)
              : scheme.outlineVariant,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: on
              ? scheme.primary
              : scheme.onSurfaceVariant.withValues(alpha: .5),
        ),
      ),
    );
  }
}

class _BigRoundButton extends StatelessWidget {
  const _BigRoundButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final bg = primary
        ? scheme.primary
        : (dark
              ? Colors.white.withValues(alpha: .10)
              : scheme.surfaceContainerHigh);
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
