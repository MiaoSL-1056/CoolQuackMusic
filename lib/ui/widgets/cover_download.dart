import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../config/app_config.dart';
import '../../services/android_storage_access.dart';
import '../../services/image_disk_cache.dart';
import 'toast.dart';

/// 长按播放页封面下载封面图到下载目录。
Future<void> downloadCoverToDownloads({
  required String? coverUrl,
  required String title,
}) async {
  final url = coverUrl?.trim() ?? '';
  if (url.isEmpty) {
    Toast.info('这首歌没有封面可下载');
    return;
  }
  try {
    Uint8List? bytes;
    // 优先用封面磁盘缓存（界面通常已加载过），不重复走网络。
    final cached = await ImageDiskCache.instance.lookup(url);
    if (cached != null) {
      bytes = await cached.readAsBytes();
    }
    bytes ??= await _fetchCover(url);
    if (bytes == null || bytes.isEmpty) {
      Toast.error('封面下载失败');
      return;
    }
    final ext = _imageExt(bytes);
    final base = _safeName(title);
    final dir = await _coverAlbumDir();
    if (dir == null) {
      Toast.error('需要授予存储权限，封面才能保存到相册');
      return;
    }
    var file = File('${dir.path}/$base - 封面.$ext');
    var n = 2;
    while (file.existsSync()) {
      file = File('${dir.path}/$base - 封面 ($n).$ext');
      n++;
    }
    await file.writeAsBytes(bytes, flush: true);
    await AndroidStorageAccess.scanFile(file.path);
    Toast.success('封面已保存：${file.uri.pathSegments.last}');
  } catch (_) {
    Toast.error('封面下载失败');
  }
}

/// 封面保存目录：Android 为系统相册 Pictures/CoolQuackMusic；
/// 桌面端落在文档目录 Pictures/CoolQuackMusic。
Future<Directory?> _coverAlbumDir() async {
  if (Platform.isAndroid) {
    var granted = await AndroidStorageAccess.hasSharedStorageAccess();
    if (!granted) {
      granted = await AndroidStorageAccess.requestAccess();
    }
    if (!granted) return null;
    final dir = Directory(
      '/storage/emulated/0/Pictures/${AppConfig.coverAlbumDirName}',
    );
    await dir.create(recursive: true);
    return dir;
  }
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory(
    '${base.path}/Pictures/${AppConfig.coverAlbumDirName}',
  );
  await dir.create(recursive: true);
  return dir;
}

Future<Uint8List?> _fetchCover(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final isBili = uri.host.contains('hdslb.com') || uri.host.contains('bilibili');
  final resp = await http
      .get(
        uri,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/122.0 Safari/537.36',
          if (isBili) 'Referer': 'https://www.bilibili.com/',
        },
      )
      .timeout(const Duration(seconds: 20));
  if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
  return resp.bodyBytes;
}

String _safeName(String title) {
  var name = title.trim().replaceAll(RegExp(r'[\\/:*?"<>|\r\n\t]'), '_');
  if (name.isEmpty) name = '封面';
  if (name.length > 80) name = name.substring(0, 80);
  return name;
}

String _imageExt(Uint8List bytes) {
  if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) return 'jpg';
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'webp';
  }
  return 'jpg';
}
