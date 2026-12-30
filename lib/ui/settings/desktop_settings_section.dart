import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/desktop_system_integration.dart';
import '../desktop/desktop_window.dart';
import '../pages/keyboard_shortcuts_page.dart';
import '../widgets/toast.dart';
import 'settings_widgets.dart';

class DesktopSettingsSection extends StatelessWidget {
  const DesktopSettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: '桌面'),
        const SizedBox(height: 8),
        SettingsCard(
          children: [
            const CloseToTraySwitch(),
            SettingsDivider(),
            const AutoStartSwitch(),
            SettingsDivider(),
            SettingsTile(
              icon: Icons.keyboard_rounded,
              title: '键盘快捷键',
              subtitle: '查看与修改播放快捷键',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const KeyboardShortcutsPage(),
                ),
              ),
            ),
            SettingsDivider(),
            SettingsTile(
              icon: Icons.crop_square_rounded,
              title: '重置窗口',
              subtitle: '恢复默认窗口大小并居中',
              onTap: () => unawaited(DesktopWindow.resetToDefault()),
            ),
          ],
        ),

        const SizedBox(height: 20),
      ],
    );
  }
}

class CloseToTraySwitch extends StatefulWidget {
  const CloseToTraySwitch({super.key});

  @override
  State<CloseToTraySwitch> createState() => _CloseToTraySwitchState();
}

class _CloseToTraySwitchState extends State<CloseToTraySwitch> {
  bool _closeToTray = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _closeToTray = DesktopWindow.closeToTrayEnabled(prefs);
    });
  }

  Future<void> _onChanged(bool value) async {
    setState(() => _closeToTray = value);
    final prefs = await SharedPreferences.getInstance();
    await DesktopWindow.setCloseToTray(prefs, value);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSwitchTile(
      icon: Icons.window_rounded,
      title: '关闭时最小化到托盘',
      subtitle: '点关闭按钮时隐藏到系统托盘，音乐不断',
      value: _closeToTray,
      onChanged: (value) => unawaited(_onChanged(value)),
    );
  }
}

class AutoStartSwitch extends StatefulWidget {
  const AutoStartSwitch({super.key});

  @override
  State<AutoStartSwitch> createState() => _AutoStartSwitchState();
}

class _AutoStartSwitchState extends State<AutoStartSwitch> {
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final enabled = await autoStartManager.isEnabled();
      if (!mounted) return;
      setState(() => _enabled = enabled);
    } on Exception {}
  }

  Future<void> _onChanged(bool value) async {
    setState(() => _enabled = value);
    try {
      await autoStartManager.setEnabled(value);

      final actual = await autoStartManager.isEnabled();
      if (!mounted) return;
      if (actual != value) {
        setState(() => _enabled = actual);
        Toast.error('设置开机自启失败');
      }
    } on Exception {
      if (!mounted) return;
      setState(() => _enabled = !value);
      Toast.error('设置开机自启失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSwitchTile(
      icon: Icons.rocket_launch_rounded,
      title: '登录时自动启动',
      subtitle: '登录系统时自动启动CoolQuack',
      value: _enabled,
      onChanged: (value) => unawaited(_onChanged(value)),
    );
  }
}
