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
import '../cool/cool_widgets.dart';

/// 设置主页面：只做「目录」。
///
/// 每个分节长度控制在 1–4 项，最长的「播放」与「外观与个性化」下沉到二级页，
/// 「存储与下载」合并成一个分节；桌面端内容列限制最大宽度，避免卡片横跨
/// 整个窗口。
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

  /// 免登录模式不能切到 MD3（游客壳层只实现 CQ 形态），隐藏主题切换。
  final bool lockUiStyle;

  void _openPlaybackSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaybackSettingsPage(
          api: api,
          auth: auth,
          player: player,
          // 歌词页切歌键只服务手机/平板形态：PC 与车机（车机模式或车机
          // 设备）均无移动端歌词页底栏，隐藏开关避免「看得到但无效」。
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
    final cool = ThemeController.instance.isCoolQuack;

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
      // —— Material 3 设置页骨架 ——
      // 旧实现：AppBar + ListView + 自绘 SectionHeader（主色粗体小标题）
      // + 一堆圆角卡片。
      // 新实现用 M3 的 setting 语义：
      //  顶部 AppBar（small）只放标题与返回；
      //  内容限宽 800（M3 表单/设置推荐的 expanded 内容宽度），顺序仍是
      //   账号 → 播放 → 存储 → 外观 → 关于；
      //  分区标题由 M3 `labelLarge` + secondary 色承担，不再用主色加粗
      //   制造「主色滥用」。
      child: Scaffold(
        backgroundColor: cool ? Colors.transparent : null,
        appBar: cool ? null : AppBar(title: const Text('设置')),
        body: Stack(
          children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: Listenable.merge([
                  auth,
                  player,
                  ?localMusic,
                  theme,
                  auth.vipClaim,
                ]),
                builder: (context, _) {
                  final top = cool
                      ? MediaQuery.paddingOf(context).top + 76
                      : 8.0;
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(16, top, 16, 120),
                        children: [
                          // 账号
                          AccountSettingsSection(
                            api: api,
                            auth: auth,
                            onClaimVip: () => _claimVipNow(context),
                            onLogout: () => _confirmLogout(context),
                          ),
                          // 播放（二级页）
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
                              // 音乐源：放在播放设置下方（一级入口）。
                              AnimatedBuilder(
                                animation: SourceManager.instance,
                                builder: (context, _) {
                                  final active =
                                      SourceManager.instance.activeSources;
                                  final label = active.isEmpty
                                      ? '未启用任何音源'
                                      : active
                                            .map((a) => a.displayName)
                                            .join('  ');
                                  return Column(
                                    children: [
                                      SettingsSwitchTile(
                                        icon: Icons.hub_rounded,
                                        title: '其他音乐源',
                                        subtitle:
                                            SourceManager
                                                .instance
                                                .otherSourcesEnabled
                                            ? '已开启：搜索可用 bilibili源与自定义源'
                                            : '关闭时只使用默认音源',
                                        value: SourceManager
                                            .instance
                                            .otherSourcesEnabled,
                                        onChanged: (v) => SourceManager.instance
                                            .setOtherSourcesEnabled(v),
                                      ),
                                      if (SourceManager
                                          .instance
                                          .otherSourcesEnabled) ...[
                                        const SettingsDivider(),
                                        SettingsTile(
                                          icon: Icons.tune_rounded,
                                          title: '音乐源管理',
                                          subtitle: label,
                                          onTap: () =>
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      const SourceManagerPage(),
                                                ),
                                              ),
                                        ),
                                      ],
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          // 存储与下载（下载位置 + 下载音质 + 缓存管理）
                          StorageSettingsSection(
                            downloads: downloads,
                            player: player,
                            onOpenManager: () => _showCacheManagement(context),
                          ),
                          // 外观与个性化（二级页）
                          const SectionHeader(title: '外观与个性化'),
                          const SizedBox(height: 8),
                          SettingsCard(
                            children: [
                              SettingsTile(
                                icon: Icons.palette_rounded,
                                title: '主题与显示',
                                subtitle:
                                    '${theme.themeModeLabel}  '
                                    '${fontScaleLabel(theme.fontScale)}字号',
                                onTap: () =>
                                    _openPersonalizationSettings(context),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          // 搜索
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
                          const SizedBox(height: 20),
                          // 桌面（仅桌面形态：托盘 + 登录自启 + 窗口重置）
                          if (isDesktopFormFactor)
                            const DesktopSettingsSection(),
                          // 关于与诊断
                          AboutSettingsSection(api: api),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (cool)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: CoolFloatingTopBar(
                  title: '设置',
                  onBack: () => Navigator.of(context).maybePop(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 打开缓存管理页：CQ 下统一为普通二级页面 + 液态玻璃顶栏。
  Future<void> _showCacheManagement(BuildContext context) async {
    final cache = this.cache;
    final downloads = this.downloads;
    if (!ThemeController.instance.isCoolQuack) {
      if (isDesktopFormFactor) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            return Dialog(
              backgroundColor: Theme.of(dialogContext).colorScheme.surface,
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
      } else {
        await showCoolBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          backgroundColor: Theme.of(context).colorScheme.surface,
          builder: (_) => CacheManagementSheet(
            cache: cache,
            downloads: downloads,
            player: player,
          ),
        );
      }
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CoolSettingsScaffold(
          title: '缓存管理',
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              children: [
                CacheManagementPageBody(
                  cache: cache,
                  downloads: downloads,
                  player: player,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await showCoolDialog<bool>(
      context: context,
      builder: (dialogContext) => CoolDialogPanel(
        title: '退出登录',
        children: [
          Text(
            '确定要退出当前账号吗？',
            style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
              color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: CoolDialogButton(
                  label: '取消',
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CoolDialogButton(
                  label: '退出登录',
                  primary: true,
                  destructive: true,
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await auth.logout();
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _claimVipNow(BuildContext context) async {
    final result = await auth.vipClaim.claimNow(auth.session);
    if (!context.mounted) return;
    // 使用全局 Toast 而非 Scaffold SnackBar，避免随页面返回动画一起位移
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
        // 领取结果可能被身份守卫整份丢弃（领取在途时切了号，见
        // VipBackgroundTask._performClaim），此时 message 为空：弹一个空气泡
        // 只会让人以为「点了没反应」，直接静默。
        if (result.message.isNotEmpty) Toast.show(result.message);
        break;
    }
  }
}
