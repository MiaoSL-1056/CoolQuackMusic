import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../core/utils/app_haptics.dart';
import '../../services/music_api.dart';
import '../../services/app_update_service.dart';
import '../../models/app_version.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../cool/cool_sheet.dart';
import '../widgets/toast.dart';
import '../adaptive_layout.dart';
import '../../controllers/theme_controller.dart';
import '../theme/squircle.dart';

/// 许可页只覆盖本地化标题/数量文案，页面结构与 Flutter 官方 LicensePage
/// 保持一致；中文标题比默认的 "Licenses" 更明确。
class _LicenseMaterialLocalizations extends DefaultMaterialLocalizations {
  const _LicenseMaterialLocalizations();

  @override
  String get licensesPageTitle => '开放源代码许可';

  @override
  String licensesPackageDetailText(int licenseCount) => licenseCount == 1
      ? '1 项许可'
      : '$licenseCount 项许可';
}

class _LicenseMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _LicenseMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture<MaterialLocalizations>(
        const _LicenseMaterialLocalizations(),
      );

  @override
  bool shouldReload(_LicenseMaterialLocalizationsDelegate old) => false;
}

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, required this.api});

  final MusicApi api;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  void _openChangelog(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const _AboutChangelogPage(),
      ),
    );
  }

  static const _ignoredUpdateKey = 'app_update_ignored_version';

  Future<void> _checkUpdate(BuildContext context) async {
    if (!AppUpdateService.isSupportedPlatform) {
      Toast.info('当前平台不支持在线更新');
      return;
    }
    Toast.info('正在检测更新...');
    try {
      final service = AppUpdateService();
      final version = await service.checkForUpdate(manual: true);
      if (!mounted) return;
      if (version == null) {
        Toast.success('当前已是最新版本');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final ignored = prefs.getString(_ignoredUpdateKey);
      if (ignored == version.versionName) {
        Toast.info('已忽略 v${version.versionName} 的更新');
        return;
      }
      if (!context.mounted) return;
      final choice = await _showUpdateFoundDialog(context, version);
      if (choice == 'update') {
        await service.downloadAndInstall(version);
      } else if (choice == 'never') {
        await prefs.setString(_ignoredUpdateKey, version.versionName);
        Toast.success('以后不再提示 v${version.versionName} 的更新');
      }
    } catch (e) {
      if (mounted) {
        Toast.error(
          '检测更新失败：${e is StateError ? e.message : friendlyUpdateError('$e')}',
        );
      }
    }
  }

  Future<String?> _showUpdateFoundDialog(
    BuildContext context,
    AppVersionInfo version,
  ) {
    return showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'update',
      barrierColor: Colors.black.withValues(alpha: .5),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (ctx, _, __) {
        final scheme = Theme.of(ctx).colorScheme;
        return Center(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              24,
              22,
              MediaQuery.viewInsetsOf(ctx).bottom + 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: CoolAppleDialogPanel(
                title: '发现新版本！',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'v${version.versionName} 更新内容',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 300),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.onSurface.withValues(alpha: .05),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: SingleChildScrollView(
                          child: Text(
                            version.updateContent.trim().isEmpty
                                ? '新版本已发布，建议更新。'
                                : version.updateContent.trim(),
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.55,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: CoolAppleDialogButton(
                            label: '不，我拒绝',
                            onPressed: () => Navigator.of(ctx).pop('skip'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: CoolAppleDialogButton(
                            label: '更新',
                            primary: true,
                            onPressed: () => Navigator.of(ctx).pop('update'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Tooltip(
                          message: '以后不弹出',
                          child: Material(
                            color: scheme.onSurface.withValues(alpha: .10),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.of(ctx).pop('never'),
                              child: SizedBox(
                                width: 50,
                                height: 50,
                                child: Icon(
                                  Icons.check_rounded,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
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
      },
    );
  }

  void _openLicenses(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) {
          final theme = Theme.of(pageContext);
          final scheme = theme.colorScheme;
          // CQ 的 scaffoldBackgroundColor 是全透明的（靠壳层底色透出玻璃），
          // 直接 showLicensePage 会让许可页面浮在透明背景上。这里只给许可
          // 路由套一层局部 Theme：Scaffold / AppBar / 卡片全部换成不透明
          // surface，M3 与 CQ、日间与夜间都能读清，且不动全局主题。
          return Localizations.override(
            context: pageContext,
            delegates: const [_LicenseMaterialLocalizationsDelegate()],
            child: Theme(
              data: theme.copyWith(
                textTheme: theme.textTheme.copyWith(
                  bodySmall: theme.textTheme.bodySmall?.copyWith(fontSize: 15),
                  bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 16),
                ),
                scaffoldBackgroundColor: scheme.surface,
                canvasColor: scheme.surface,
                cardColor: scheme.surface,
                appBarTheme: theme.appBarTheme.copyWith(
                  backgroundColor: scheme.surface,
                  surfaceTintColor: Colors.transparent,
                  foregroundColor: scheme.onSurface,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                ),
              ),
              child: LicensePage(
                applicationName: AppConfig.appName,
                applicationVersion: 'v${AppConfig.appVersion}',
                applicationLegalese: 'MiaoSL',
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: AdaptiveContentPadding(
        child: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            title: const Text('关于'),
            surfaceTintColor: Colors.transparent,
            backgroundColor: colorScheme.surface,
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
              child: Column(
                children: [
                  const _AppLogo(),
                  const SizedBox(height: 14),
                  Text(
                    AppConfig.appName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 27,
                      letterSpacing: -.4,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const _AboutRepoLink(),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _AboutMenuCard(
                children: [
                  _AboutMenuRow(
                    label: '检查更新',
                    trailing: Text(
                      'v${AppConfig.appVersion}',
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () => _checkUpdate(context),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _AboutMenuCard(
                children: [
                  _AboutMenuRow(
                    label: '更新日志',
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: .65),
                    ),
                    onTap: () => _openChangelog(context),
                  ),
                  Divider(
                    height: 1,
                    indent: 18,
                    endIndent: 18,
                    color: colorScheme.outlineVariant.withValues(alpha: .28),
                  ),
                  _AboutMenuRow(
                    label: '开放源代码许可',
                    trailing: Icon(
                      Icons.open_in_new_rounded,
                      size: 17,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: .75),
                    ),
                    onTap: () => _openLicenses(context),
                  ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 22, 16, 0),
              child: _AboutFooter(),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: ThemeController.instance.isCoolQuack ? 140 : 24,
            ),
          ),
        ],
      ),
    ),
  );
  }
}

/// 应用 Logo：亮色模式用 logo_light.png，暗色模式用 logo_dark.png。
class _AppLogo extends StatelessWidget {
  const _AppLogo();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // 明暗模式各用一张图：亮色模式用亮色 logo，暗色模式用暗色 logo。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 84,
      height: 84,
      decoration: ShapeDecoration(
        shape: squircle(20),
        shadows: [
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: .16),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: squircle(20)),
        child: Image.asset(
          isDark ? 'lib/assets/logo_dark.png' : 'lib/assets/logo_light.png',
          fit: BoxFit.cover,
          width: 84,
          height: 84,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: colorScheme.primaryContainer,
              child: Icon(
                Icons.music_note_rounded,
                size: 48,
                color: colorScheme.primary,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 应用名下方的仓库链接：只展示仓库名简写，不加「仓库 / GitHub」标签。
class _AboutRepoLink extends StatelessWidget {
  const _AboutRepoLink();

  static const String url = 'https://github.com/MiaoSL-1056/CoolQuackMusic';
  static const String display = 'CoolQuackMusic';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      link: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openAboutLink(context, url),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  display,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.primary,
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    decoration: TextDecoration.underline,
                    decorationColor: scheme.primary.withValues(alpha: .35),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.open_in_new_rounded,
                size: 15,
                color: scheme.primary.withValues(alpha: .85),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 打开外部链接：统一走已有 url_launcher 逻辑，失败时给出友好提示。
Future<void> _openAboutLink(BuildContext context, String url) async {
  AppHaptics.click(HapticCategory.navigation);
  final uri = Uri.tryParse(url);
  if (uri == null) {
    Toast.error('链接无效，无法打开');
    return;
  }
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    Toast.error('无法打开链接，请检查浏览器或网络后重试');
  }
}

class ChangelogVersion {
  const ChangelogVersion({
    required this.version,
    this.date,
    this.lines = const [],
  });

  /// 版本号，如 `v1.7.0`。
  final String version;

  /// 版本发布日期（若 markdown 中包含）。
  final String? date;

  /// 该版本的更新条目（已去掉 `- ` 前缀）。
  final List<String> lines;

  /// 关于页展示的最老版本（含）：比它更早的版本不再上屏。
  ///
  /// update.md 仍是全量发布历史（发版照常追加），这里只决定关于页铺到哪
  /// 一代——版本信息越滚越长会让这一页变成流水账。要放开更早历史改这里。
  static const String oldestShownVersion = 'v1.9';

  /// 解析 markdown 更新日志，按 `## vX.X.X` 分块。
  static List<ChangelogVersion> parse(String content) {
    final lines = content.replaceAll('\r\n', '\n').split('\n');
    final versions = <ChangelogVersion>[];
    var currentVersion = <String, dynamic>{};
    var currentLines = <String>[];

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.startsWith('## ') && line.contains(RegExp(r'v\d+\.\d+'))) {
        if (currentVersion.isNotEmpty) {
          versions.add(ChangelogVersion(
            version: currentVersion['version'] as String,
            date: currentVersion['date'] as String?,
            lines: List<String>.from(currentLines),
          ));
        }
        final header = line.substring(3).trim();
        final match = RegExp(r'(v\d+\.\d+(?:\.\d+)?)(.*)').firstMatch(header);
        currentVersion = {
          'version': match?.group(1) ?? header,
          'date': (match?.group(2) ?? '').trim().replaceAll(
                RegExp(r'^[\s\-—:：]+'),
                '',
              ),
        };
        currentLines = [];
        continue;
      }

      if (currentVersion.isEmpty) continue;
      if (line.isEmpty) continue;
      if (line.startsWith('# ')) continue;

      if (line.startsWith('- ') || line.startsWith('* ')) {
        currentLines.add(line.substring(2).trim());
      } else if (RegExp(r'^\d+\.\s+').hasMatch(line)) {
        currentLines.add(line.replaceFirst(RegExp(r'^\d+\.\s+'), '').trim());
      }
    }

    if (currentVersion.isNotEmpty) {
      versions.add(ChangelogVersion(
        version: currentVersion['version'] as String,
        date: currentVersion['date'] as String?,
        lines: List<String>.from(currentLines),
      ));
    }

    return versions;
  }

  /// 解析并只保留关于页要展示的版本（[oldestShownVersion] 及更新）。
  ///
  /// 顺序沿用 update.md（新版本在前），页面据此把最新一版默认展开。
  static List<ChangelogVersion> parseForAbout(String content) {
    return [
      for (final version in parse(content))
        if (_compareVersions(version.version, oldestShownVersion) >= 0) version,
    ];
  }

  /// 版本号比较（`v1.2.3` 形态，段数不足按 0 补）：a > b 返回正数、相等 0、
  /// a < b 返回负数。非数字段（如 `v2.4.0-beta`）按前缀数字解析。
  static int _compareVersions(String a, String b) {
    List<int> segments(String version) => [
      for (final segment
          in version.replaceFirst(RegExp(r'^[vV]'), '').split('.'))
        int.tryParse(RegExp(r'^\d+').stringMatch(segment) ?? '') ?? 0,
    ];
    final left = segments(a);
    final right = segments(b);
    for (var i = 0; i < 3; i++) {
      final l = i < left.length ? left[i] : 0;
      final r = i < right.length ? right[i] : 0;
      if (l != r) return l - r;
    }
    return 0;
  }
}

/// 关于页展示的更新日志（新版本在前；首项默认展开，历史版本默认收起）。
///
/// 与根目录 [update.md] 同步维护：发版时两处都要加上本版条目。
const List<_ChangelogVersion> _aboutChangelog = [
  _ChangelogVersion(
    tag: 'v2.0.9',
    expanded: true,
    body: '下载改为底部上滑选音质（B 站下载弹层一屏全部展示）；新增 A-B 复读与睡眠定时渐弱；'
        '汉仪文黑改双字重（Regular/Bold）；显示热搜开关还原并加大分区间距。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.8',
    expanded: false,
    body: '修复：更新检测断网提示、播放页收起拖沓与闪烁、转场背景闪下方页面、汉仪文黑字形缺陷、'
        '设置开关过高；优化音频缓冲（起播更快、seek 回退缓冲）、歌词缓存原子写，清理死代码。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.7',
    expanded: false,
    body: '修复：CQ 播放页收起动画沿用 MD3 整页下滑；下拉关闭、转场闪下方页面与旋转背景掉帧；'
        'bilibili 音源直连 B 站官方接口恢复可用；桌面侧栏排行榜/电台错位一档；车机大字号布局溢出；'
        'B 站搜索恢复排序/时长筛选；清理死代码与静态告警，全量测试全部通过。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.6',
    expanded: false,
    body: '修复：自动更新与更新检测失效（历史 tag 被误判为空仓库、启动无自动检查、Android 更新只跳浏览器）；'
        'Android 更新改为应用内下载并自动拉起安装器；兼容历史“版本号+构建号”tag；'
        '新增启动后静默检查更新（24 小时一次，失败不打扰）。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.5',
    expanded: false,
    body: '修复：汉仪文黑 85W 减细后恢复可选；优化：转场固定背景只在动画期间绘制、静止只留根视口一层；'
        '迷你播放胶囊拖动/回弹只改位移不重建玻璃面板，动画更顺滑。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.4',
    expanded: false,
    body: '修复：页面转场时旧页面透过透明新页面露出的问题（路由加固定背景层，不随页面移动；旧页仍保持不动）。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.3',
    expanded: false,
    body: '修复：页面转场新页从右滑入、旧页不动；移除过粗的汉仪文黑选项；播放队列弹层最高高度减半；'
        '底部胶囊向下滑动不弹动；滑出侧边栏恢复震动；切换日夜按钮右移；'
        '底部播放页收起改用 MD3 简洁下滑动画；转场与壳层滑动加重绘边界提升帧率。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.2',
    expanded: false,
    body: '修复：液态玻璃恢复 premium 档；汉仪文黑 85W 真正生效；页面转场新页右滑入且旧页左滑出；'
        '收藏列表本地缓存秒开并后台刷新；播后音频缓存等待缩短到 5 秒；字体大小选择框改底部弹出；'
        '新增中击震动档并移除无关导航震动。',
  ),
  _ChangelogVersion(
    tag: 'v2.0.1',
    expanded: false,
    body: '修复：汉仪文黑 85W 仅用于标题、许可页作者 MiaoSL 并加大；侧栏“本地”与收藏页一致；'
        '侧栏半露卡住与推荐页横排被拉偏；播放页收起改为展开动画完全倒放；胶囊跟手阻尼回弹与点击/快速上划进页；'
        '切换页面旧页残影；设置选择框改底部弹出、底部弹层加高、提示 4 秒关闭；登录 20028 误报；移除导航震动。'
        '优化：音乐源页与在线导入/选择下载位置弹窗改苹果大圆角高磨砂玻璃；降低玻璃质量档位减轻卡顿。'
        '新增：关于页“检查更新”与更新提醒弹窗（支持以后不弹出）。',
  ),
  _ChangelogVersion(
    tag: 'v2.0',
    expanded: false,
    body: '以 v1.31 为基线的稳定版：应用字体可选思源黑体 / 汉仪文黑 85W（原神游戏内字体） / 系统字体；'
        '添加登录页“但我并不需要”免登录模式、侧栏“本地音乐”入口（列表与推荐页一致，免登录默认本地）、'
        '搜索按钮改普通放大镜与“显示热搜”开关（默认关闭）、其他音乐源默认开启且免登录默认网易云、登录页亮暗主题跟随；'
        '修复输入框/搜索框要点两下聚焦、手机号多账号 34176 候选选择、酷狗 20028 安全验证提示；'
        '自定义背景只保留根视口一层；关于页文案与仓库简写调整。',
  ),
  _ChangelogVersion(
    tag: 'v1.31',
    expanded: false,
    body: '重做全局背景：修复白天模式黑色压图，补齐 M3 壳层、首页、我的、推荐歌单、新歌、搜索、歌曲详情、关于/更新日志页面透明，自定义背景图真正全局持续显示；'
        'CQ 根页签右滑改用原始指针监听，横向歌单与缓存内容下也能可靠打开侧栏；'
        'CQ 登录页补状态栏图标与根路由返回行为；许可页中文化与更新日志紧凑列表；'
        '侧栏震动去重，并补充右滑/背景/登录状态栏回归测试。',
  ),
  _ChangelogVersion(
    tag: 'v1.30',
    expanded: false,
    body: 'CQ 主内容区右滑恢复打开侧栏；退出页面改为短暂停顿；滚动内容中的玻璃账号卡与歌单横幅改为实时磨砂，修复白天模式发黑；'
        '降低玻璃折射强度，减轻边缘文字扭曲；自定义背景图升级为全局背景，背景光斑恢复白色；'
        'CQ 登录页按深色参考图重做；关于页简介改为仓库链接，开源许可改用不透明可读页面，更新日志改为版本卡片列表；'
        'CoolQuack 与 MD3 分别记忆启动页，MD3 切到 CQ 默认收藏；歌词视口上下边缘渐隐，字号弹层去掉双层框和百分比气泡；'
        '各操作补充可配置震动反馈。',
  ),
  _ChangelogVersion(
    tag: 'v1.29',
    expanded: false,
    body: '修复账号恢复/切号缓存竞态、CQ 收藏列表红心同步、各类旧请求覆盖；'
        'Android 音频采集安全释放与权限 Future 收尾；播放页/首页动画尊重减少动画；'
        'M3 宽屏播放入口、CQ 抽屉边缘手势、分页重试、历史/统计重试、窄屏 M3 布局；'
        '补齐 macOS network entitlement、Windows Rust 配置、iOS Intel 模拟器与发布门禁。',
  ),
  _ChangelogVersion(
    tag: 'v1.28',
    expanded: false,
    body: 'CQ 大面积玻璃恢复真实折射并降低磨砂云团，消除被折射文字的灰边；'
        '液态玻璃开关关闭后改为磨砂玻璃（仅关闭折射）；'
        '设置页等页面转场用不透明背景+水平滑入，不再透明重合；'
        '主题切换新增“深色界面”开关并强制壳层刷新；修正根层包装导致 CQ 全局底色此前不生效的问题；全应用圆角升级为苹果式大圆角。',
  ),
  _ChangelogVersion(
    tag: 'v1.27',
    expanded: false,
    body: 'CQ 切页去灰闪，玻璃改为实时模糊并去除白色高光/灰边与锯齿，新增液态玻璃开关；'
        '侧栏和底部长播放框在页面间常驻，移除右下角圆唱片；设置分类容器化、去多余副标题，关于页与登录页重构；'
        '启动页「下载」修复；MD3 字体还原并调整我的页标题；音质选择按钮文字居中。',
  ),
  _ChangelogVersion(
    tag: 'v1.26',
    expanded: false,
    body: '液态玻璃去掉白色边缘高光与灰色暗边，改为高饱和折射颜色并加入少量磨砂；详情弹层更不透明、顶部留白加大；'
        'CQ 侧栏取消独立底色和边框；修复 CQ 深浅色切换、定位滚动抽搐、登录页重复叉号；'
        '底栏迷你播放器整框上下拖动，整页从胶囊展开成播放页并收回。',
  ),
  _ChangelogVersion(
    tag: 'v1.25',
    expanded: false,
    body: 'CoolQuack 侧边栏缩窄、展开收起加速、选中项玻璃胶囊；新增明暗切换；推荐页改为整页纵向（推荐→新歌速递→排行榜→电台）；'
        '底部胶囊支持放大进入播放页与收起动画，右上加玻璃定位；设置与弹层玻璃化；'
        '我的页显示用户信息/未登录状态；登录页简洁化；歌曲列表长按操作面板；搜索加载更多移至列表底部；'
        '当前播放高亮贴边并保留封面边距；MD3 字体与 CQ 一致。',
  ),
  _ChangelogVersion(
    tag: 'v1.24',
    expanded: false,
    body: 'CoolQuack 主页去掉标题栏下方的收藏/下载按钮；主页右划拉出侧边栏、左划收回（不变暗）；'
        '推荐页改用 MD3 首页结构并保留 squircle 圆角；标题栏及搜索栏的搜索按钮简化为放大镜图标。',
  ),
  _ChangelogVersion(
    tag: 'v1.23',
    expanded: false,
    body: '默认主题改为 CoolQuack，原默认改名 MD3主题；两套主题的普通圆角全部改为连续曲率 squircle（同心圆角）；'
        'CoolQuack 新增简洁推荐页、重做侧边栏（主页/我的/推荐 + 设置/关于，贴边推出不变暗）与顶部/底部玻璃虚化；'
        '唱片圆形、队列选中项贴边；播放器恢复 Material 实心图标；进度条去半透明圆点、音质框统一半透明灰；'
        'B站清晰度显示实际画质并移除不可达档位；启动页选项随主题变化、CQ 隐藏主题色切换、设置彩色图标、字体同步 MD3；'
        '自定义背景仅作用于播放页。',
  ),
  _ChangelogVersion(
    tag: 'v1.22',
    expanded: false,
    body: '浅色模式次要文字对比度提到 4.66:1、强调蓝提到 5.11:1（标准文本 ≥4.5:1）；'
        'CoolPress 按压与侧边栏 peek/展开的弹簧动画尊重系统「减弱动效」，降级为直接落位。',
  ),
  _ChangelogVersion(
    tag: 'v1.21',
    expanded: false,
    body: '默认开屏改为极简「收藏」页（单列收藏歌曲）；侧边栏精简为「首页 / 我的 / 设置」，'
        '左边缘拖拽轻量露出（peek）后继续拖或点击展开、松手弹簧回弹，主内容轻微位移变暗；'
        '中性极简配色（#F5F5F7 / #1C1C1E / #007AFF）；底层保留 squircle 连续曲率；'
        '菜单/搜索圆钮、侧边栏、迷你播放器胶囊使用液态玻璃；弹簧按压与流体动效。',
  ),
  _ChangelogVersion(
    tag: 'v1.20',
    expanded: false,
    body: 'CoolQuack 主题整体重写（第一批）：弃用旧皮肤，新建独立设计系统（暖纸底/墨色/琥珀）；'
        '新壳层（大标题 + 玻璃图标按钮 + 玻璃 dock + 唱片）、新首页（每日推荐大图/歌单横排/热门排行/推荐卡片 + 推荐/排行榜/电台分区）、'
        '新我的页（头像卡 / 鸭子图标入口 / 云盘 / 歌单分组）；组件换 squircle + liquid_glass_widgets 玻璃 + Lucide 图标 + 弹簧按压。'
        '搜索/播放/设置/关于/歌单详情下一批重写。',
  ),
  _ChangelogVersion(
    tag: 'v1.19',
    expanded: false,
    body: '字体改为思源黑体（Source Han Sans SC / Noto Sans SC）并恢复原字重；圆角全面替换为 Apple 连续曲率 squircle（RoundedSuperellipseBorder），'
        '导航内层保持同心圆角；CoolQuack 导航层使用 liquid_glass_widgets 真实液态玻璃（底栏/搜索栏/设置按钮/导入弹窗）；'
        '底部切页改 GlassSpring 弹簧物理，设置按钮按压缩放，减弱动效时降级。',
  ),
  _ChangelogVersion(
    tag: 'v1.18',
    expanded: false,
    body: '回退自制液态玻璃参数，直接移植 SaltUI 令牌（Salt 配色、8/16/24 圆角、16/12/24 字号、玻璃 tint 与 16 模糊）；'
        '移除自制渐变与卡片模糊，设置/关于/主题卡片改 Salt RoundedColumn 结构；'
        '字体移除 MiSans Semibold/Bold，仅保留 Regular/Medium，正文行高 1.5，标题/按钮/标签字重降为 500/600，修复文字过粗成团。',
  ),
  _ChangelogVersion(
    tag: 'v1.17',
    expanded: false,
    body: '字体全部改为 MiSans；修复网易云封面（网络图片统一浏览器 UA）；修复 CoolQuack 搜索页与主页重合，'
        '搜索跳转统一淡入/上浮/缩放动画；搜索页“音乐源”文字调细；CoolQuack 继续 Salt Player 液态玻璃化：'
        'Lucide 图标、玻璃底栏、半透明色板、模糊封面背景、玻璃图标按钮、全局淡入缩放转场。',
  ),
  _ChangelogVersion(
    tag: 'v1.16',
    expanded: false,
    body: 'CoolQuack 主题升级为液态玻璃风格（半透明/模糊/大圆角/无硬描边），与 Google M3 区分并保留鸭子图标；'
        '搜索按钮独立并与左侧识曲按钮对称，主题色圆边框；默认字体改为 Inter + 霞鹜975黑体，设置加“使用系统字体”开关；'
        '小按钮去描边改色块；我的页分组展开动画；网易云封面逐首兜底；洛雪脚本导入兼容 /*! 头注释并增加镜像下载兜底。',
  ),
  _ChangelogVersion(
    tag: 'v1.15',
    expanded: false,
    body: '定位按钮缩小；B站控制栏回退居中并移除循环模式按钮（默认播完暂停）；搜索按钮放大为圆形并与搜索框圆角齐平；'
        '关于页放大 Logo/名称并在更新日志下方加回参考项目框；界面中的分隔点替换为空格；云盘图标改浅主题色底+空心线云；'
        '快捷卡片描边恢复；唱片恢复灰色未播放底轨；B站视频退后台/退出界面不暂停不切音乐，离开页面后继续、重进复用；'
        '全屏弹幕开关与播放页双向同步；唱片通过 Hero 跨页面持续显示并带移动动画。',
  ),
  _ChangelogVersion(
    tag: 'v1.14',
    expanded: false,
    body: 'CoolQuack 主题无黑框卡通化，谷歌风格配色默认关闭；首页/我的唱片固定、设置按钮固定、标题左右淡入滑入。'
        '搜索按钮改图五原图大圆角并贴合搜索框；音乐源直接显示 bilibili/网易云，源切换改灰色短线 Tab；移除来源标识框。'
        '唱片去高光/射线与两圈灰线；我的页图标大小回退、去灰色描边、云盘白底主题色大云；关于页紧凑化。'
        'B站强制专属播放器，上一曲/暂停/下一曲左移并新增列表/单曲/停止切换；弹幕不常亮；全屏按比例横屏；'
        '退后台音频续播并同步进度；修复播完报无源；网易云封面分批拉取；播放/暂停短淡入淡出；修复我的双击跳首页。',
  ),
  _ChangelogVersion(
    tag: 'v1.13',
    expanded: false,
    body: '应用名改为 CoolQuack，包名改为 coolquack.miaosl.cxy（仓库仍为 CoolQuackMusic）。'
        'CoolQuack 主题改为无黑框卡通风格，并固定启用谷歌风格配色；进度条回退到 v1.8 样式；'
        '搜索按钮改用图五鸭子（听歌识曲恢复原样）；唱片去掉高光/折射线只留毛玻璃，封面正确 1:1 裁剪；'
        '增大我的页四个图标；首页回退音乐推荐与滚动显隐，保留间距缩减；'
        '音乐默认保存到 /storage/emulated/0/酷鸭音乐，封面保存到 Pictures/CoolQuack；'
        '关于页精简并加入历史日志收纳框；移除 m3-expressive 分支。',
  ),
  _ChangelogVersion(
    tag: 'v1.12',
    expanded: false,
    body: '应用与 GitHub 仓库更名为 CoolQuackMusic。重置 CoolQuack 主题：固定默认主题色与日间模式，'
        '收藏/历史/本地/已下载改用图一–图四原图（无阴影），首页搜索按钮图五抠图并冒出，'
        '按钮改为卡通风格，切回默认全部复原。唱片玻璃外径至进度环外沿、其他页面右下对齐、'
        '定位按钮同尺寸置顶、封面 1:1 裁切；圆头与轨道同宽。首页“新歌速递”改为“音乐推荐”'
        '20 首，随上划展开/收起；B站源不加载歌词并始终使用 B站播放器；封面存相册，音乐存'
        '“酷鸭音乐”；去掉歌单统计框；底栏文字渐隐；新增致谢与上游关系及新免责声明。',
  ),
  _ChangelogVersion(
    tag: 'v1.11',
    expanded: false,
    body: '移除 CoolQuack 界面主题，恢复默认 Material 图标；保留新图标与图二默认封面。'
        '长按播放页封面可下载封面图；进度条改为自绘小圆头（点击播放淡入、随进度伸长），'
        '修复 Impeller 半透明圆头；B站选集按所选 cid 解析，修复切集仍播第一集；'
        '其他页面唱片放大并移到右下角（液态玻璃盘面），底栏胶囊实时跟手与图标过渡；'
        '应用图标自适应区域修正。',
  ),
  _ChangelogVersion(
    tag: 'v1.10',
    expanded: false,
    body: '新增「界面主题」：默认 / CoolQuack，CoolQuack 使用鸭子图标、按钮与封面素材，'
        '固定默认主题色 #6399FC，切回默认界面全部恢复；应用图标/关于页/GitHub Logo 换成新头像，'
        '默认唱片封面换成图二；B站播放页评论回到左滑第二页，第一页按音乐模式重排——进度条放到'
        '播放/暂停上方、全屏移入下方控制行、播放区不再有按钮，「看视频/听音乐」按钮更显眼；'
        '版本码口径修正。',
  ),
  _ChangelogVersion(
    tag: 'v1.9',
    expanded: false,
    body: '应用更名为 CoolQuack（现 CoolQuackMusic，包名 kggm.miaosl.cxy 保持不变）；'
        '默认主题色改为 #6399FC，旧默认配色自动跟随；'
        '关于页重排为「参考项目 → 免责声明 → 更新日志」，版本说明下方新增'
        'GitHub 仓库入口，历史版本收起时标题栏更紧凑；'
        'B站播放页重构：视频/封面切换与播放、弹幕、清晰度、选集、下载统一到'
        'B站专用控制条，消除大片空白并支持全屏；视频加载与切换提速（一次解析'
        '同时取画质与视频地址并缓存/预取，直连 CDN 优先、失败自动回退代理）；'
        '弹幕改用 canvas_danmaku 绘制并随视频同步，修复评论不显示（支持失败重试'
        '与加载更多）；下载、清晰度、选集、样式切换、评论失败等操作补齐提示。',
  ),
  _ChangelogVersion(
    tag: 'v1.8',
    expanded: false,
    body: 'bilibili源新增「视频样式 / 传统音乐样式」开关（设置 → 音乐源）；'
        '传统音乐样式下封面按 1:1 裁切（不拉伸）；'
        '新增外部音源歌词源：网易云直取，bilibili 通过网易云检索匹配。',
  ),
  _ChangelogVersion(
    tag: 'v1.7',
    expanded: false,
    body: 'B站源播放页改为专用布局：标题在封面上方、封面/视频原比例贴边；'
        '去掉歌词块/收藏/四个功能键，进度条与上下曲上移，'
        '下方为清晰度、弹幕、选集、视频/音乐下载；右滑显示评论；'
        '播放视频按钮带灰色圆角遮罩；视频页简约化并可全屏；'
        '音频/视频切换保持进度；下载的视频出现在「已下载 → 视频」。'
        '音源行简化为 [选择框] 音乐源 [开关]，去掉 B站筛选框，'
        '编号改为 〇一 bilibili源 / 〇二 网易云；顶部把手改白色。',
  ),
  _ChangelogVersion(
    tag: 'v1.6',
    expanded: false,
    body: '仅保留确定可用的音源，按 〇一、〇二 编号；'
        'B站视频播放、画质与音频下载移入原播放页（点击封面角标切换）；'
        '搜索栏下方音源行改为「图标 + 使用 + 选择框 + 音乐源 + 开关」；'
        '搜索框描边改为底栏胶囊同款灰色粗描边；'
        'B站筛选菜单改为大圆角。',
  ),
  _ChangelogVersion(
    tag: 'v1.5',
    expanded: false,
    body: '新增 O7–O10 音源（网易云官方 Web API，已实测搜索/播放/歌词可用）；'
        'B站视频页新增「下载音频」并可选音质。',
  ),
  _ChangelogVersion(
    tag: 'v1.4',
    expanded: false,
    body: '搜索结果支持「加载更多」（不再只有一页）；'
        '下载可选同时保存封面；B站源支持视频播放与画质选择，'
        '搜索页为 B站增加排序/时长筛选（其他源保持原样）；'
        '新增 O1–O6 系列音源（公开 Meting 实例）。',
  ),
  _ChangelogVersion(
    tag: 'v1.3',
    expanded: false,
    body: '新增内置「花濑音乐」音源（music.api.hoilai.cn）：'
        '搜索 + 播放地址，复用酷狗登录凭证，无需重复登录；'
        '音源管理页可单独扫码登录。'
        'B站封面统一裁成 1:1 显示。',
  ),
  _ChangelogVersion(
    tag: 'v1.2',
    expanded: false,
    body: 'B站源改用官方 stream 接口并按码率选轨，代理带上 '
        'type 与访问密钥（与参考站点一致），修复无法播放与下载；'
        '外部音源歌曲支持下载。'
        '音源开关关闭时搜索页不再显示该行；B站封面按原比例显示；'
        '搜索结果封面右移。',
  ),
  _ChangelogVersion(
    tag: 'v1.1.2',
    expanded: false,
    body: '修复脚本源桥接调用方式：JS 侧改用 sendMessage 通道，'
        '此前直接调用宿主函数导致脚本一执行就报错、初始化失败；'
        '音源管理页显示初始化失败的具体原因。',
  ),
  _ChangelogVersion(
    tag: 'v1.1.1',
    expanded: false,
    body: '修复音源初始化顺序错误（宿主 API 注入早于脚本执行）；'
        '播放器代理转发外部音源的请求头，解决 B站音频加载失败；'
        '移除独立的多源搜索与视频页，统一使用原搜索与原播放界面；'
        '搜索页音源选择改为「开关 + 下拉框」；搜索结果封面右移。',
  ),
  _ChangelogVersion(
    tag: 'v1.1',
    expanded: false,
    body: '新增自定义音源系统：支持洛雪（LX Music）与 MusicFree '
        '脚本，内置 B站源（搜索 / 音频 / 视频），多源聚合搜索与'
        '播放回退链；音源管理页可导入、启停、查看能力；'
        '设置新增「其他音乐源」总开关（默认关闭）。'
        '修复 B站取流的请求头与代理问题。',
  ),
  _ChangelogVersion(
    tag: 'v1.0',
    expanded: false,
    body: '正式版 1.0：独立包名与全新图标，版本号归位 1.0；'
        '自定义背景改为全局生效并修复切换闪屏；'
        '排行榜与电台在切页时释放图片缓存、封面未就绪先用音符占位，'
        '解决累积卡顿；分享文案去掉品牌行；'
        '清理全部历史品牌命名。',
  ),
  _ChangelogVersion(
    tag: 'v0.9',
    expanded: false,
    body: '完成 Material 3 重构：统一间距与圆角分级；搜索框统一为胶囊'
        '组件并加上移过渡；悬浮底栏支持跟手拖动与弹性落位；页面切换'
        '改为整页平移；新增动态取色与纯色主题开关；播放页重排按钮并'
        '改用亮暗双段进度条。',
  ),
];

/// 更新日志条目。
class _ChangelogVersion {
  const _ChangelogVersion({
    required this.tag,
    required this.body,
    required this.expanded,
  });

  final String tag;
  final String body;

  /// 首项默认展开，历史版本默认折叠。
  final bool expanded;
}

/// 单个版本的更新日志卡片：点击标题行展开/收起本版正文。
///
/// 最新版本用 [featured] 突出（主色描边、主色标题、展开态标签），历史版本
/// 各自独立折叠，不再把所有历史塞进同一个大 ExpansionTile。
class _ChangelogVersionCard extends StatefulWidget {
  const _ChangelogVersionCard({
    required this.entry,
    this.featured = false,
    this.initiallyExpanded = false,
  });

  final _ChangelogVersion entry;
  final bool featured;
  final bool initiallyExpanded;

  @override
  State<_ChangelogVersionCard> createState() => _ChangelogVersionCardState();
}

class _ChangelogVersionCardState extends State<_ChangelogVersionCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final featured = widget.featured;
    final headerColor = featured
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: .10),
            scheme.surface,
          )
        : Colors.transparent;
    return Material(
      color: scheme.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(featured ? 24 : 20),
        side: BorderSide(
          color: featured
              ? scheme.primary.withValues(alpha: .38)
              : scheme.outlineVariant.withValues(alpha: .8),
          width: featured ? 1.2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: headerColor,
            child: InkWell(
              onTap: () {
                AppHaptics.click(HapticCategory.control);
                setState(() => _expanded = !_expanded);
              },
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  featured ? 16 : 14,
                  featured ? 15 : 12,
                  10,
                  featured ? 13 : 10,
                ),
                child: Row(
                  children: [
                    if (featured) ...[
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: .14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          size: 18,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                widget.entry.tag,
                                style: (featured
                                        ? textTheme.titleLarge
                                        : textTheme.titleSmall)
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: featured
                                          ? scheme.primary
                                          : scheme.onSurface,
                                    ),
                              ),
                              if (featured) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(alpha: .14),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    '最新版本',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: scheme.primary,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            featured
                                ? '当前版本更新内容'
                                : _expanded
                                    ? '收起本版本更新内容'
                                    : '查看本版本更新内容',
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: _expanded ? .5 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        Icons.expand_more_rounded,
                        size: 22,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(
                          height: 1,
                          color: scheme.outlineVariant.withValues(alpha: .8),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          widget.entry.body,
                          style: (featured
                                  ? textTheme.bodyMedium
                                  : textTheme.bodySmall)
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.6,
                              ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// 关于页菜单容器：白色圆角卡片，条目左文字、右跳转/外链图标。
class _AboutMenuCard extends StatelessWidget {
  const _AboutMenuCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      decoration: ShapeDecoration(
        color: scheme.surface,
        shape: squircle(
          28,
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: .16),
          ),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .22 : .05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: squircle(28),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class _AboutMenuRow extends StatelessWidget {
  const _AboutMenuRow({
    required this.label,
    required this.trailing,
    required this.onTap,
  });

  final String label;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// 底部无容器区域：邮箱、项目仓库与参考项目。
class _AboutFooter extends StatelessWidget {
  const _AboutFooter();

  static const _links = <(String, String)>[
    ('kgka_Music_hl', 'https://github.com/umr-xiaomai/kgka_Music_hl'),
    ('shiyin-music', 'https://github.com/bamboostrip/shiyin-music'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '联系邮箱',
          style: textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        SelectableText(
          'sdrmzf@163.com',
          style: textTheme.bodyMedium?.copyWith(
            color: scheme.onSurface,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '感谢以下项目的作者与贡献者',
          style: textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        for (final (name, url) in _links)
          InkWell(
            onTap: () => _openAboutLink(context, url),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.primary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        decoration: TextDecoration.underline,
                        decorationColor: scheme.primary.withValues(alpha: .35),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.open_in_new_rounded,
                    size: 15,
                    color: scheme.primary.withValues(alpha: .8),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 18),
        Text(
          '作者 MiaoSL  v${AppConfig.appVersion}版本',
          style: textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// 历史版本列表：用一个表面承载所有版本行，行间细分隔线，避免几十张
/// 独立描边卡片把页面堆成“卡片墙”。
class _ChangelogHistoryList extends StatelessWidget {
  const _ChangelogHistoryList({required this.entries});

  final List<_ChangelogVersion> entries;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: scheme.outlineVariant.withValues(alpha: .55),
              ),
            _ChangelogHistoryRow(entry: entries[i]),
          ],
        ],
      ),
    );
  }
}

class _ChangelogHistoryRow extends StatefulWidget {
  const _ChangelogHistoryRow({required this.entry});

  final _ChangelogVersion entry;

  @override
  State<_ChangelogHistoryRow> createState() => _ChangelogHistoryRowState();
}

class _ChangelogHistoryRowState extends State<_ChangelogHistoryRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () {
            AppHaptics.click(HapticCategory.control);
            setState(() => _expanded = !_expanded);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Text(
                  widget.entry.tag,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  _expanded ? '收起' : '查看',
                  style: textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _expanded ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 21,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 15),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.entry.body,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// 更新日志二级页：展示当前版本与历史版本详情。
class _AboutChangelogPage extends StatelessWidget {
  const _AboutChangelogPage();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final latest = _aboutChangelog.isEmpty ? null : _aboutChangelog.first;
    final history = _aboutChangelog.length > 1
        ? _aboutChangelog.sublist(1)
        : const <_ChangelogVersion>[];
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final hasGlobalBackground =
        ThemeController.instance.backgroundEnabled &&
        ThemeController.instance.backgroundImagePath != null;
    return Scaffold(
      // CQ 或启用自定义背景时透出全局背景；卡片自身仍有不透明表面保证
      // 更新日志文字清晰。
      backgroundColor:
          ThemeController.instance.isCoolQuack || hasGlobalBackground
          ? Colors.transparent
          : scheme.surface,
      appBar: AppBar(
        title: const Text('更新日志'),
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          bottomInset +
              28 +
              (ThemeController.instance.isCoolQuack ? 96 : 0),
        ),
        children: [
          if (latest == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text(
                '暂无更新日志',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          if (latest != null)
            _ChangelogVersionCard(
              entry: latest,
              featured: true,
              initiallyExpanded: true,
            ),
          if (history.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 26, 4, 10),
              child: Row(
                children: [
                  Text(
                    '历史日志',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${history.length} 个版本',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            _ChangelogHistoryList(entries: history),
          ],
        ],
      ),
    );
  }
}
