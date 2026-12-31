import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

sealed class DeepLinkCommand {
  const DeepLinkCommand();
}

class DeepLinkPlayCommand extends DeepLinkCommand {
  const DeepLinkPlayCommand(this.query);

  final String query;
}

enum DeepLinkControlAction { next, previous, play, pause, toggle }

class DeepLinkControlCommand extends DeepLinkCommand {
  const DeepLinkControlCommand(this.action);

  final DeepLinkControlAction action;
}

typedef DeepLinkCommandHandler = Future<void> Function(DeepLinkCommand command);

class DeepLinkService {
  DeepLinkService({
    required this.onCommand,
    @visibleForTesting MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'coolquack_music/deep_link';

  static const String scheme = 'coolquack';

  static const String methodOnDeepLink = 'onDeepLink';

  static const String methodGetInitialLink = 'getInitialLink';

  final DeepLinkCommandHandler onCommand;
  final MethodChannel _channel;
  bool _started = false;
  bool _disposed = false;

  static DeepLinkCommand? parse(String? link) {
    if (link == null) return null;
    final text = link.trim();
    if (text.isEmpty) return null;
    try {
      final uri = Uri.tryParse(text);
      if (uri == null || uri.scheme.toLowerCase() != scheme) return null;
      final action = uri.host.toLowerCase();
      final params = uri.queryParameters;
      switch (action) {
        case 'play':
          final query =
              params['keyword'] ??
              params['song'] ??
              params['q'] ??
              params['title'];
          final trimmed = query?.trim();
          if (trimmed == null || trimmed.isEmpty) return null;
          return DeepLinkPlayCommand(trimmed);
        case 'control':
          final command = (params['action'] ?? params['cmd'])
              ?.trim()
              .toLowerCase();
          switch (command) {
            case 'next':
              return const DeepLinkControlCommand(DeepLinkControlAction.next);
            case 'prev':
            case 'previous':
              return const DeepLinkControlCommand(
                DeepLinkControlAction.previous,
              );
            case 'play':
              return const DeepLinkControlCommand(DeepLinkControlAction.play);
            case 'pause':
              return const DeepLinkControlCommand(DeepLinkControlAction.pause);
            case 'toggle':
              return const DeepLinkControlCommand(DeepLinkControlAction.toggle);
            default:
              return null;
          }
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _channel.setMethodCallHandler(_handleNativeCall);
    await requestInitialLink();
  }

  Future<void> requestInitialLink() async {
    if (_disposed) return;
    try {
      final link = await _channel.invokeMethod<String>(methodGetInitialLink);
      if (link != null && link.isNotEmpty) {
        await handleLink(link);
      }
    } catch (error) {
      debugPrint('[DeepLink] 获取冷启动链接失败（忽略）: $error');
    }
  }

  Future<void> handleLink(String link) async {
    if (_disposed) return;
    final command = parse(link);
    if (command == null) return;
    try {
      await onCommand(command);
    } catch (error) {
      debugPrint('[DeepLink] 执行指令失败（忽略）: $error');
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method != methodOnDeepLink) return null;
    final link = call.arguments;
    if (link is String && link.isNotEmpty) {
      await handleLink(link);
    }
    return null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
  }
}
