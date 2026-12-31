import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../models/app_version.dart';

class AppUpdateService {
  AppUpdateService();

  static const MethodChannel updateChannel = MethodChannel(
    'coolquack_music/update',
  );

  @visibleForTesting
  static const String officialPackageName = 'coolquack.miaosl.cxy';

  static Future<bool>? _officialPackageFuture;

  @visibleForTesting
  static bool isOfficialPackageName(String? name) =>
      name == null || name.trim().isEmpty || name.trim() == officialPackageName;

  static Future<bool> isOfficialPackage() {
    return _officialPackageFuture ??= _queryOfficialPackageName();
  }

  static Future<bool> _queryOfficialPackageName() async {
    try {
      final name = await updateChannel.invokeMethod<String>('getPackageName');
      return isOfficialPackageName(name);
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    } catch (_) {
      return true;
    }
  }

  @visibleForTesting
  static void resetOfficialPackageCacheForTest() {
    _officialPackageFuture = null;
  }

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );

  static const _lastAutoCheckKey = 'update.last_auto_check_ms';

  static const _browserUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  static bool get isSupportedPlatform {
    if (kIsWeb) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
  }

  static final bool isWindowsInstalledBuild = detectWindowsInstalledBuild(
    Platform.resolvedExecutable,
  );

  @visibleForTesting
  static bool detectWindowsInstalledBuild(String exePath) {
    try {
      final dir = File(exePath).parent;
      return File(
        '${dir.path}${Platform.pathSeparator}installed_by_inno.flag',
      ).existsSync();
    } catch (_) {
      return false;
    }
  }

  String get _rendererForAsset => _isAndroid ? AppConfig.renderer : '';

  String get _abiForAsset => _isAndroid ? AppConfig.abi : '';

  String get _windowsAssetKind {
    if (!_isWindows) {
      return '';
    }
    return isWindowsInstalledBuild ? kWindowsAssetSetup : kWindowsAssetPortable;
  }

  bool get _isWindows =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  bool get _isLinux => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String get _myPlatformToken {
    if (_isWindows) return 'windows';
    if (_isLinux) return 'linux';
    return 'android';
  }

  bool _releaseAffectsMyPlatform(String body) =>
      // ignore: invalid_use_of_visible_for_testing_member
      releaseAffectsPlatform(parseApplicablePlatforms(body), _myPlatformToken);

  Future<AppVersionInfo?> checkForUpdate({bool manual = false}) async {
    if (!isSupportedPlatform) {
      return null;
    }

    if (!await isOfficialPackage()) {
      debugPrint('[AppUpdate] 非官方包名构建，跳过在线更新检查（渠道包请由渠道方发版）');
      return null;
    }

    if (!manual) {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_lastAutoCheckKey) ?? 0;
      final elapsed = DateTime.now().millisecondsSinceEpoch - last;
      if (elapsed < AppConfig.updateAutoCheckInterval.inMilliseconds) {
        return null;
      }
    }

    final latest = await _fetchLatestFromGitHub();

    if (!manual) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _lastAutoCheckKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    }

    if (latest == null) {
      return null;
    }

    if (compareSemver(latest.versionName, AppConfig.appVersionSemver) <= 0) {
      return null;
    }
    return latest;
  }

  Future<AppVersionInfo?> _fetchLatestFromGitHub() async {
    final errors = <String>[];
    var sawRateLimit = false;

    try {
      return await _fetchViaApi();
    } on StateError catch (error) {
      if (error.message.contains('限流')) sawRateLimit = true;
      errors.add(error.message);
    } catch (error) {
      errors.add('$error');
    }

    if (isDnsFailureError(errors.join(' '))) {
      debugPrint('[AppUpdate] 检查更新失败（DNS 不可达）：${errors.join(' | ')}');
      throw StateError(friendlyUpdateError(errors.join(' ')));
    }

    try {
      return await _fetchViaAtomFeed();
    } catch (error) {
      errors.add('$error');
    }

    try {
      return await _fetchViaRedirect();
    } catch (error) {
      errors.add('$error');
    }

    debugPrint('[AppUpdate] 检查更新失败：${errors.join(' | ')}');
    if (sawRateLimit) {
      throw StateError('检查频繁触发 GitHub 限流，请稍后再试');
    }
    throw StateError(friendlyUpdateError(errors.join(' ')));
  }

  Future<AppVersionInfo?> _fetchViaApi() async {
    final response = await http
        .get(
          Uri.parse(AppConfig.githubReleasesListUrl),
          headers: const {
            'User-Agent': AppConfig.githubUpdateUserAgent,
            'Accept': 'application/vnd.github+json',
          },
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode == 403 || response.statusCode == 429) {
      throw StateError('GitHub 接口限流（${response.statusCode}）');
    }
    if (response.statusCode != 200) {
      throw StateError('请求 GitHub 失败（${response.statusCode}）');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw StateError('GitHub 返回数据格式异常');
    }
    if (decoded.isEmpty) {
      return null;
    }

    final pairs = stableReleasesFromApi(decoded);
    if (pairs.isEmpty) {
      return null;
    }
    final releases = [for (final (json, _) in pairs) json];
    final summaries = [for (final (_, summary) in pairs) summary];

    final selection = selectRelevantUpdate(
      summaries,
      currentVersion: AppConfig.appVersion,
      platformAffected: _releaseAffectsMyPlatform,
    );
    if (selection == null) {
      return null;
    }

    final newestJson = releases.firstWhere(
      (release) =>
          (release['tag_name']?.toString() ?? '') == selection.newest.tag,
      orElse: () => const <String, dynamic>{},
    );
    return AppVersionInfo.fromGitHubRelease(
      newestJson,
      renderer: _rendererForAsset,
      abi: _abiForAsset,
      windowsAssetKind: _windowsAssetKind,
      linuxAsset: _isLinux,
    ).copyWith(updateContent: _joinReleaseNotes(selection));
  }

  Future<AppVersionInfo?> _fetchViaAtomFeed() async {
    final ceilingTag = await _probeLatestReleaseTag();
    if (ceilingTag == null) {
      return null;
    }

    final ceilingVersion = parseStableVersionFromTag(ceilingTag);
    if (ceilingVersion == null) {
      throw StateError('暂无正式发布版本');
    }

    final xml = await _getText(Uri.parse(AppConfig.githubReleasesAtomUrl));
    final entries = parseEntriesFromAtom(xml);
    if (entries.isEmpty) {
      return null;
    }
    final summaries = [
      for (final (tag, _, contentHtml) in entries)
        ReleaseEntrySummary(
          tag: tag,
          body: htmlReleaseBodyToMarkdown(unescapeHtml(contentHtml)),
        ),
    ];
    final stableSummaries = dropPrereleasesAboveCeiling(
      summaries,
      ceilingVersion,
    );
    if (stableSummaries.isEmpty) {
      if (compareSemver(ceilingVersion, AppConfig.appVersionSemver) > 0) {
        return _assembleFromTag(
          tag: ceilingTag,
          updateContent: '更新说明获取失败，请前往发布页查看。',
        );
      }
      return null;
    }

    final selection = selectRelevantUpdate(
      stableSummaries,
      currentVersion: AppConfig.appVersion,
      platformAffected: _releaseAffectsMyPlatform,
    );
    if (selection == null) {
      return null;
    }

    final newestEntry = entries.firstWhere(
      (entry) => entry.$1 == selection.newest.tag,
      orElse: () => entries.first,
    );
    return _assembleFromTag(
      tag: newestEntry.$1,
      releasePageOverride: newestEntry.$2,
      updateContent: _joinReleaseNotes(selection),
    );
  }

  Future<AppVersionInfo?> _fetchViaRedirect() async {
    final tag = await _probeLatestReleaseTag();
    if (tag == null) {
      throw StateError('暂无发布版本');
    }

    if (parseStableVersionFromTag(tag) == null) {
      throw StateError('暂无正式发布版本');
    }
    return _assembleFromTag(tag: tag, updateContent: '更新说明获取失败，请前往发布页查看。');
  }

  Future<String?> _probeLatestReleaseTag() async {
    final request = http.Request(
      'GET',
      Uri.parse(AppConfig.githubReleasesLatestPageUrl),
    )..followRedirects = false;

    final client = http.Client();
    try {
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 404) {
        return null;
      }
      final tag = extractTagFromLocation(response.headers['location'] ?? '');
      if (tag == null) {
        throw StateError('重定向探测失败（${response.statusCode}）');
      }
      return tag;
    } finally {
      client.close();
    }
  }

  Future<AppVersionInfo> _assembleFromTag({
    required String tag,
    required String updateContent,
    String releasePageOverride = '',
  }) async {
    final versionName =
        parseStableVersionFromTag(tag) ?? stripVersionTagPrefix(tag);
    final releasePage = releasePageOverride.isNotEmpty
        ? releasePageOverride
        : '${AppConfig.githubRepoUrl}/releases/tag/$tag';
    final assets = await _tryFetchExpandedAssets(tag);
    final picked = pickUpdateAssetUrl(
      assets,
      renderer: _rendererForAsset,
      abi: _abiForAsset,
      windowsAssetKind: _windowsAssetKind,
      linuxAsset: _isLinux,
    );

    return AppVersionInfo(
      platform: _isWindows
          ? AppUpdatePlatform.windows.apiValue
          : _isLinux
          ? AppUpdatePlatform.linux.apiValue
          : AppUpdatePlatform.android.apiValue,
      versionName: versionName.isEmpty ? tag : versionName,
      versionCode: semverToCode(versionName),
      updateContent: updateContent,
      downloadUrl: picked.isNotEmpty ? picked : releasePage,
      forceUpdate: false,
    );
  }

  String _joinReleaseNotes(RelevantUpdateSelection selection) {
    return selection.relevant
        .map(
          (entry) =>
              '## ${entry.tag}\n\n${stripReleaseDownloadSection(entry.body.trim())}',
        )
        .join('\n\n');
  }

  Future<String> _getText(
    Uri uri, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final response = await http
        .get(uri, headers: const {'User-Agent': _browserUserAgent})
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw StateError('请求 GitHub 失败（${response.statusCode}）');
    }
    return response.body;
  }

  Future<List<(String, String)>> _tryFetchExpandedAssets(String tag) async {
    try {
      final html = await _getText(
        Uri.parse(
          '${AppConfig.githubRepoUrl}/releases/expanded_assets/'
          '${Uri.encodeComponent(tag)}',
        ),
      );
      return parseExpandedAssetLinks(html);
    } catch (_) {
      return const [];
    }
  }

  Future<void> downloadAndInstall(AppVersionInfo version) async {
    if (!version.hasDownloadUrl) {
      throw StateError('更新包下载地址为空');
    }

    final uri = Uri.tryParse(version.downloadUrl);
    if (uri == null) {
      throw StateError('更新包下载地址无效');
    }

    if (_isAndroid) {
      final started = await _startNativeApkDownload(version, uri);
      if (started) {
        return;
      }
    }

    final success = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!success) {
      throw StateError('无法在浏览器中打开下载链接');
    }
  }

  Future<bool> _startNativeApkDownload(AppVersionInfo version, Uri uri) async {
    if (!uri.path.toLowerCase().endsWith('.apk')) {
      return false;
    }

    final fileName =
        'CoolQuackMusic-v${version.versionName.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_')}.apk';
    try {
      await updateChannel.invokeMethod<void>('downloadAndInstallApk', {
        'url': uri.toString(),
        'fileName': fileName,
      });
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      debugPrint('[AppUpdate] 原生下载启动失败，回退浏览器: ${error.message}');
      return false;
    } catch (error) {
      debugPrint('[AppUpdate] 原生下载启动异常，回退浏览器: $error');
      return false;
    }
  }


  Future<String> downloadAndroidApk(
    AppVersionInfo version, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final url = version.downloadUrl;
    final uri = Uri.tryParse(url);
    if (uri == null || !url.toLowerCase().endsWith('.apk')) {
      throw StateError('安装包下载地址无效（未找到 APK 附件）');
    }
    final external = await getExternalStorageDirectory();
    if (external == null) {
      throw StateError('无法访问应用存储目录');
    }
    final dir = Directory('${external.path}/Download');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeVersion = version.versionName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim();
    final fileName =
        'CoolQuackMusic-${safeVersion.isEmpty ? 'update' : safeVersion}.apk';
    final destPath = '${dir.path}/$fileName';
    try {
      await _dio.download(
        uri.toString(),
        destPath,
        cancelToken: cancelToken,
        options: Options(
          headers: const {'User-Agent': AppConfig.githubUpdateUserAgent},
        ),
        onReceiveProgress: onProgress,
      );
    } catch (error) {
      final file = File(destPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        throw StateError('已取消下载');
      }
      rethrow;
    }
    final file = File(destPath);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('安装包下载不完整');
    }
    try {
      await _verifySha256Sidecar(uri, file);
    } on StateError {
      rethrow;
    } catch (error) {
      debugPrint('[AppUpdate] sha256 sidecar 校验异常（按损坏处理）: $error');
      try {
        await file.delete();
      } catch (_) {}
      throw StateError('安装包完整性校验失败');
    }
    return fileName;
  }

  Future<void> installAndroidApk(String fileName) async {
    await updateChannel.invokeMethod<void>('installApk', {
      'fileName': fileName,
    });
  }


  Future<String> downloadLinuxPackage(
    AppVersionInfo version, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final url = version.downloadUrl;
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) {
      throw StateError('安装包下载地址无效');
    }
    final downloadsDir =
        await getDownloadsDirectory() ?? await getTemporaryDirectory();
    final rawName = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.last
        : 'coolquack-${version.versionName}-linux';
    final safeName = rawName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim();
    final fileName = safeName.isEmpty ? 'coolquack-linux-update' : safeName;
    final destPath = '${downloadsDir.path}${Platform.pathSeparator}$fileName';
    try {
      await _dio.download(
        uri.toString(),
        destPath,
        cancelToken: cancelToken,
        options: Options(
          headers: const {'User-Agent': AppConfig.githubUpdateUserAgent},
        ),
        onReceiveProgress: onProgress,
      );
    } catch (error) {
      final file = File(destPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        throw StateError('已取消下载');
      }
      rethrow;
    }
    final file = File(destPath);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('安装包下载不完整');
    }
    try {
      await _verifySha256Sidecar(uri, file);
    } on StateError {
      rethrow;
    } catch (error) {
      debugPrint('[AppUpdate] sha256 sidecar 校验异常（按损坏处理）: $error');
      try {
        await file.delete();
      } catch (_) {}
      throw StateError('安装包完整性校验失败');
    }
    return destPath;
  }

  Future<void> openLinuxPackage(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw StateError('安装包不存在：$path');
    }
    await Process.start('xdg-open', [path], mode: ProcessStartMode.detached);
  }

  Future<String> downloadWindowsSetup(
    AppVersionInfo version, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final url = version.downloadUrl;
    final uri = Uri.tryParse(url);
    if (uri == null || !url.toLowerCase().endsWith('.exe')) {
      throw StateError('安装包下载地址无效（未找到 setup.exe 附件）');
    }

    final downloadsDir =
        await getDownloadsDirectory() ?? await getTemporaryDirectory();

    final safeVersion = version.versionName
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
        .trim();
    final destPath =
        '${downloadsDir.path}${Platform.pathSeparator}'
        'CoolQuackMusic-Setup-v${safeVersion.isEmpty ? 'unknown' : safeVersion}.exe';

    try {
      await _dio.download(
        uri.toString(),
        destPath,
        cancelToken: cancelToken,
        options: Options(
          headers: const {'User-Agent': AppConfig.githubUpdateUserAgent},
        ),
        onReceiveProgress: onProgress,
      );
    } catch (error) {
      final file = File(destPath);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (deleteError) {
          debugPrint('[AppUpdate] 清理半成品安装包失败: $deleteError');
        }
      }
      if (error is DioException && error.type == DioExceptionType.cancel) {
        throw StateError('已取消下载');
      }
      rethrow;
    }

    final file = File(destPath);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('安装包下载不完整');
    }

    try {
      await _verifySha256Sidecar(uri, file);
    } on StateError {
      rethrow;
    } catch (error) {
      debugPrint('[AppUpdate] sha256 sidecar 校验异常（按损坏处理）: $error');
      try {
        await file.delete();
      } catch (deleteError) {
        debugPrint('[AppUpdate] 删除校验失败的安装包失败: $deleteError');
      }
      throw StateError('安装包完整性校验失败');
    }
    return destPath;
  }

  Future<void> _verifySha256Sidecar(Uri assetUri, File file) async {
    final sidecarUrl = '${assetUri.toString()}.sha256';
    final http.Response response;
    try {
      response = await http
          .get(
            Uri.parse(sidecarUrl),
            headers: const {'User-Agent': _browserUserAgent},
          )
          .timeout(const Duration(seconds: 15));
    } on Exception catch (error) {
      debugPrint('[AppUpdate] sha256 sidecar 拉取失败（跳过校验）: $error');
      return;
    }
    if (response.statusCode == HttpStatus.notFound) {
      debugPrint('[AppUpdate] Release 无 sha256 sidecar（老版本），跳过校验');
      return;
    }
    if (response.statusCode != HttpStatus.ok) {
      throw StateError('校验文件下载失败（${response.statusCode}）');
    }

    final hexMatch = RegExp(
      r'^([0-9a-fA-F]{64})',
      multiLine: true,
    ).firstMatch(response.body);
    if (hexMatch == null) {
      throw StateError('校验文件格式异常');
    }
    final expected = hexMatch.group(1)!.toLowerCase();

    final digest = await sha256.bind(file.openRead()).first;
    final actual = digest.toString();
    if (actual != expected) {
      try {
        await file.delete();
      } catch (deleteError) {
        debugPrint('[AppUpdate] 删除校验不一致的安装包失败: $deleteError');
      }
      throw StateError('安装包校验不一致（本地 $actual ≠ 发布 $expected），已删除，请重试');
    }
    debugPrint('[AppUpdate] sha256 校验通过: $actual');
  }

  Future<void> launchWindowsInstaller(String setupPath) async {
    final file = File(setupPath);
    if (!await file.exists()) {
      throw StateError('安装包不存在：$setupPath');
    }
    await Process.start(setupPath, [], mode: ProcessStartMode.detached);
  }
}

bool isDnsFailureError(String rawError) {
  final lower = rawError.toLowerCase();
  return lower.contains('failed host lookup') ||
      lower.contains('no address associated') ||
      lower.contains('name or service not known') ||
      lower.contains('nodename nor servname');
}

String friendlyUpdateError(String rawError) {
  final lower = rawError.toLowerCase();
  if (lower.contains('限流') || lower.contains('403') || lower.contains('429')) {
    return '检查频繁触发 GitHub 限流，请稍后再试';
  }
  if (lower.contains('timeout') ||
      lower.contains('timed out') ||
      lower.contains('超时')) {
    return '检查更新超时，请稍后重试';
  }
  if (lower.contains('failed host lookup') ||
      lower.contains('no address associated') ||
      lower.contains('socketexception') ||
      lower.contains('connection') ||
      lower.contains('network is unreachable') ||
      lower.contains('failed to connect') ||
      lower.contains('handshake') ||
      lower.contains('clientexception')) {
    return '无法连接更新服务器（GitHub），请检查网络后重试';
  }
  if (lower.contains('格式异常')) {
    return '更新服务器返回数据异常，请稍后重试';
  }
  return '检查更新失败，请稍后重试';
}

@visibleForTesting
class ReleaseEntrySummary {
  final String tag;
  final String body;
  const ReleaseEntrySummary({required this.tag, required this.body});

  String get versionName =>
      parseStableVersionFromTag(tag) ?? stripVersionTagPrefix(tag);
}

@visibleForTesting
List<(Map<String, dynamic>, ReleaseEntrySummary)> stableReleasesFromApi(
  List<dynamic> decoded,
) {
  final pairs = <(Map<String, dynamic>, ReleaseEntrySummary)>[];
  for (final item in decoded) {
    if (item is! Map<String, dynamic>) continue;
    if (item['prerelease'] == true || item['draft'] == true) continue;
    final tag = item['tag_name']?.toString() ?? '';
    if (tag.isEmpty || parseStableVersionFromTag(tag) == null) continue;
    final body = item['body'];
    pairs.add((
      item,
      ReleaseEntrySummary(tag: tag, body: body is String ? body : ''),
    ));
  }
  return pairs;
}

@visibleForTesting
List<ReleaseEntrySummary> dropPrereleasesAboveCeiling(
  List<ReleaseEntrySummary> entries,
  String ceilingVersion,
) {
  return entries
      .where((entry) => compareSemver(entry.versionName, ceilingVersion) <= 0)
      .toList();
}

@visibleForTesting
class RelevantUpdateSelection {
  final ReleaseEntrySummary newest;

  final List<ReleaseEntrySummary> relevant;

  final bool conservativeFallback;

  const RelevantUpdateSelection({
    required this.newest,
    required this.relevant,
    required this.conservativeFallback,
  });
}

@visibleForTesting
RelevantUpdateSelection? selectRelevantUpdate(
  List<ReleaseEntrySummary> entries, {
  required String currentVersion,
  required bool Function(String body) platformAffected,
}) {
  if (entries.isEmpty) {
    return null;
  }

  var newest = entries.first;
  for (final entry in entries) {
    if (compareSemver(entry.versionName, newest.versionName) > 0) {
      newest = entry;
    }
  }

  final sawCurrentOrOlder = entries.any(
    (entry) => compareSemver(entry.versionName, currentVersion) <= 0,
  );
  final newer = entries
      .where((entry) => compareSemver(entry.versionName, currentVersion) > 0)
      .toList();
  if (newer.isEmpty) {
    return null;
  }

  final relevantNewer =
      newer.where((entry) => platformAffected(entry.body)).toList()
        ..sort((a, b) => compareSemver(a.versionName, b.versionName));
  if (relevantNewer.isNotEmpty) {
    return RelevantUpdateSelection(
      newest: newest,
      relevant: relevantNewer,
      conservativeFallback: false,
    );
  }
  if (sawCurrentOrOlder) {
    return null;
  }

  return RelevantUpdateSelection(
    newest: newest,
    relevant: [newest],
    conservativeFallback: true,
  );
}

@visibleForTesting
List<(String, String, String)> parseEntriesFromAtom(String feedXml) {
  final entries = <(String, String, String)>[];
  var cursor = 0;
  while (true) {
    final entryStart = feedXml.indexOf('<entry>', cursor);
    if (entryStart < 0) {
      return entries;
    }
    final entryEndRel = feedXml.indexOf('</entry>', entryStart);
    final entryEnd = entryEndRel < 0 ? feedXml.length : entryEndRel;
    final entry = feedXml.substring(entryStart, entryEnd);
    cursor = entryEnd;

    var tag = '';
    var link = '';
    final linkMatch = RegExp(
      r'href="([^"]+/releases/tag/([^"]+))"',
    ).firstMatch(entry);
    if (linkMatch != null) {
      tag = unescapeHtml(linkMatch.group(2) ?? '');
      link = unescapeHtml(linkMatch.group(1) ?? '');
    }
    if (tag.isEmpty) {
      final titleMatch = RegExp('<title>([^<]+)</title>').firstMatch(entry);
      if (titleMatch == null) {
        continue;
      }
      final title = (titleMatch.group(1)?.trim() ?? '');

      if (parseStableVersionFromTag(title) == null) {
        continue;
      }
      tag = title;
    }
    if (tag.isEmpty || parseStableVersionFromTag(tag) == null) {
      continue;
    }

    final contentMatch = RegExp(
      r'<content[^>]*>([\s\S]*?)</content>',
    ).firstMatch(entry);
    final content = contentMatch?.group(1) ?? '';

    entries.add((tag, link, content));
  }
}

@visibleForTesting
String unescapeHtml(String input) {
  return input.replaceAllMapped(
    RegExp(r'&(#[xX]?[0-9A-Fa-f]+|[a-zA-Z][a-zA-Z0-9]*);'),
    (match) {
      final entity = match.group(1)!;
      switch (entity) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return "'";
        case 'nbsp':
          return ' ';
      }
      if (entity.startsWith('#')) {
        final hex = entity.startsWith('#x') || entity.startsWith('#X');
        final code = int.tryParse(
          entity.substring(hex ? 2 : 1),
          radix: hex ? 16 : 10,
        );
        if (code != null) {
          return String.fromCharCode(code);
        }
      }

      return match.group(0)!;
    },
  );
}

@visibleForTesting
String htmlReleaseBodyToMarkdown(String html) {
  String replacementFor(String name, bool isClose) {
    if (!isClose) {
      switch (name) {
        case 'h2':
          return '\n\n## ';
        case 'h3':
          return '\n\n### ';
        case 'h4':
          return '\n\n#### ';
        case 'li':
          return '\n- ';
      }
    }

    return switch (name) {
      'strong' || 'b' => '**',
      'code' => '`',
      'br' => '\n',
      'p' ||
      'div' ||
      'ul' ||
      'ol' ||
      'table' ||
      'tr' ||
      'blockquote' ||
      'pre' ||
      'section' => '\n',
      _ => '',
    };
  }

  final out = StringBuffer();
  final tagPattern = RegExp(r'<(/?)([a-zA-Z0-9]+)[^>]*>');
  var rest = html;
  while (true) {
    final match = tagPattern.firstMatch(rest);
    if (match == null) {
      out.write(rest);
      break;
    }
    out.write(rest.substring(0, match.start));
    out.write(
      replacementFor(
        (match.group(2) ?? '').toLowerCase(),
        match.group(1) == '/',
      ),
    );
    rest = rest.substring(match.end);
  }

  var text = out.toString();

  text = text.replaceAll(RegExp(r'\n[ \t]*-[ \t]*\n+'), '\n- ');
  text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return text.trim();
}

@visibleForTesting
List<(String, String)> parseExpandedAssetLinks(String html) {
  final assets = <(String, String)>[];
  final pattern = RegExp(r'href="(/[^"]+/releases/download/[^"]+)"');
  for (final match in pattern.allMatches(html)) {
    final path = match.group(1)!;
    if (path.contains('/archive/')) {
      continue;
    }
    final name = path.substring(path.lastIndexOf('/') + 1);
    if (name.isEmpty) {
      continue;
    }
    final lower = name.toLowerCase();
    const accepted = ['.zip', '.exe', '.apk', '.deb', '.tar.gz'];
    if (!accepted.any(lower.endsWith)) {
      continue;
    }
    if (assets.any((asset) => asset.$1 == name)) {
      continue;
    }
    assets.add((name, 'https://github.com$path'));
  }
  return assets;
}

@visibleForTesting
String? extractTagFromLocation(String location) {
  final marker = '/releases/tag/';
  final index = location.indexOf(marker);
  if (index < 0) {
    return null;
  }
  final tail = location.substring(index + marker.length);
  final tag = tail.split(RegExp(r'[/?#]')).first;
  return tag.isEmpty ? null : tag;
}
