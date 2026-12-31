import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/auth_controller.dart';
import '../../controllers/download_controller.dart';
import '../../controllers/local_music_controller.dart';
import '../../controllers/player_controller.dart';
import '../../controllers/theme_controller.dart';
import '../../services/cache_service.dart';
import '../../services/music_api.dart';
import '../../services/vip_background_task.dart';
import '../form_factor.dart';
import '../settings/about_settings_section.dart';
import '../settings/account_settings_section.dart';
import '../../audio_source/ui/source_manager_page.dart';
import '../../audio_source/manager/source_manager.dart';
import '../settings/cache_management_sheet.dart';
import '../settings/desktop_settings_section.dart';
import '../settings/settings_widgets.dart';
import '../settings/storage_settings_section.dart';
import '../widgets/toast.dart';
import 'personalization_settings_page.dart';
import 'playback_settings_page.dart';

import '../cool/cool_sheet.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.api,
    required this.auth,
    required this.player,
    required this.theme,
    this.localMusic,
    this.cache,
    this.downloads,
    this.lockUiStyle = false,
  });

  final MusicApi api;
  final AuthController auth;
  final PlayerController player;
  final ThemeController theme;
  final LocalMusicController? localMusic;
  final CacheService? cache;
  final DownloadController? downloads;

  final bool lockUiStyle;

  void _openPlaybackSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaybackSettingsPage(
          api: api,
          auth: auth,
          player: player,

          showLyricPageSkipButtons:
              !isDesktopFormFactor &&
              !theme.carModeEnabled &&
              !theme.isAutomotiveDevice,
        ),
      ),
    );
  }

  void _openPersonalizationSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PersonalizationSettingsPage(
          themeController: theme,
          player: player,
          lockUiStyle: lockUiStyle,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: colorScheme.brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: colorScheme.brightness == Brightness.dark
            ? Brightness.dark
            : Brightness.light,
      ),

      child: Scaffold(
        appBar: AppBar(title: const Text('设置')),
        body: AnimatedBuilder(
          animation: Listenable.merge([
            auth,
            player,
            ?localMusic,
            theme,
            auth.vipClaim,
          ]),
          builder: (context, _) {
            var legacyGrouping = false;
            try {
              legacyGrouping = theme.legacySettingsGrouping;
            } catch (_) {}
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                  children: [
                    AccountSettingsSection(
                      api: api,
                      auth: auth,
                      onClaimVip: () => _claimVipNow(context),
                      onLogout: () => _confirmLogout(context),
                    ),

                    if (legacyGrouping) ...[
                      const SectionHeader(title: '播放'),
                      const SizedBox(height: 8),
                      SettingsCard(
                        children: [
                          SettingsTile(
                            icon: Icons.play_circle_outline_rounded,
                            title: '播放设置',
                            subtitle:
                                '${player.audioQuality.label}  '
                                '智能音质${player.smartQualityEnabled ? '开' : '关'}',
                            onTap: () => _openPlaybackSettings(context),
                          ),
                          const SettingsDivider(),
                          _buildSourceControls(context),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _buildStorageSection(context),
                      const SizedBox(height: 20),
                      _buildSearchSection(),
                      const SizedBox(height: 14),
                      _buildAppearanceSection(context),
                      const SizedBox(height: 20),
                    ] else ...[
                      const SectionHeader(title: '播放'),
                      const SizedBox(height: 8),
                      SettingsCard(
                        children: [
                          SettingsTile(
                            icon: Icons.play_circle_outline_rounded,
                            title: '播放设置',
                            subtitle:
                                '${player.audioQuality.label}  '
                                '智能音质${player.smartQualityEnabled ? '开' : '关'}',
                            onTap: () => _openPlaybackSettings(context),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _buildSearchSection(),
                      const SizedBox(height: 14),
                      _buildAppearanceSection(context),
                      const SizedBox(height: 20),
                      const SectionHeader(title: '音乐源'),
                      const SizedBox(height: 8),
                      SettingsCard(children: [_buildSourceControls(context)]),
                      const SizedBox(height: 20),
                      _buildStorageSection(context),
                      const SizedBox(height: 20),
                    ],

                    if (isDesktopFormFactor) const DesktopSettingsSection(),

                    AboutSettingsSection(api: api),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSourceControls(BuildContext context) {
    return AnimatedBuilder(
      animation: SourceManager.instance,
      builder: (context, _) {
        final active = SourceManager.instance.activeSources;
        final label = active.isEmpty
            ? '未启用任何音源'
            : active.map((a) => a.displayName).join('  ');
        return Column(
          children: [
            SettingsSwitchTile(
              icon: Icons.hub_rounded,
              title: '其他音乐源',
              subtitle: SourceManager.instance.otherSourcesEnabled
                  ? '已开启：搜索可用 bilibili源与自定义源'
                  : '关闭时只使用默认音源',
              value: SourceManager.instance.otherSourcesEnabled,
              onChanged: (v) => SourceManager.instance.setOtherSourcesEnabled(v),
            ),
            if (SourceManager.instance.otherSourcesEnabled) ...[
              const SettingsDivider(),
              SettingsTile(
                icon: Icons.tune_rounded,
                title: '音乐源管理',
                subtitle: label,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SourceManagerPage()),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildStorageSection(BuildContext context) {
    return StorageSettingsSection(
      downloads: downloads,
      player: player,
      onOpenManager: () => _showCacheManagement(context),
    );
  }

  Widget _buildSearchSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: '搜索'),
        const SizedBox(height: 8),
        SettingsCard(
          children: [
            SettingsSwitchTile(
              icon: Icons.local_fire_department_rounded,
              title: '显示热搜',
              subtitle: '在搜索页展示热搜榜单（默认关闭）',
              value: theme.showHotSearch,
              onChanged: theme.setShowHotSearch,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAppearanceSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: '外观与个性化'),
        const SizedBox(height: 8),
        SettingsCard(
          children: [
            SettingsTile(
              icon: Icons.palette_rounded,
              title: '主题与显示',
              subtitle: '${theme.themeModeLabel}  ${_fontLabel(theme.appFont)}',
              onTap: () => _openPersonalizationSettings(context),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showCacheManagement(BuildContext context) async {
    final cache = this.cache;
    final downloads = this.downloads;

    if (isDesktopFormFactor) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return Dialog(
            backgroundColor: Theme.of(dialogContext).colorScheme.surface,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: CacheManagementSheet(
                  cache: cache,
                  downloads: downloads,
                  player: player,
                  isDialog: true,
                ),
              ),
            ),
          );
        },
      );
      return;
    }

    await showCoolBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) {
        return CacheManagementSheet(
          cache: cache,
          downloads: downloads,
          player: player,
        );
      },
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('退出登录'),
          content: const Text('确定要退出当前账号吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('退出登录'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;
    await auth.logout();
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _claimVipNow(BuildContext context) async {
    final result = await auth.vipClaim.claimNow(auth.session);
    if (!context.mounted) return;

    switch (result.status) {
      case VipClaimStatus.success:
        Toast.success(result.message);
        break;
      case VipClaimStatus.alreadyClaimed:
        Toast.info(result.message);
        break;
      case VipClaimStatus.failed:
        Toast.error(result.message);
        break;
      default:
        if (result.message.isNotEmpty) Toast.show(result.message);
        break;
    }
  }
}

String _fontLabel(String appFont) {
  for (final option in ThemeController.appFontOptions) {
    if (option.$1 == appFont) return option.$2;
  }
  return ThemeController.appFontOptions.first.$2;
}
