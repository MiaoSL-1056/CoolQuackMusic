import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/music_models.dart';
import 'local_artwork_service.dart';

class SystemMediaArtResolver {
  SystemMediaArtResolver({required this.resolve, required this.onReady});

  final Future<Uri?> Function(String target) resolve;

  final void Function() onReady;

  String? _target;

  Uri? _uri;

  Uri? artUriFor(String? coverUrl) {
    if (coverUrl == null) return null;
    if (!LocalArtworkService.isArtworkUrl(coverUrl)) {
      return Uri.tryParse(coverUrl);
    }
    final target = LocalArtworkService.targetOf(coverUrl);
    return target != null && target == _target ? _uri : null;
  }

  void ensure(Song song) {
    final coverUrl = song.coverUrl;
    final target = coverUrl == null
        ? null
        : LocalArtworkService.targetOf(coverUrl);

    if (target == null) {
      _target = null;
      _uri = null;
      return;
    }
    if (target == _target) return;
    _target = target;
    _uri = null;
    unawaited(() async {
      Uri? uri;
      try {
        uri = await resolve(target);
      } catch (error) {
        debugPrint('[AudioHandler] 系统封面落盘失败: $target ($error)');
      }

      if (_target != target) return;
      if (uri == null) {
        _target = null;
        return;
      }
      _uri = uri;

      try {
        onReady();
      } catch (error, stack) {
        debugPrint('[AudioHandler] 系统封面就绪回调失败(忽略): $error\n$stack');
      }
    }());
  }
}
