import 'package:flutter/foundation.dart';

enum LocalAudioEngine { mpv, exoPlayer, avFoundation, unknown }

LocalAudioEngine localAudioEngineFor(TargetPlatform platform) {
  return switch (platform) {
    TargetPlatform.windows || TargetPlatform.linux => LocalAudioEngine.mpv,
    TargetPlatform.android => LocalAudioEngine.exoPlayer,
    TargetPlatform.iOS || TargetPlatform.macOS => LocalAudioEngine.avFoundation,
    _ => LocalAudioEngine.unknown,
  };
}

LocalAudioEngine get currentLocalAudioEngine => kIsWeb
    ? LocalAudioEngine.unknown
    : localAudioEngineFor(defaultTargetPlatform);

const Map<LocalAudioEngine, Set<String>> localAudioSupportedExtensions = {
  LocalAudioEngine.mpv: {
    'mp3',
    'flac',
    'wav',
    'ogg',
    'oga',
    'opus',
    'm4a',
    'm4b',
    'mp4',
    'aac',
    'aiff',
    'aif',
    'aifc',
    'ape',
    'wma',
    'wv',
    'tta',
    'mka',
    'caf',
    'dsf',
    'dff',
  },
  LocalAudioEngine.exoPlayer: {
    'mp3',
    'flac',
    'wav',
    'ogg',
    'oga',
    'opus',
    'm4a',
    'm4b',
    'mp4',
    'aac',
    'mka',
    'amr',
  },
  LocalAudioEngine.avFoundation: {
    'mp3',
    'm4a',
    'm4b',
    'mp4',
    'aac',
    'wav',
    'aiff',
    'aif',
    'aifc',
    'caf',
    'flac',
  },

  LocalAudioEngine.unknown: <String>{},
};

String? localAudioExtensionOf(String path) {
  var name = path;
  if (name.contains('://')) {
    name = Uri.tryParse(name)?.path ?? '';
  }
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  final base = slash >= 0 ? name.substring(slash + 1) : name;
  final dot = base.lastIndexOf('.');
  if (dot <= 0 || dot == base.length - 1) return null;
  return base.substring(dot + 1).toLowerCase();
}

final Set<String> knownLocalAudioExtensions = {
  for (final set in localAudioSupportedExtensions.values) ...set,
};

bool isSupportedLocalAudio(String path, {LocalAudioEngine? engine}) {
  final ext = localAudioExtensionOf(path);
  if (ext == null) return true;
  if (!knownLocalAudioExtensions.contains(ext)) return true;
  final supported =
      localAudioSupportedExtensions[engine ?? currentLocalAudioEngine];
  if (supported == null || supported.isEmpty) return true;
  return supported.contains(ext);
}

String? unsupportedLocalAudioReason(String path, {LocalAudioEngine? engine}) {
  if (isSupportedLocalAudio(path, engine: engine)) return null;
  final ext = localAudioExtensionOf(path);
  final suffix = ext == null ? '该' : '.$ext';
  return '当前播放内核无法解码 $suffix 格式，可转成 FLAC/MP3 后再试';
}
