import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/download_service.dart';
import '../widgets/toast.dart';
import 'settings_widgets.dart';
import '../cool/cool_sheet.dart';

class DownloadNameTemplateSettings extends StatefulWidget {
  const DownloadNameTemplateSettings({super.key});

  @override
  State<DownloadNameTemplateSettings> createState() =>
      _DownloadNameTemplateSettingsState();
}

class _DownloadNameTemplateSettingsState
    extends State<DownloadNameTemplateSettings> {
  bool _saving = false;

  DownloadNameTemplate _template = DownloadNameTemplate.artistTitle;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final template = await DownloadService.loadNameTemplate();
    if (!mounted) return;
    setState(() => _template = template);
  }

  String get _subtitle => '${_template.label}（示例：${_template.example}）';

  Future<void> _selectTemplate() async {
    if (_saving) return;
    final selected = await showCoolChoiceSheet<DownloadNameTemplate>(
      context: context,
      title: '下载文件名',
      selectedOf: () => _template,
      footer: '仅对新下载生效，已下载文件不改名',
      options: [
        for (final template in DownloadNameTemplate.values)
          CoolChoiceOption(
            value: template,
            label: template.label,
            subtitle:
                '示例：${template.example}'
                '${template == DownloadNameTemplate.artistTitle ? '（默认）' : ''}',
          ),
      ],
    );
    if (selected == null || !mounted || selected == _template) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        DownloadService.downloadNameTemplateKey,
        DownloadService.storedNameTemplateValue(selected),
      );
      if (!mounted) return;
      setState(() => _template = selected);
      debugPrint('[设置] 下载文件名模板已更新: ${selected.storedValue}');
    } catch (error) {
      debugPrint('[设置] 保存下载文件名模板失败: $error');
      if (mounted) Toast.error('保存下载文件名设置失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: Icons.drive_file_rename_outline_rounded,
      title: '下载文件名',
      subtitle: _subtitle,
      loading: _saving,
      onTap: _selectTemplate,
    );
  }
}
