import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../cool/cool_sheet.dart';

class DownloadPathInputDialog extends StatefulWidget {
  const DownloadPathInputDialog({super.key, this.initialPath, this.onBrowse});

  final String? initialPath;

  final Future<String?> Function(String? initialDirectory)? onBrowse;

  @override
  State<DownloadPathInputDialog> createState() =>
      _DownloadPathInputDialogState();
}

class _DownloadPathInputDialogState extends State<DownloadPathInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: normalizeDirectoryInput(widget.initialPath ?? ''),
  );
  String? _error;
  bool _browsing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final path = normalizeDirectoryInput(_controller.text);
    if (path.isEmpty) {
      setState(() => _error = '请输入文件夹路径');
      return;
    }
    if (!isAbsoluteDirectoryPath(path)) {
      setState(
        () => _error = '请输入完整路径，例如 D:\\Music 或 /storage/emulated/0/Music',
      );
      return;
    }
    Navigator.of(context).pop(path);
  }

  Future<void> _browse() async {
    final onBrowse = widget.onBrowse;
    if (onBrowse == null || _browsing) return;
    setState(() => _browsing = true);
    try {
      final current = normalizeDirectoryInput(_controller.text);
      final picked = await onBrowse(
        current.isEmpty ? widget.initialPath : current,
      );
      if (!mounted || picked == null) return;
      setState(() {
        _controller.text = picked;
        _controller.selection = TextSelection.collapsed(offset: picked.length);
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '打开文件夹选择器失败：$e');
    } finally {
      if (mounted) setState(() => _browsing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final hint = switch (defaultTargetPlatform) {
      TargetPlatform.android => '/storage/emulated/0/Music',
      TargetPlatform.windows => r'D:\Music\shiyin_downloads',
      _ => '/home/user/Music',
    };
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: CoolAppleDialogPanel(
            title: '选择下载位置',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _controller,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  decoration: InputDecoration(
                    hintText: '例如 $hint',
                    errorText: _error,
                    prefixIcon: const Icon(Icons.folder_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '支持直接粘贴完整路径；文件夹不存在时会自动创建。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (widget.onBrowse != null) ...[
                      Expanded(
                        child: CoolAppleDialogButton(
                          radius: 14,
                          label: _browsing ? '浏览中…' : '浏览',
                          icon: Icons.folder_open_rounded,
                          onPressed: _browsing ? null : _browse,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: CoolAppleDialogButton(
                        radius: 14,
                        label: '取消',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: CoolAppleDialogButton(
                        radius: 14,
                        label: '确定',
                        primary: true,
                        onPressed: _submit,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String normalizeDirectoryInput(String raw) {
  var path = raw.trim();
  if (path.length >= 2) {
    final first = path[0];
    final last = path[path.length - 1];
    if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
      path = path.substring(1, path.length - 1).trim();
    }
  }
  if (RegExp(r'^[A-Za-z]:$').hasMatch(path)) path = '$path\\';
  final driveRoot = RegExp(r'^[A-Za-z]:[\\/]$');
  while (path.length > 1 && (path.endsWith('\\') || path.endsWith('/'))) {
    if (path == '/' || driveRoot.hasMatch(path)) break;
    path = path.substring(0, path.length - 1);
  }
  return path;
}

bool isAbsoluteDirectoryPath(String path) {
  if (path.startsWith('/')) return true;
  if (path.startsWith(r'\\')) return true;
  return RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
}
