import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../config/app_config.dart';
import '../../services/android_storage_access.dart';
import '../../services/download_service.dart';
import '../form_factor.dart';
import '../widgets/toast.dart';
import 'download_path_input_dialog.dart';
import 'settings_widgets.dart';

class DownloadLocationSettings extends StatefulWidget {
  const DownloadLocationSettings({super.key});

  @override
  State<DownloadLocationSettings> createState() =>
      _DownloadLocationSettingsState();
}

class _DownloadLocationSettingsState extends State<DownloadLocationSettings> {
  String? _custom;

  String? _effectivePath;

  String? _unavailableReason;
  bool _loaded = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final custom = await DownloadService.customDownloadDirOverride();
    String? effective;
    try {
      effective = (await DownloadService().downloadDir()).path;
    } catch (e) {
      debugPrint('[设置] 解析下载位置失败: $e');
    }

    if (custom == null && Platform.isAndroid) {
      effective = '/storage/emulated/0/${AppConfig.publicMusicDirName}';
    }
    String? reason;
    if (custom != null && effective != custom) {
      reason = await _diagnoseUnavailable(custom);
    }
    if (!mounted) return;
    setState(() {
      _custom = custom;
      _effectivePath = effective;
      _unavailableReason = reason;
      _loaded = true;
    });
  }

  Future<String> _diagnoseUnavailable(String custom) async {
    if (!Platform.isAndroid) return '目录无法访问（可能在已拔出的磁盘/共享盘上）';
    final status = await AndroidStorageAccess.status();
    debugPrint(
      '[设置] 自定义下载目录未生效：sdk=${status.sdkInt} '
      'granted=${status.granted} canRequest=${status.canRequest} path=$custom',
    );
    if (!status.granted) {
      return status.canRequest
          ? '未授予「所有文件访问」权限，点此重新授权'
          : '当前系统（Android 10）不支持写入系统文件夹';
    }
    try {
      await DownloadService.ensureWritableDir(custom);

      return '目录可写，重新进入本页可刷新状态';
    } catch (error) {
      debugPrint('[设置] 自定义下载目录探测失败: $error');
      return '目录不可写（云盘/网络位置或已被删除）';
    }
  }

  String get _defaultLocationLabel => Platform.isAndroid ? '酷鸭音乐文件夹' : '系统下载目录';

  Future<void> _pick() async {
    final custom = _custom;

    if (custom != null && _effectivePath != custom) {
      await _repair(custom);
      return;
    }
    await _chooseFolder();
  }

  Future<void> _repair(String custom) async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      if (await _ensureWritable(custom)) {
        Toast.success('下载位置已恢复');
      } else {
        Toast.error('该文件夹仍不可用，请重新选择下载位置');
      }
      await _load();
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _chooseFolder() async {
    if (_picking) return;

    final directory = await showDialog<String>(
      context: context,
      builder: (_) => DownloadPathInputDialog(
        initialPath: _custom ?? _effectivePath,
        onBrowse: _pickDirectoryNative,
      ),
    );
    if (directory == null || !mounted) return;
    setState(() => _picking = true);
    try {
      await _applyDirectory(directory);
    } catch (e) {
      debugPrint('[设置] 设置下载位置失败: $e');
      Toast.error('设置下载位置失败：$e');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<String?> _pickDirectoryNative(String? initialDirectory) async {
    try {
      return await FilePicker.getDirectoryPath(
        dialogTitle: '选择下载位置',
        initialDirectory: isDesktopPlatform ? initialDirectory : null,
        lockParentWindow: true,
      );
    } catch (e) {
      if (!Platform.isWindows) rethrow;
      debugPrint('[设置] 文件夹选择器异常，降级 WinForms 弹窗: $e');
      return _pickDirectoryFallback(initialDirectory);
    }
  }

  Future<void> _applyDirectory(String directory) async {
    if (!await _ensureWritable(directory)) return;
    await DownloadService.setCustomDownloadDir(directory);
    Toast.success('下载位置已更新，之后下载的歌曲将保存到该文件夹');
    await _load();
  }

  Future<String?> _pickDirectoryFallback(String? initialDirectory) async {
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-STA',
      '-EncodedCommand',
      encodePowerShellScript(buildFolderBrowserScript(initialDirectory)),
    ]);
    if (result.exitCode != 0) {
      throw StateError(
        'PowerShell exit ${result.exitCode}: '
        '${(result.stderr as String).trim()}',
      );
    }
    final picked = (result.stdout as String).trim();
    return picked.isEmpty ? null : picked;
  }

  Future<bool> _ensureWritable(String directory) async {
    try {
      await DownloadService.ensureWritableDir(directory);
      return true;
    } catch (error) {
      debugPrint('[设置] 下载位置不可写: $error');
      if (!Platform.isAndroid) {
        Toast.error('$error');
        return false;
      }
    }
    return _retryWithAndroidPermission(directory);
  }

  Future<bool> _retryWithAndroidPermission(String directory) async {
    final status = await AndroidStorageAccess.status();
    if (!mounted) return false;
    if (status.granted) {
      Toast.error('该文件夹不可写，换一个位置试试');
      return false;
    }
    if (!status.supported) {
      await _showNotice(
        title: '当前系统不支持自定义文件夹',
        message:
            'Android 10 不允许应用写入系统公共文件夹，歌曲会继续保存在'
            '应用专属目录。升级到 Android 11 及以上后可改选系统文件夹。',
      );
      return false;
    }

    final needsAllFiles = status.sdkInt >= 30;
    final confirmed = await _confirmPermissionDialog(needsAllFiles);
    if (!confirmed || !mounted) return false;
    Toast.info(needsAllFiles ? '请在弹出的设置页开启「所有文件访问」' : '请允许CoolQuack访问存储');
    final granted = await AndroidStorageAccess.requestAccess().timeout(
      const Duration(minutes: 3),
      onTimeout: () => false,
    );
    if (!mounted) return false;
    if (!granted) {
      Toast.error(needsAllFiles ? '未获得「所有文件访问」权限，下载位置未更改' : '未获得存储权限，下载位置未更改');
      return false;
    }
    try {
      await DownloadService.ensureWritableDir(directory);
      return true;
    } catch (error) {
      debugPrint('[设置] 授权后仍不可写: $error');
      Toast.error('该文件夹不可写（云盘、网络位置不支持），换一个位置试试');
      return false;
    }
  }

  Future<bool> _confirmPermissionDialog(bool needsAllFiles) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(needsAllFiles ? '需要「所有文件访问」权限' : '需要存储权限'),
        content: Text(
          needsAllFiles
              ? '把歌曲保存到系统文件夹（如「音乐」「下载」）需要授予CoolQuack'
                    '「所有文件访问」权限。\n\n'
                    '授权后只会把下载的歌曲写入你选择的文件夹，不会读取其他文件；'
                    '也可以随时在系统设置里关闭。'
              : '把歌曲保存到系统文件夹需要授予CoolQuack存储权限。\n\n'
                    '授权后只会把下载的歌曲写入你选择的文件夹。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('去授权'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _showNotice({
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _reset() async {
    await DownloadService.setCustomDownloadDir(null);
    Toast.success('已恢复默认下载位置（$_defaultLocationLabel）');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final effective = _effectivePath;
    final custom = _custom;
    final customActive = custom != null && effective == custom;
    final subtitle = !_loaded
        ? '正在读取当前下载位置...'
        : switch (effective) {
            null => '当前下载位置不可用',
            _ when custom == null => '默认  $effective',
            _ when customActive => '自定义  $effective',
            _ =>
              '自定义目录不可用：${_unavailableReason ?? '未知原因'}'
                  '\n目标：$custom\n暂用默认：$effective',
          };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsTile(
          icon: Icons.folder_rounded,
          title: '下载位置',
          subtitle: subtitle,
          loading: _picking,
          onTap: _pick,
        ),
        if (custom != null && !customActive) ...[
          SettingsDivider(),

          SettingsTile(
            icon: Icons.build_circle_outlined,
            title: '修复下载位置',
            subtitle: '重新授权并检测所选文件夹',
            onTap: () => unawaited(_repair(custom)),
          ),
          SettingsDivider(),
          SettingsTile(
            icon: Icons.drive_file_move_rounded,
            title: '重新选择下载位置',
            subtitle: '当前文件夹不可用，改选其他文件夹',
            onTap: () => unawaited(_chooseFolder()),
          ),
        ],
        if (custom != null) ...[
          SettingsDivider(),
          SettingsTile(
            icon: Icons.restart_alt_rounded,
            title: '恢复默认下载位置',
            subtitle: '回到$_defaultLocationLabel',
            onTap: _reset,
          ),
        ],
      ],
    );
  }
}

@visibleForTesting
String buildFolderBrowserScript(String? initialDirectory) {
  final setInitial = initialDirectory == null
      ? ''
      : "\$text.Text = '${initialDirectory.replaceAll("'", "''")}'\n";
  return '''
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$form = New-Object System.Windows.Forms.Form
\$form.Text = '选择下载位置'
\$form.ClientSize = New-Object System.Drawing.Size(560, 136)
\$form.StartPosition = 'CenterScreen'
\$form.FormBorderStyle = 'FixedDialog'
\$form.MaximizeBox = \$false
\$form.MinimizeBox = \$false
\$label = New-Object System.Windows.Forms.Label
\$label.Text = '输入或粘贴文件夹路径（不存在会自动创建）：'
\$label.SetBounds(14, 14, 520, 20)
\$text = New-Object System.Windows.Forms.TextBox
\$text.SetBounds(14, 40, 430, 24)
$setInitial\$browse = New-Object System.Windows.Forms.Button
\$browse.Text = '浏览...'
\$browse.SetBounds(452, 38, 92, 26)
\$ok = New-Object System.Windows.Forms.Button
\$ok.Text = '确定'
\$ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
\$ok.SetBounds(350, 92, 92, 28)
\$cancel = New-Object System.Windows.Forms.Button
\$cancel.Text = '取消'
\$cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
\$cancel.SetBounds(452, 92, 92, 28)
\$form.Controls.AddRange(@(\$label, \$text, \$browse, \$ok, \$cancel))
\$form.AcceptButton = \$ok
\$form.CancelButton = \$cancel
\$browse.Add_Click({
  \$dlg = New-Object System.Windows.Forms.FolderBrowserDialog
  \$dlg.Description = '选择下载位置'
  \$dlg.ShowNewFolderButton = \$true
  if ([System.IO.Directory]::Exists(\$text.Text)) {
    \$dlg.SelectedPath = \$text.Text
  }
  if (\$dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
    \$text.Text = \$dlg.SelectedPath
  }
})
if (\$form.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output \$text.Text
}
\$form.Dispose()
''';
}

@visibleForTesting
String encodePowerShellScript(String script) {
  final utf16le = Uint8List.fromList(
    script.codeUnits.expand((u) => [u & 0xFF, (u >> 8) & 0xFF]).toList(),
  );
  return base64Encode(utf16le);
}
