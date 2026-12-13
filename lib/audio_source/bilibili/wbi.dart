import 'dart:convert';

import 'package:crypto/crypto.dart';

/// B 站 WBI 签名。
///
/// 流程：
/// 1. `GET /x/web-interface/nav` 取 `img_url` / `sub_url` 的文件名；
/// 2. 拼接后按固定重排表取前 32 位得到 mixin key；
/// 3. 参数按 key 排序 + `wts`，加 mixin key 做 MD5 得到 `w_rid`。
class WbiSigner {
  WbiSigner(this.mixinKey);

  final String mixinKey;

  /// WBI 重排表（B 站前端固定常量）。
  static const _mixinKeyEncTab = <int>[
    46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, //
    27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13, //
    37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4, //
    22, 25, 54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
  ];

  /// 由两个 URL 的文件名（去掉扩展名）拼出 mixin key。
  static String mixinKeyFrom(String imgUrl, String subUrl) {
    final img = imgUrl.split('/').last.split('.').first;
    final sub = subUrl.split('/').last.split('.').first;
    final raw = '$img$sub';
    final buf = StringBuffer();
    for (final i in _mixinKeyEncTab) {
      if (i < raw.length) buf.write(raw[i]);
    }
    final key = buf.toString();
    return key.length > 32 ? key.substring(0, 32) : key;
  }

  /// 给参数表签名，返回带 `w_rid` / `wts` 的新表。
  Map<String, String> sign(Map<String, String> params, {int? timestamp}) {
    final wts = timestamp ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final all = <String, String>{...params, 'wts': '$wts'};
    final sortedKeys = all.keys.toList()..sort();
    final query = sortedKeys
        .map((k) => '${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent(all[k]!)}')
        .join('&');
    final wRid = md5.convert(utf8.encode('$query$mixinKey')).toString();
    return {...all, 'w_rid': wRid};
  }
}
