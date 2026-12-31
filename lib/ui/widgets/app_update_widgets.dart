import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../desktop/desktop_window.dart';
import '../../config/app_config.dart';
import '../../models/app_version.dart';
import '../../services/app_update_service.dart';
import '../cool/cool_sheet.dart';
import 'toast.dart';
import 'version_text.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

class AppUpdateBanner extends StatelessWidget {
  const AppUpdateBanner({
    super.key,
    required this.version,
    required this.onTap,
    required this.onClose,
  });

  final AppVersionInfo version;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: CqSquircleDecoration(
          color: colorScheme.primary.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colorScheme.primary.withValues(alpha: .2)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          child: Row(
            children: [
              Icon(
                Icons.system_update_alt_rounded,
                color: colorScheme.primary,
                size: 20,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: VersionText(
                  '检测到新版本：${version.versionName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: '关闭',
                visualDensity: VisualDensity.compact,
                onPressed: onClose,
                icon: Icon(
                  Icons.close_rounded,
                  color: colorScheme.primary,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> checkAppUpdateManually({required BuildContext context}) async {
  if (!AppUpdateService.isSupportedPlatform) {
    return;
  }

  if (!await AppUpdateService.isOfficialPackage()) {
    Toast.info('本渠道包不支持在线更新，请从渠道方获取新版');
    return;
  }

  Toast.info('正在检测更新...');

  try {
    final service = AppUpdateService();
    final version = await service.checkForUpdate(manual: true);
    if (!context.mounted) {
      return;
    }

    if (version == null) {
      Toast.success('当前已是最新版本');
      return;
    }

    await showAppUpdateDialog(
      context: context,
      service: service,
      version: version,
      force: version.forceUpdate,
    );
  } catch (error) {
    if (!context.mounted) {
      return;
    }
    Toast.error(
      '检测更新失败：'
      '${error is StateError ? error.message : friendlyUpdateError('$error')}',
    );
  }
}

const String kIgnoredUpdateVersionKey = 'app_update_ignored_version';

Future<void> autoCheckAppUpdate({
  required GlobalKey<NavigatorState> navigatorKey,
}) async {
  if (!AppUpdateService.isSupportedPlatform) {
    return;
  }
  if (!await AppUpdateService.isOfficialPackage()) {
    return;
  }

  final AppVersionInfo? version;
  try {
    version = await AppUpdateService().checkForUpdate();
  } catch (error) {
    debugPrint('[AppUpdate] 自动检查更新失败（静默）: $error');
    return;
  }
  if (version == null) {
    return;
  }

  final context = navigatorKey.currentContext;
  if (context == null || !context.mounted) {
    return;
  }

  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString(kIgnoredUpdateVersionKey) == version.versionName) {
    debugPrint('[AppUpdate] v${version.versionName} 已被忽略，跳过自动提示');
    return;
  }
  if (!context.mounted) {
    return;
  }
  await showAppUpdateDialog(
    context: context,
    service: AppUpdateService(),
    version: version,
    force: version.forceUpdate,
  );
}

Future<void> showAppUpdateDialog({
  required BuildContext context,
  required AppUpdateService service,
  required AppVersionInfo version,
  required bool force,
}) {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !force,
      builder: (dialogContext) => _WindowsUpdateDialog(
        service: service,
        version: version,
        force: force,
      ),
    );
  }

  return () async {
    final choice = await showAppUpdateFoundPanel(
      context: context,
      version: version,
      force: force,
    );
    if (choice == 'web') {
      await openAppReleaseWebPage(version);
      return;
    }
    if (choice != 'update' || !context.mounted) return;
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.linux)) {
      await showDialog<void>(
        context: context,
        barrierDismissible: !force,
        builder: (dialogContext) => _AndroidUpdateDialog(
          service: service,
          version: version,
          force: force,
          linux: defaultTargetPlatform == TargetPlatform.linux,
        ),
      );
      return;
    }
    try {
      await service.downloadAndInstall(version);
      if (context.mounted) {
        Toast.info('正在跳转至浏览器下载更新包');
      }
    } catch (error) {
      if (context.mounted) {
        Toast.error('开始更新失败：$error');
      }
    }
  }();
}

Future<void> openAppReleaseWebPage(AppVersionInfo version) async {
  final tag = version.versionName.trim();
  final url = tag.isEmpty
      ? '${AppConfig.githubRepoUrl}/releases'
      : '${AppConfig.githubRepoUrl}/releases/tag/v$tag';
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    Toast.error('无法打开链接，请检查浏览器或网络后重试');
  }
}

Future<String?> showAppUpdateFoundPanel({
  required BuildContext context,
  required AppVersionInfo version,
  bool force = false,
}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: !force,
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
              title: force ? '发现重要更新' : '发现新版本！',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  VersionText(
                    '${updateVersionLabel(version.versionName)} 更新内容',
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
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: .05),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ShaderMask(
                        shaderCallback: (rect) => LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: const [
                            Color(0x00FFFFFF),
                            Color(0xFFFFFFFF),
                            Color(0xFFFFFFFF),
                            Color(0x00FFFFFF),
                          ],
                          stops: const [0.0, 0.07, 0.92, 1.0],
                        ).createShader(rect),
                        blendMode: BlendMode.dstIn,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),

                          child: _MarkdownContent(
                            data: version.updateContent.trim().isEmpty
                                ? '新版本已发布，建议更新。'
                                : version.updateContent.trim(),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (!force) ...[
                        Expanded(
                          child: CoolAppleDialogButton(
                            label: '不，我拒绝',
                            onPressed: () => Navigator.of(ctx).pop('skip'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: CoolAppleDialogButton(
                          label: '更新',
                          primary: true,
                          onPressed: () => Navigator.of(ctx).pop('update'),
                        ),
                      ),
                      const SizedBox(width: 10),

                      Tooltip(
                        message: '在浏览器中查看',
                        child: Material(
                          color: scheme.onSurface.withValues(alpha: .10),
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => Navigator.of(ctx).pop('web'),
                            child: SizedBox(
                              width: 50,
                              height: 50,
                              child: Icon(
                                Icons.north_east_rounded,
                                size: 22,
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

class _AndroidUpdateDialog extends StatefulWidget {
  const _AndroidUpdateDialog({
    required this.service,
    required this.version,
    required this.force,
    this.linux = false,
  });

  final AppUpdateService service;
  final AppVersionInfo version;
  final bool force;
  final bool linux;

  @override
  State<_AndroidUpdateDialog> createState() => _AndroidUpdateDialogState();
}

class _AndroidUpdateDialogState extends State<_AndroidUpdateDialog> {
  CancelToken? _cancelToken;
  int _received = 0;
  int _total = 0;
  bool _downloading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    setState(() {
      _downloading = true;
      _error = null;
      _received = 0;
      _total = 0;
    });
    _cancelToken = CancelToken();
    try {
      String? linuxPath;
      String fileName = '';
      if (widget.linux) {
        linuxPath = await widget.service.downloadLinuxPackage(
          widget.version,
          cancelToken: _cancelToken,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() {
              _received = received;
              _total = total;
            });
          },
        );
      } else {
        fileName = await widget.service.downloadAndroidApk(
          widget.version,
          cancelToken: _cancelToken,
          onProgress: (received, total) {
            if (!mounted) return;
            setState(() {
              _received = received;
              _total = total;
            });
          },
        );
      }
      if (!mounted) return;
      if (widget.linux) {
        await widget.service.openLinuxPackage(linuxPath!);
      } else {
        await widget.service.installAndroidApk(fileName);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      Toast.success(widget.linux ? '下载完成，已打开安装包' : '下载完成，正在安装');
    } catch (error) {
      if (!mounted) return;
      final cancelled =
          error is DioException && error.type == DioExceptionType.cancel;
      setState(() {
        _downloading = false;
        _error = cancelled
            ? '已取消下载'
            : '下载失败：${error is StateError ? error.message : error}';
      });
    }
  }

  void _cancel() {
    if (_downloading) {
      _cancelToken?.cancel('用户取消下载');
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: CoolAppleDialogPanel(
            title: '酷鸭音乐 ${widget.version.versionName}',
            titleWidget: VersionText(
              '酷鸭音乐 ${updateVersionLabel(widget.version.versionName)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _error ?? '正在应用内下载更新包',
                  style: TextStyle(
                    fontSize: 14,
                    color: _error == null ? scheme.onSurface : scheme.error,
                  ),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(value: percent, minHeight: 8),
                ),
                if (_total > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${(_received / 1024 / 1024).toStringAsFixed(1)} MB / '
                    '${(_total / 1024 / 1024).toStringAsFixed(1)} MB',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: CoolAppleDialogButton(
                        label: _error == null ? '取消' : '关闭',
                        onPressed: _cancel,
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: CoolAppleDialogButton(
                          label: '重试',
                          primary: true,
                          onPressed: _start,
                        ),
                      ),
                    ],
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

class _WindowsUpdateDialog extends StatefulWidget {
  const _WindowsUpdateDialog({
    required this.service,
    required this.version,
    required this.force,
  });

  final AppUpdateService service;
  final AppVersionInfo version;
  final bool force;

  @override
  State<_WindowsUpdateDialog> createState() => _WindowsUpdateDialogState();
}

enum _UpdatePhase { idle, downloading, ready }

class _WindowsUpdateDialogState extends State<_WindowsUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.idle;
  CancelToken? _cancelToken;
  int _received = 0;
  int _total = 0;
  String? _setupPath;

  bool get _installed => AppUpdateService.isWindowsInstalledBuild;

  bool get _hasDirectAsset {
    final url = widget.version.downloadUrl.toLowerCase();
    return url.endsWith('.zip') || url.endsWith('.exe');
  }

  Future<void> _openInBrowser() async {
    try {
      await widget.service.downloadAndInstall(widget.version);
      if (!mounted) {
        return;
      }
      Toast.info(
        _hasDirectAsset && !_installed
            ? '已在浏览器开始下载，解压覆盖旧目录即可完成更新'
            : '已打开下载页面，请在浏览器中完成下载',
      );
      if (!widget.force) {
        Navigator.of(context).pop();
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      Toast.error('打开下载链接失败：${_cleanError(error)}');
    }
  }

  Future<void> _startDownload() async {
    setState(() {
      _phase = _UpdatePhase.downloading;
      _received = 0;
      _total = 0;
    });
    _cancelToken = CancelToken();
    try {
      final path = await widget.service.downloadWindowsSetup(
        widget.version,
        cancelToken: _cancelToken,
        onProgress: (received, total) {
          if (!mounted) {
            return;
          }
          setState(() {
            _received = received;
            _total = total;
          });
        },
      );
      if (!mounted) {
        Toast.success('安装包已下载完成，可在更新入口安装');
        return;
      }
      setState(() {
        _phase = _UpdatePhase.ready;
        _setupPath = path;
      });
    } catch (error) {
      final cancelled =
          error is DioException && error.type == DioExceptionType.cancel;
      final message = cancelled ? '已取消下载' : '下载失败：${_cleanError(error)}';
      if (!mounted) {
        if (cancelled) {
          Toast.info(message);
        } else {
          Toast.error(message);
        }
        return;
      }
      setState(() => _phase = _UpdatePhase.idle);
      if (cancelled) {
        Toast.info(message);
      } else {
        Toast.error(message);
      }
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel('用户取消下载');
  }

  Future<void> _quitAndInstall() async {
    final path = _setupPath;
    if (path == null) {
      return;
    }
    try {
      await widget.service.launchWindowsInstaller(path);
    } catch (error) {
      if (!mounted) {
        return;
      }
      Toast.error('启动安装程序失败：${_cleanError(error)}');
      return;
    }

    await DesktopWindow.quitGracefully();
  }

  String _cleanError(Object error) {
    if (error is StateError) {
      return error.message;
    }
    if (error is DioException) {
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '网络超时，请稍后重试',
        DioExceptionType.connectionError => '网络连接失败',
        DioExceptionType.badResponse =>
          '服务器响应异常（${error.response?.statusCode ?? ''}）',
        DioExceptionType.cancel => '已取消',
        _ => '网络错误（${error.type.name}）',
      };
    }
    return '$error';
  }

  String get _fileName =>
      'CoolQuackMusic-Setup-v${widget.version.versionName}.exe';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !widget.force && _phase != _UpdatePhase.downloading,
      child: AlertDialog(
        icon: const Icon(Icons.system_update_alt_rounded),
        title: widget.force
            ? const Text('发现重要更新')
            : VersionText('发现新版本 ${widget.version.versionName}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 380),
          child: switch (_phase) {
            _UpdatePhase.downloading => _buildDownloading(colorScheme),
            _UpdatePhase.ready => _buildReady(colorScheme),
            _UpdatePhase.idle => SingleChildScrollView(
              child: _MarkdownContent(
                data: widget.version.updateContent.trim().isEmpty
                    ? '暂无更新说明'
                    : widget.version.updateContent,
              ),
            ),
          },
        ),
        actions: switch (_phase) {
          _UpdatePhase.downloading => [
            TextButton.icon(
              onPressed: _cancelDownload,
              icon: const Icon(Icons.close_rounded),
              label: const Text('取消'),
            ),
          ],
          _UpdatePhase.ready => [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍后再装'),
            ),
            FilledButton.icon(
              onPressed: _quitAndInstall,
              icon: const Icon(Icons.install_desktop_rounded),
              label: const Text('退出并安装'),
            ),
          ],
          _UpdatePhase.idle => _buildIdleActions(),
        },
      ),
    );
  }

  List<Widget> _buildIdleActions() {
    final directAsset = _hasDirectAsset;

    final showBrowserEntry = _installed && directAsset;
    return [
      if (!widget.force)
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('以后再说'),
        ),
      if (showBrowserEntry)
        TextButton.icon(
          onPressed: _openInBrowser,
          icon: const Icon(Icons.open_in_browser_rounded),
          label: const Text('浏览器下载'),
        ),
      FilledButton.icon(
        onPressed: () {
          if (!directAsset) {
            _openInBrowser();
            return;
          }
          if (_installed) {
            _startDownload();
          } else {
            _openInBrowser();
          }
        },
        icon: Icon(
          directAsset && _installed
              ? Icons.download_rounded
              : Icons.open_in_new_rounded,
        ),
        label: Text(
          !directAsset
              ? '打开发布页'
              : _installed
              ? '下载更新'
              : '去下载（浏览器）',
        ),
      ),
    ];
  }

  Widget _buildDownloading(ColorScheme colorScheme) {
    final hasTotal = _total > 0;
    final percent = hasTotal ? _received / _total : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '正在下载 $_fileName',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          '下载到系统"下载"文件夹，完成后可退出并安装',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: percent, minHeight: 8),
        const SizedBox(height: 10),
        Text(
          hasTotal
              ? '${(percent! * 100).toStringAsFixed(0)}%  ${_mb(_received)} / ${_mb(_total)} MB'
              : '正在连接…',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildReady(ColorScheme colorScheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              color: colorScheme.primary,
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '安装包已就绪',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '$_fileName 已保存到"下载"文件夹。点击"退出并安装"将关闭本应用并打开安装向导，按提示完成安装即可。',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
}

String _normalizeReleaseMarkdown(String raw) {
  var text = raw.replaceAll('\r\n', '\n');
  text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  text = text.replaceAllMapped(
    RegExp(r'<h([1-6])[^>]*>', caseSensitive: false),
    (m) => '\n${'#' * int.parse(m.group(1)!)} ',
  );
  text = text.replaceAll(RegExp(r'</h[1-6]>', caseSensitive: false), '\n');
  text = text.replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n- ');
  text = text.replaceAll(
    RegExp(r'</(p|div|ul|ol|table|tr)>', caseSensitive: false),
    '\n',
  );

  text = text.replaceAll(RegExp(r'<[^>]+>'), '');
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  return text;
}

class _MarkdownContent extends StatelessWidget {
  const _MarkdownContent({required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final lines = _normalizeReleaseMarkdown(data).split('\n');
    final children = <Widget>[];
    var inCodeBlock = false;
    final codeLines = <String>[];

    for (final rawLine in lines) {
      final line = rawLine.trimRight();
      if (line.trimLeft().startsWith('```')) {
        if (inCodeBlock) {
          children.add(_CodeBlock(text: codeLines.join('\n')));
          codeLines.clear();
        }
        inCodeBlock = !inCodeBlock;
        continue;
      }

      if (inCodeBlock) {
        codeLines.add(line);
        continue;
      }

      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        children.add(const SizedBox(height: 8));
      } else if (trimmed.startsWith('|') &&
          trimmed.endsWith('|') &&
          trimmed.length > 2) {
        final cells = trimmed
            .substring(1, trimmed.length - 1)
            .split('|')
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toList();
        if (cells.isNotEmpty &&
            cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c))) {
          continue;
        }
        if (cells.isNotEmpty) {
          children.add(_Paragraph(text: cells.join('  ')));
        }
      } else if (trimmed.startsWith('#')) {
        children.add(_Heading(line: trimmed));
      } else if (RegExp(r'^[-*+]\s+').hasMatch(trimmed)) {
        children.add(_BulletLine(text: trimmed.substring(2).trim()));
      } else if (RegExp(r'^\d+\.\s+').hasMatch(trimmed)) {
        final text = trimmed.replaceFirst(RegExp(r'^\d+\.\s+'), '');
        children.add(_BulletLine(text: text, ordered: true));
      } else {
        children.add(_Paragraph(text: trimmed));
      }
    }

    if (codeLines.isNotEmpty) {
      children.add(_CodeBlock(text: codeLines.join('\n')));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({required this.line});

  final String line;

  @override
  Widget build(BuildContext context) {
    final level = RegExp(r'^#+').firstMatch(line)?.group(0)?.length ?? 1;
    final text = line.replaceFirst(RegExp(r'^#+\s*'), '');
    final fontSize = switch (level) {
      1 => 18.0,
      2 => 16.0,
      _ => 14.5,
    };

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 5),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  const _Paragraph({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: RichText(
        text: _inlineSpan(
          context,
          text,
          Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

class _BulletLine extends StatelessWidget {
  const _BulletLine({required this.text, this.ordered = false});

  final String text;
  final bool ordered;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 18,
            child: Text(
              ordered ? '1.' : '•',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: RichText(
              text: _inlineSpan(
                context,
                text,
                Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: CqSquircleDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

TextSpan _inlineSpan(BuildContext context, String text, TextStyle? baseStyle) {
  final colorScheme = Theme.of(context).colorScheme;
  final spans = <TextSpan>[];
  final pattern = RegExp(r'(\[[^\]]+\]\([^)]*\)|\*\*[^*]+\*\*|`[^`]+`)');
  var cursor = 0;

  for (final match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }

    final token = match.group(0) ?? '';
    if (token.startsWith('[')) {
      final label = RegExp(r'^\[([^\]]+)\]').firstMatch(token)?.group(1);
      spans.add(
        TextSpan(
          text: label ?? token,
          style: TextStyle(
            color: colorScheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    } else if (token.startsWith('**')) {
      spans.add(
        TextSpan(
          text: token.substring(2, token.length - 2),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
      );
    } else {
      spans.add(
        TextSpan(
          text: token.substring(1, token.length - 1),
          style: TextStyle(
            color: colorScheme.primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    cursor = match.end;
  }

  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }

  return TextSpan(
    style: baseStyle?.copyWith(color: colorScheme.onSurface, height: 1.45),
    children: spans,
  );
}
