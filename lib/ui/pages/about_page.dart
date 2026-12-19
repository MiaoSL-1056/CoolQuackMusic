import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../services/music_api.dart';
import '../widgets/toast.dart';
import '../adaptive_layout.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, required this.api});

  /// 应用仓库（CoolQuackMusic）。GitHub 链接由 AppConfig 单点维护，
  /// 与更新检查使用同一个仓库地址。
  static final Uri _repositoryUri = Uri.parse(AppConfig.githubRepoUrl);

  final MusicApi api;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  List<ChangelogVersion> _versions = const [];
  bool _changelogLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadChangelog();
  }

  Future<void> _loadChangelog() async {
    try {
      final content = await rootBundle.loadString('update.md');
      if (mounted) {
        setState(() {
          // 只铺较新的版本（见 ChangelogVersion.oldestShownVersion）：update.md
          // 仍是全量发布历史，关于页不再把老版本一路列到底。
          _versions = ChangelogVersion.parseForAbout(content);
          _changelogLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _changelogLoaded = true);
      }
    }
  }

  Future<void> _openRepository() async {
    final opened = await launchUrl(
      AboutPage._repositoryUri,
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      Toast.error('无法打开 GitHub 仓库链接');
    }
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
            child: Column(
              children: [
                const SizedBox(height: 12),
                _AppLogo(),
                const SizedBox(height: 16),
                Text(
                  AppConfig.appName,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '作者 MiaoSL',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '一个第三方酷狗概念版应用的 v${AppConfig.appVersion} 版本',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                // 版本说明下方：应用在 GitHub 的仓库链接（点击外部打开）。
                TextButton.icon(
                  onPressed: _openRepository,
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: Text(
                    AppConfig.githubRepoUrl.replaceFirst('https://', ''),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                      decorationColor: colorScheme.primary.withValues(
                        alpha: .4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 致谢与上游关系（含 MIT/上游权利声明）
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
              child: _TextCard(
                icon: Icons.favorite_rounded,
                title: '致谢与上游关系',
                body: '本项目早期基于 umr-xiaomai/kgka_Music_hl 与 '
                    'bamboostrip/shiyin-music 二次开发，感谢原作者的卓越工作。\n\n'
                    '经过 M3 界面重构、多音源聚合、B站播放页、桌面端适配、'
                    '本地音频引擎等重构，本仓库架构已与上游显著分化，'
                    '不再从上游同步，只围绕自己的多音乐源方向独立发展。\n\n'
                    '本仓库中作者原创部分采用 MIT 许可证；上游代码及第三方接口、'
                    '内容、商标等不属作者可授权范围，仍遵循原权利人条款。'
                    '若本声明与 LICENSE 冲突，以 LICENSE 及原权利人授权条款为准。',
              ),
            ),
          ),
          // 参考项目（独立成框，置于免责声明上方）
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
              child: _LinkCard(
                icon: Icons.link_rounded,
                title: '参考项目',
                links: const [
                  'https://github.com/umr-xiaomai/kgka_Music_hl',
                  'https://github.com/bamboostrip/shiyin-music',
                ],
              ),
            ),
          ),
          // 免责声明（法务文本，勿改写措辞）
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
              child: _TextCard(
                icon: Icons.gavel_rounded,
                title: '免责声明',
                body: '本项目为独立第三方技术学习项目，按“现状”提供，不托管、不分发任何媒体内容，'
                    '仅通过第三方接口解析。作者原创部分采用 MIT 许可证；上游代码、第三方接口、'
                    '内容及商标仍受原权利人条款约束，本声明不修改仓库 LICENSE。\n\n'
                    '使用者应自行确保行为合法合规，不得用于侵权、绕过付费或未经授权传播；'
                    '商业使用、再分发前应自行取得必要授权。在适用法律允许范围内，作者不对'
                    '使用或无法使用本项目产生的间接损害负责，但依法不能排除的责任除外。'
                    '权利人可提交权属证明通知移除。使用即视为知悉上述风险并自行承担合规责任。'
                    '本声明不构成法律意见。',
              ),
            ),
          ),
          // 更新日志（置于免责声明与参考项目框下方；历史版本收起时标题栏压低）
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
              child: _ChangelogCard(versions: _aboutChangelog),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    ),
  );
  }
}

/// 应用 Logo：亮色模式用 logo_light.png，暗色模式用 logo_dark.png。
class _AppLogo extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // 明暗模式各用一张图：亮色模式用亮色 logo，暗色模式用暗色 logo。
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 108,
      height: 108,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: colorScheme.primary.withValues(alpha: .22),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Image.asset(
          isDark ? 'lib/assets/logo_dark.png' : 'lib/assets/logo_light.png',
          fit: BoxFit.cover,
          width: 108,
          height: 108,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: colorScheme.primaryContainer,
              child: Icon(
                Icons.music_note_rounded,
                size: 56,
                color: colorScheme.primary,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _InfoLinkRow extends StatelessWidget {
  const _InfoLinkRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.open_in_new_rounded,
              size: 18,
              color: colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: children),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个版本的更新日志卡片，可展开/收起。
class _VersionCard extends StatefulWidget {
  const _VersionCard({
    required this.version,
    this.initiallyExpanded = false,
  });

  final ChangelogVersion version;
  final bool initiallyExpanded;

  @override
  State<_VersionCard> createState() => _VersionCardState();
}

class _VersionCardState extends State<_VersionCard> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final version = widget.version;
    final isCurrent = version.version == 'v${AppConfig.appVersion}';

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
        border: isCurrent
            ? Border.all(color: colorScheme.primary.withValues(alpha: .4))
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isCurrent
                              ? colorScheme.primary
                              : colorScheme.primary.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          version.version,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: isCurrent
                                ? colorScheme.onPrimary
                                : colorScheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (version.date != null) ...[
                        const SizedBox(width: 10),
                        Text(
                          version.date!,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const Spacer(),
                      AnimatedRotation(
                        turns: _expanded ? 0.25 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          color: colorScheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedCrossFade(
                  duration: const Duration(milliseconds: 180),
                  crossFadeState: _expanded
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  firstChild: const SizedBox(width: double.infinity),
                  secondChild: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(
                          height: 1,
                          color: colorScheme.outlineVariant
                              .withValues(alpha: .4),
                        ),
                        const SizedBox(height: 10),
                        if (version.lines.isEmpty)
                          Text(
                            '暂无更新说明',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          )
                        else
                          ...version.lines.map(
                            (line) => _ChangelogLine(text: line),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChangelogLine extends StatelessWidget {
  const _ChangelogLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: .55),
                shape: BoxShape.circle,
              ),
              child: const SizedBox(width: 5, height: 5),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildRichText(context, text),
          ),
        ],
      ),
    );
  }

  Widget _buildRichText(BuildContext context, String text) {
    final colorScheme = Theme.of(context).colorScheme;
    final spans = <TextSpan>[];
    final boldPattern = RegExp(r'\*\*(.*?)\*\*');
    var lastEnd = 0;

    for (final match in boldPattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(TextSpan(
          text: text.substring(lastEnd, match.start),
          style: TextStyle(color: colorScheme.onSurface),
        ));
      }
      spans.add(TextSpan(
        text: match.group(1),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ));
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(
        text: text.substring(lastEnd),
        style: TextStyle(color: colorScheme.onSurface),
      ));
    }

    if (spans.isEmpty) {
      return Text(
        text,
        style: TextStyle(color: colorScheme.onSurface),
      );
    }

    return RichText(
      text: TextSpan(
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.4),
        children: spans,
      ),
    );
  }
}

/// 单个版本的更新日志数据。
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
  static const String oldestShownVersion = 'v2.4.0';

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

/// 关于页的文字卡片（标题 + 正文），用于更新日志与免责声明。
class _TextCard extends StatelessWidget {
  const _TextCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// 参考项目卡片（标题 + 一组可点击链接）。
class _LinkCard extends StatelessWidget {
  const _LinkCard({
    required this.icon,
    required this.title,
    required this.links,
  });

  final IconData icon;
  final String title;
  final List<String> links;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final link in links)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _open(context, link),
                child: Text(
                  link,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.primary,
                    height: 1.5,
                    decoration: TextDecoration.underline,
                    decorationColor: scheme.primary.withValues(alpha: .4),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static Future<void> _open(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

/// 关于页展示的更新日志（新版本在前；首项默认展开，历史版本默认收起）。
///
/// 与根目录 [update.md] 同步维护：发版时两处都要加上本版条目。
const List<_ChangelogVersion> _aboutChangelog = [
  _ChangelogVersion(
    tag: 'v1.12',
    expanded: true,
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

/// 更新日志卡片：每个版本一行，可展开/收起。
class _ChangelogCard extends StatelessWidget {
  const _ChangelogCard({required this.versions});

  final List<_ChangelogVersion> versions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // 用 Material 而不是带背景色的 Container：ExpansionTile 里的 ListTile
    // 需要最近的 Material 承载水波纹，否则水波纹会被卡片背景盖住（调试期
    // 还会报 "ListTile background color or ink splashes may be invisible"）。
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  '更新日志',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          for (final v in versions)
            Theme(
              // 去掉 ExpansionTile 默认的分隔线。
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                initiallyExpanded: v.expanded,
                // 历史版本收起时只占一行：默认 56 的标题栏偏高，压到 40。
                minTileHeight: 40,
                tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: Text(
                  v.tag,
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                  ),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      v.body,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
