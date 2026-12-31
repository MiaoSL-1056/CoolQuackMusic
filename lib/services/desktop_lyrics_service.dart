import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'windows_desktop_lyrics_bridge.dart';

typedef DesktopLyricsVisibilityChanged =
    void Function({required bool visible, required bool userClosed});

typedef DesktopLyricsPlaybackAction = void Function(String action);

typedef DesktopLyricsLockChanged = void Function(bool locked);

typedef DesktopLyricsLikeToggle = void Function(String songHash);

class DesktopLyricsAlignment {
  const DesktopLyricsAlignment._();

  static const String split = 'split';
  static const String center = 'center';
  static const String left = 'left';
  static const String right = 'right';

  static const List<String> values = [center, left, right, split];

  static bool isSplit(String alignment) => alignment == split;

  static String forMobile(String alignment) =>
      alignment == split ? left : alignment;
}

class DesktopLyricsSettings {
  static const double fontSizeMin = 12.0;
  static const double fontSizeMax = 48.0;

  static const double defaultOpacity = 0.0;
  static const int defaultBackgroundColor = 0xFF1A1A2E;
  static const double defaultFontSize = 24.0;
  static const bool defaultSingleLine = false;
  static const String defaultAlignment = DesktopLyricsAlignment.split;
  static const double defaultTextOpacity = 1.0;
  static const int defaultPlayedTextColor = 0xFFFFD700;
  static const int defaultUnplayedTextColor = 0xFF00BFFF;

  static const bool defaultShowTranslation = false;

  static const double defaultMobileOpacity = 0.5;
  static const bool defaultMobileSingleLine = false;

  static const String defaultMobileAlignment = DesktopLyricsAlignment.left;

  const DesktopLyricsSettings({
    this.opacity = defaultOpacity,
    this.locked = false,
    this.passthrough = false,
    int? textColor,
    this.backgroundColor = defaultBackgroundColor,
    this.fontSize = defaultFontSize,
    this.singleLine = defaultSingleLine,
    this.alignment = defaultAlignment,
    this.textOpacity = defaultTextOpacity,
    this.playedTextColor = defaultPlayedTextColor,
    int? unplayedTextColor,
    this.showTranslation = defaultShowTranslation,
    this.hideOnPause = false,
  }) : unplayedTextColor =
           unplayedTextColor ?? textColor ?? defaultUnplayedTextColor;

  DesktopLyricsSettings withDefaultAppearance() => copyWith(
    opacity: defaultOpacity,
    backgroundColor: defaultBackgroundColor,
    fontSize: defaultFontSize,
    singleLine: defaultSingleLine,
    alignment: defaultAlignment,
    textOpacity: defaultTextOpacity,
    playedTextColor: defaultPlayedTextColor,
    unplayedTextColor: defaultUnplayedTextColor,
    showTranslation: defaultShowTranslation,
  );

  DesktopLyricsSettings withDefaultMobileAppearance() => copyWith(
    opacity: defaultMobileOpacity,
    backgroundColor: defaultBackgroundColor,
    fontSize: defaultFontSize,
    singleLine: defaultMobileSingleLine,
    alignment: defaultMobileAlignment,
    textOpacity: defaultTextOpacity,
    playedTextColor: defaultPlayedTextColor,
    unplayedTextColor: defaultUnplayedTextColor,
    showTranslation: defaultShowTranslation,
  );

  DesktopLyricsSettings withPlatformDefaultAppearance({
    required bool isDesktop,
  }) => isDesktop ? withDefaultAppearance() : withDefaultMobileAppearance();

  static DesktopLyricsSettings platformDefault({required bool isDesktop}) =>
      isDesktop
      ? const DesktopLyricsSettings(locked: true)
      : const DesktopLyricsSettings(
          opacity: defaultMobileOpacity,
          singleLine: defaultMobileSingleLine,
          alignment: defaultMobileAlignment,
          locked: true,
        );

  final double opacity;
  final bool locked;
  final bool passthrough;
  final int backgroundColor;
  final double fontSize;
  final bool singleLine;
  final String alignment;
  final double textOpacity;
  final int playedTextColor;
  final int unplayedTextColor;

  final bool showTranslation;

  final bool hideOnPause;

  int get textColor => unplayedTextColor;

  DesktopLyricsSettings copyWith({
    double? opacity,
    bool? locked,
    bool? passthrough,
    int? textColor,
    int? backgroundColor,
    double? fontSize,
    bool? singleLine,
    String? alignment,
    double? textOpacity,
    int? playedTextColor,
    int? unplayedTextColor,
    bool? showTranslation,
    bool? hideOnPause,
  }) {
    return DesktopLyricsSettings(
      opacity: opacity ?? this.opacity,
      locked: locked ?? this.locked,
      passthrough: passthrough ?? this.passthrough,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      fontSize: fontSize ?? this.fontSize,
      singleLine: singleLine ?? this.singleLine,
      alignment: alignment ?? this.alignment,
      textOpacity: textOpacity ?? this.textOpacity,
      playedTextColor: playedTextColor ?? this.playedTextColor,
      unplayedTextColor:
          unplayedTextColor ?? textColor ?? this.unplayedTextColor,
      showTranslation: showTranslation ?? this.showTranslation,
      hideOnPause: hideOnPause ?? this.hideOnPause,
    );
  }

  Map<String, dynamic> toMap() => {
    'opacity': opacity,
    'locked': locked,
    'passthrough': passthrough,
    'textColor': unplayedTextColor,
    'backgroundColor': backgroundColor,
    'fontSize': fontSize,
    'singleLine': singleLine,
    'alignment': alignment,
    'textOpacity': textOpacity,
    'playedTextColor': playedTextColor,
    'unplayedTextColor': unplayedTextColor,
    'showTranslation': showTranslation,
    'hideOnPause': hideOnPause,
  };

  @override
  bool operator ==(Object other) =>
      other is DesktopLyricsSettings &&
      other.opacity == opacity &&
      other.locked == locked &&
      other.passthrough == passthrough &&
      other.backgroundColor == backgroundColor &&
      other.fontSize == fontSize &&
      other.singleLine == singleLine &&
      other.alignment == alignment &&
      other.textOpacity == textOpacity &&
      other.playedTextColor == playedTextColor &&
      other.unplayedTextColor == unplayedTextColor &&
      other.showTranslation == showTranslation &&
      other.hideOnPause == hideOnPause;

  @override
  int get hashCode => Object.hash(
    opacity,
    locked,
    passthrough,
    backgroundColor,
    fontSize,
    singleLine,
    alignment,
    textOpacity,
    playedTextColor,
    unplayedTextColor,
    showTranslation,
    hideOnPause,
  );

  factory DesktopLyricsSettings.fromMap(Map<String, dynamic> map) {
    return DesktopLyricsSettings(
      opacity: (map['opacity'] as num?)?.toDouble() ?? defaultOpacity,
      locked: map['locked'] as bool? ?? false,
      passthrough: map['passthrough'] as bool? ?? false,
      backgroundColor:
          (map['backgroundColor'] as num?)?.toInt() ?? defaultBackgroundColor,
      fontSize: (map['fontSize'] as num?)?.toDouble() ?? defaultFontSize,
      singleLine: map['singleLine'] as bool? ?? defaultSingleLine,
      alignment: map['alignment'] as String? ?? defaultAlignment,
      textOpacity:
          (map['textOpacity'] as num?)?.toDouble() ?? defaultTextOpacity,
      playedTextColor:
          (map['playedTextColor'] as num?)?.toInt() ?? defaultPlayedTextColor,
      unplayedTextColor:
          (map['unplayedTextColor'] as num?)?.toInt() ??
          (map['textColor'] as num?)?.toInt() ??
          defaultUnplayedTextColor,

      hideOnPause: map['hideOnPause'] as bool? ?? false,
      showTranslation:
          map['showTranslation'] as bool? ?? defaultShowTranslation,
    );
  }
}

class DesktopLyricsColorScheme {
  const DesktopLyricsColorScheme({
    required this.name,
    required this.unplayedTextColor,
    required this.playedTextColor,
  });

  final String name;
  final int unplayedTextColor;
  final int playedTextColor;

  static const List<DesktopLyricsColorScheme> presets = [
    DesktopLyricsColorScheme(
      name: '经典',
      unplayedTextColor: 0xFF00BFFF,
      playedTextColor: 0xFFFFD700,
    ),

    DesktopLyricsColorScheme(
      name: '鎏金',
      unplayedTextColor: 0xFFFFFFFF,
      playedTextColor: 0xFFFFD700,
    ),
    DesktopLyricsColorScheme(
      name: '樱粉',
      unplayedTextColor: 0xFFFFFFFF,
      playedTextColor: 0xFFFF69B4,
    ),
    DesktopLyricsColorScheme(
      name: '青柠',
      unplayedTextColor: 0xFFFFFFFF,
      playedTextColor: 0xFF00FF7F,
    ),
    DesktopLyricsColorScheme(
      name: '落日',
      unplayedTextColor: 0xFFFFFFFF,
      playedTextColor: 0xFFFF6347,
    ),

    DesktopLyricsColorScheme(
      name: '月白',
      unplayedTextColor: 0xFF90A4AE,
      playedTextColor: 0xFFFFFFFF,
    ),
  ];

  static DesktopLyricsColorScheme? matchFor(DesktopLyricsSettings settings) {
    for (final scheme in presets) {
      if (scheme.unplayedTextColor == settings.unplayedTextColor &&
          scheme.playedTextColor == settings.playedTextColor) {
        return scheme;
      }
    }
    return null;
  }
}

class DesktopLyricsService {
  static const _channel = MethodChannel('coolquack_music/desktop_lyrics');
  static bool _handlerAttached = false;
  static DesktopLyricsVisibilityChanged? _visibilityChanged;
  static DesktopLyricsPlaybackAction? _playbackAction;
  static DesktopLyricsLockChanged? _lockChanged;
  static ValueChanged<DesktopLyricsSettings>? _settingsChanged;
  static VoidCallback? _openSettingsRequested;
  static DesktopLyricsLikeToggle? _likeToggle;

  String _cachedCurrent = '';
  String _cachedNext = '';
  bool _cachedActiveOnBottom = false;

  String _cachedCurrentTranslation = '';
  bool _cachedHasTranslation = false;

  static final WindowsDesktopLyricsBridge? _windowsBridge = _isDesktopBridge
      ? WindowsDesktopLyricsBridge(
          onVisibilityChanged: _forwardVisibilityChanged,
          onPlaybackAction: _forwardPlaybackAction,
          onLockChanged: _forwardLockChanged,
          onSettingsChanged: _forwardSettingsChanged,
          onOpenSettings: _forwardOpenSettings,
          onToggleLike: _forwardLikeToggle,
        )
      : null;

  static bool get _isDesktopBridge =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  static void _forwardVisibilityChanged({
    required bool visible,
    required bool userClosed,
  }) {
    _visibilityChanged?.call(visible: visible, userClosed: userClosed);
  }

  static void _forwardPlaybackAction(String action) {
    _playbackAction?.call(action);
  }

  static void _forwardLockChanged(bool locked) {
    _lockChanged?.call(locked);
  }

  static void _forwardSettingsChanged(DesktopLyricsSettings settings) {
    _settingsChanged?.call(settings);
  }

  static void _forwardOpenSettings() {
    _openSettingsRequested?.call();
  }

  static void _forwardLikeToggle(String songHash) {
    _likeToggle?.call(songHash);
  }

  DesktopLyricsService() {
    _attachHandler();
  }

  static bool get isSupportedPlatform {
    return !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux);
  }

  static Future<void> shutdown() async {
    await _windowsBridge?.hide();
  }

  void setVisibilityChangedHandler(DesktopLyricsVisibilityChanged? handler) {
    _visibilityChanged = handler;
  }

  void setPlaybackActionHandler(DesktopLyricsPlaybackAction? handler) {
    _playbackAction = handler;
  }

  void setLockChangedHandler(DesktopLyricsLockChanged? handler) {
    _lockChanged = handler;
  }

  void setSettingsChangedHandler(ValueChanged<DesktopLyricsSettings>? handler) {
    _settingsChanged = handler;
  }

  void setOpenSettingsHandler(VoidCallback? handler) {
    _openSettingsRequested = handler;
  }

  void setLikeToggleHandler(DesktopLyricsLikeToggle? handler) {
    _likeToggle = handler;
  }

  static void _attachHandler() {
    if (_handlerAttached) return;
    _handlerAttached = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onVisibilityChanged') {
        final args = call.arguments;
        if (args is! Map) {
          return;
        }
        _visibilityChanged?.call(
          visible: args['visible'] as bool? ?? false,
          userClosed: args['userClosed'] as bool? ?? false,
        );
      } else if (call.method == 'controlPlayback') {
        final action = call.arguments?.toString();
        if (action != null && action.isNotEmpty) {
          _playbackAction?.call(action);
        }
      }
    });
  }

  Future<bool> checkPermission() async {
    if (!isSupportedPlatform) return false;

    if (_isDesktopBridge) return true;
    try {
      final result = await _channel.invokeMethod<bool>('checkPermission');
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> requestPermission() async {
    if (!isSupportedPlatform) return;

    if (_isDesktopBridge) return;
    try {
      await _channel.invokeMethod<void>('requestPermission');
    } on MissingPluginException {}
  }

  Future<bool> show({required String title, required String artist}) async {
    if (!isSupportedPlatform) return false;
    if (_isDesktopBridge) {
      return await _windowsBridge?.show(title: title, artist: artist) ?? false;
    }
    try {
      await _channel.invokeMethod<void>('show', {
        'title': title,
        'artist': artist,

        'current': _cachedCurrent,
        'next': _cachedNext,
        'activeOnBottom': _cachedActiveOnBottom,
        'currentTranslation': _cachedCurrentTranslation,
        'hasTranslation': _cachedHasTranslation,
        'lyricPayload': true,
      });
      return true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void cacheLyrics({
    required String current,
    required String next,
    required bool activeOnBottom,
    String currentTranslation = '',
    bool hasTranslation = false,
  }) {
    _cachedCurrent = current;
    _cachedNext = next;
    _cachedActiveOnBottom = activeOnBottom;
    _cachedCurrentTranslation = currentTranslation;
    _cachedHasTranslation = hasTranslation;
  }

  Future<void> cacheNativeLyrics({
    required String current,
    required String next,
    required bool activeOnBottom,
    String currentTranslation = '',
    bool hasTranslation = false,
  }) async {
    cacheLyrics(
      current: current,
      next: next,
      activeOnBottom: activeOnBottom,
      currentTranslation: currentTranslation,
      hasTranslation: hasTranslation,
    );
    if (!isSupportedPlatform || _isDesktopBridge) return;
    try {
      await _channel.invokeMethod<void>('cacheLyrics', {
        'current': current,
        'next': next,
        'activeOnBottom': activeOnBottom,
        'currentTranslation': currentTranslation,
        'hasTranslation': hasTranslation,
      });
    } on MissingPluginException {}
  }

  Future<void> hide({bool transient = false}) async {
    if (!isSupportedPlatform) return;
    if (_isDesktopBridge) {
      await _windowsBridge?.hide();
      return;
    }
    try {
      await _channel.invokeMethod<void>('hide', {'transient': transient});
    } on MissingPluginException {}
  }

  Future<void> showToast(String message) async {
    if (!isSupportedPlatform || _isDesktopBridge) return;
    try {
      await _channel.invokeMethod<void>('showToast', {'message': message});
    } on MissingPluginException {}
  }

  Future<void> updateLyrics({
    required String current,
    required String next,
    required bool activeOnBottom,
    String currentTranslation = '',
    bool hasTranslation = false,
  }) async {
    cacheLyrics(
      current: current,
      next: next,
      activeOnBottom: activeOnBottom,
      currentTranslation: currentTranslation,
      hasTranslation: hasTranslation,
    );
    if (!isSupportedPlatform) return;
    if (_isDesktopBridge) {
      await _windowsBridge?.updateLyrics(
        current: current,
        next: next,
        activeOnBottom: activeOnBottom,
      );
      return;
    }
    try {
      await _channel.invokeMethod<void>('updateLyrics', {
        'current': current,
        'next': next,
        'activeOnBottom': activeOnBottom,
        'currentTranslation': currentTranslation,
        'hasTranslation': hasTranslation,
      });
    } on MissingPluginException {}
  }

  Future<void> updatePlayState({required bool isPlaying}) async {
    if (!isSupportedPlatform) return;
    if (_isDesktopBridge) {
      await _windowsBridge?.updatePlayState(isPlaying: isPlaying);
      return;
    }
    try {
      await _channel.invokeMethod<void>('updatePlayState', {
        'isPlaying': isPlaying,
      });
    } on MissingPluginException {}
  }

  Future<void> updateKaraokeProgress({
    required double progress,
    required Duration? lineDuration,
    required bool isPlaying,
  }) async {
    if (!isSupportedPlatform) return;

    if (_isDesktopBridge) {
      await _windowsBridge?.updateKaraokeProgress(
        progress: progress,
        lineDuration: lineDuration,
        isPlaying: isPlaying,
      );
      return;
    }
    try {
      await _channel.invokeMethod<void>('updateKaraokeProgress', {
        'progress': progress,
        'lineDurationMs': lineDuration?.inMilliseconds ?? 0,
        'isPlaying': isPlaying,
      });
    } on MissingPluginException {}
  }

  Future<void> updateSettings(DesktopLyricsSettings settings) async {
    if (!isSupportedPlatform) return;
    if (_isDesktopBridge) {
      await _windowsBridge?.updateSettings(settings);
      return;
    }

    final payload = settings.toMap();
    payload['alignment'] = DesktopLyricsAlignment.forMobile(settings.alignment);
    try {
      await _channel.invokeMethod<void>('updateSettings', payload);
    } on MissingPluginException {}
  }

  Future<void> updateLikeState({
    required bool liked,
    required bool canLike,
    required String songHash,
  }) async {
    if (!isSupportedPlatform) return;
    if (_isDesktopBridge) {
      await _windowsBridge?.updateLikeState(
        liked: liked,
        canLike: canLike,
        songHash: songHash,
      );
    }
  }

  Future<void> setAppForeground({required bool isForeground}) async {
    if (!isSupportedPlatform) return;
    if (_isDesktopBridge) {
      await _windowsBridge?.setAppForeground(isForeground: isForeground);
      return;
    }
    try {
      await _channel.invokeMethod<void>('setAppForeground', {
        'isForeground': isForeground,
      });
    } on MissingPluginException {}
  }

  Future<bool> isVisible() async {
    if (!isSupportedPlatform) return false;
    if (_isDesktopBridge) return _windowsBridge?.isVisible ?? false;
    try {
      final result = await _channel.invokeMethod<bool>('isVisible');
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
