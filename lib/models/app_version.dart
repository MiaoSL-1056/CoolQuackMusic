import 'package:flutter/foundation.dart';

import '../config/app_config.dart';
import 'music_models.dart';

enum AppUpdatePlatform {
  android('android'),
  ios('ios'),
  hm('hm'),
  windows('windows'),
  linux('linux');

  const AppUpdatePlatform(this.apiValue);

  final String apiValue;
}

const kWindowsAssetPortable = 'portable';
const kWindowsAssetSetup = 'setup';

const kLinuxAssetDeb = 'deb';

class AppVersionInfo {
  const AppVersionInfo({
    required this.platform,
    required this.versionName,
    required this.versionCode,
    required this.updateContent,
    required this.downloadUrl,
    required this.forceUpdate,
    this.releaseDate,
  });

  final String platform;
  final String versionName;
  final int versionCode;
  final String updateContent;
  final String downloadUrl;
  final bool forceUpdate;
  final DateTime? releaseDate;

  bool get hasDownloadUrl => downloadUrl.trim().isNotEmpty;

  bool get isNewerThanCurrent =>
      compareSemver(versionName, AppConfig.appVersionSemver) > 0;

  AppVersionInfo copyWith({
    String? platform,
    String? versionName,
    int? versionCode,
    String? updateContent,
    String? downloadUrl,
    bool? forceUpdate,
    DateTime? releaseDate,
  }) {
    return AppVersionInfo(
      platform: platform ?? this.platform,
      versionName: versionName ?? this.versionName,
      versionCode: versionCode ?? this.versionCode,
      updateContent: updateContent ?? this.updateContent,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      forceUpdate: forceUpdate ?? this.forceUpdate,
      releaseDate: releaseDate ?? this.releaseDate,
    );
  }

  factory AppVersionInfo.fromJson(Map<String, dynamic> json) {
    return AppVersionInfo(
      platform: asString(json['platform']) ?? '',
      versionName: asString(json['versionName']) ?? '',
      versionCode: normalizedVersionCode(json['versionCode']),
      updateContent: asString(json['updateContent']) ?? '',
      downloadUrl: asString(json['downloadUrl']) ?? '',
      forceUpdate: _asBool(json['forceUpdate']),
      releaseDate: DateTime.tryParse(asString(json['releaseDate']) ?? ''),
    );
  }

  factory AppVersionInfo.fromGitHubRelease(
    Map<String, dynamic> json, {
    String htmlUrl = '',
    String renderer = '',
    String abi = '',
    String windowsAssetKind = '',
    bool linuxAsset = false,
  }) {
    final rawTag = asString(json['tag_name']) ?? '';

    final versionName =
        parseStableVersionFromTag(rawTag) ?? stripVersionTagPrefix(rawTag);

    final assets = <(String, String)>[];
    final assetJson = json['assets'];
    if (assetJson is List) {
      for (final asset in assetJson) {
        if (asset is! Map) continue;
        final name = asString(asset['name']) ?? '';
        final url = asString(asset['browser_download_url']) ?? '';
        if (name.isNotEmpty && url.isNotEmpty) assets.add((name, url));
      }
    }
    final picked = pickUpdateAssetUrl(
      assets,
      renderer: renderer,
      abi: abi,
      windowsAssetKind: windowsAssetKind,
      linuxAsset: linuxAsset,
    );
    final releasePageUrl = asString(json['html_url']) ?? htmlUrl;

    return AppVersionInfo(
      platform: windowsAssetKind.isNotEmpty
          ? AppUpdatePlatform.windows.apiValue
          : linuxAsset
          ? AppUpdatePlatform.linux.apiValue
          : AppUpdatePlatform.android.apiValue,
      versionName: versionName.isEmpty ? rawTag : versionName,
      versionCode: semverToCode(versionName),
      updateContent: asString(json['body']) ?? '',
      downloadUrl: picked.isNotEmpty ? picked : releasePageUrl,
      forceUpdate: false,
      releaseDate: DateTime.tryParse(asString(json['published_at']) ?? ''),
    );
  }
}

String pickUpdateAssetUrl(
  Iterable<(String, String)> assets, {
  String renderer = '',
  String abi = '',
  String windowsAssetKind = '',
  bool linuxAsset = false,
}) {
  final entries = <(String, String)>[
    for (final asset in assets)
      if (asset.$2.trim().isNotEmpty) asset,
  ];

  Iterable<(String, String)> byExtension(String ext) sync* {
    for (final asset in entries) {
      if (asset.$1.toLowerCase().endsWith(ext)) yield asset;
    }
  }

  if (windowsAssetKind == kWindowsAssetPortable) {
    return _firstUrl(byExtension('-portable.zip')) ??
        _firstUrl(byExtension('.zip')) ??
        '';
  }
  if (windowsAssetKind == kWindowsAssetSetup) {
    return _firstUrl(byExtension('-setup.exe')) ??
        _firstUrl(byExtension('.exe')) ??
        '';
  }
  if (linuxAsset) {
    return _firstUrl(byExtension('.deb')) ??
        _firstUrl(byExtension('-portable.tar.gz')) ??
        _firstUrl(byExtension('.tar.gz')) ??
        '';
  }

  final apks = byExtension('.apk').toList();
  final want = renderer.trim().toLowerCase();
  final wantAbi = abi.trim().toLowerCase();

  String? firstContaining(String token) {
    for (final asset in apks) {
      if (asset.$1.toLowerCase().contains(token)) return asset.$2;
    }
    return null;
  }

  if (want.isNotEmpty && wantAbi.isNotEmpty) {
    for (final asset in apks) {
      final name = asset.$1.toLowerCase();
      if (name.contains('-$want') && name.contains('-$wantAbi')) {
        return asset.$2;
      }
    }
  }
  if (wantAbi.isNotEmpty) {
    final hit = firstContaining('-$wantAbi');
    if (hit != null) return hit;
  }
  if (want.isNotEmpty) {
    final hit = firstContaining('-$want');
    if (hit != null) return hit;
  }
  return apks.isEmpty ? '' : apks.first.$2;
}

String? _firstUrl(Iterable<(String, String)> assets) =>
    assets.isEmpty ? null : assets.first.$2;

String stripVersionTagPrefix(String tag) {
  var t = tag.trim();
  if (t.length > 1 && (t.startsWith('v') || t.startsWith('V'))) {
    t = t.substring(1);
  }
  return t;
}

String stripReleaseDownloadSection(String body) {
  final headingPattern = RegExp(r'^#{2,3}\s*(?:📥\s*)?下载\s*$');
  final h2Pattern = RegExp(r'^##\s+');
  final buffer = StringBuffer();
  var inDownloadSection = false;
  for (final rawLine in body.split('\n')) {
    final line = rawLine.trimLeft();
    if (!inDownloadSection) {
      if (headingPattern.hasMatch(line)) {
        inDownloadSection = true;
        continue;
      }
      buffer.writeln(rawLine);
    } else if (h2Pattern.hasMatch(line)) {
      inDownloadSection = false;
      buffer.writeln(rawLine);
    }
  }
  return buffer.toString().trimRight();
}

bool isStableVersionTag(String tag) {
  return RegExp(r'^[vV]?\d+(\.\d+)*$').hasMatch(tag.trim());
}

String? parseStableVersionFromTag(String tag) {
  final match = RegExp(r'^[vV]?(\d+(?:\.\d+)*)').firstMatch(tag.trim());
  if (match == null) {
    return null;
  }
  final rest = tag.trim().substring(match.end);

  if (!RegExp(r'^(?:\s*\(\s*\d+\s*\))?[.\s]*$').hasMatch(rest)) {
    return null;
  }
  return match.group(1);
}

List<int> _semverParts(String version) {
  final core = stripVersionTagPrefix(version).split('-').first.split('+').first;
  final segs = core.split('.');
  int at(int i) => i < segs.length ? (int.tryParse(segs[i]) ?? 0) : 0;
  return [at(0), at(1), at(2)];
}

int compareSemver(String a, String b) {
  final pa = _semverParts(a);
  final pb = _semverParts(b);
  for (var i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i] < pb[i] ? -1 : 1;
  }
  return 0;
}

int semverToCode(String version) {
  final p = _semverParts(version);
  return p[0] * _kMajorStride + p[1] * _kMinorStride + p[2];
}

const int _kMajorStride = 1000000;
const int _kMinorStride = 1000;

int normalizedVersionCode(Object? value) {
  if (value == null) {
    return 0;
  }
  if (value is int) {
    return value < 0 ? 0 : value;
  }

  final digits = value.toString().replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) {
    return 0;
  }
  return int.tryParse(digits) ?? 0;
}

bool _asBool(Object? value) {
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value == 1;
  }

  final text = value?.toString().trim().toLowerCase();
  return text == 'true' || text == '1';
}

@visibleForTesting
Set<String>? parseApplicablePlatforms(String text) {
  final match = RegExp(
    r'^\s*>?\s*\**\s*适用平台\s*[：:]\s*(.+)$',
    multiLine: true,
  ).firstMatch(text);
  if (match == null) {
    return null;
  }
  final platforms = <String>{};
  for (final raw in match.group(1)!.split(RegExp(r'[、，,/\s]+'))) {
    switch (raw.trim().toLowerCase()) {
      case '全平台' || 'all':
        platforms.add('all');
      case 'windows' || 'win':
        platforms.add('windows');
      case 'linux':
        platforms.add('linux');
      case 'pc' || '桌面' || '桌面端':
        platforms
          ..add('windows')
          ..add('linux');
      case 'android' || '安卓' || '移动端' || '手机':
        platforms.add('android');
    }
  }

  return platforms.isEmpty ? const {'all'} : platforms;
}

@visibleForTesting
bool releaseAffectsPlatform(Set<String>? platforms, String myPlatform) {
  if (platforms == null) {
    return true;
  }
  if (platforms.contains('all')) {
    return true;
  }
  return platforms.contains(myPlatform);
}
