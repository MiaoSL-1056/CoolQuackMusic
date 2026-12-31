import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum StatusBarLyricsContentMode {
  lyric('lyric', '歌词'),
  songName('song_name', '歌名');

  const StatusBarLyricsContentMode(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static StatusBarLyricsContentMode fromStorage(String? value) =>
      values.firstWhere(
        (mode) => mode.storageValue == value,
        orElse: () => StatusBarLyricsContentMode.lyric,
      );
}

enum StatusBarLyricsAlignment {
  left('left', '居左'),
  center('center', '居中');

  const StatusBarLyricsAlignment(this.storageValue, this.label);

  final String storageValue;
  final String label;

  static StatusBarLyricsAlignment fromStorage(String? value) =>
      values.firstWhere(
        (alignment) => alignment.storageValue == value,
        orElse: () => StatusBarLyricsAlignment.center,
      );
}

const List<int> statusBarLyricColorPresets = <int>[
  0xFF4ADE80,
  0xFFF472B6,
  0xFF60A5FA,
  0xFFA78BFA,
  0xFFFBBF24,
  0xFFFFFFFF,
  0xFF111111,
];

class StatusBarLyricsSettings {
  const StatusBarLyricsSettings({
    this.enabled = false,
    this.tapToToggle = false,
    this.showWhenPaused = false,
    this.contentMode = StatusBarLyricsContentMode.lyric,
    this.alignment = StatusBarLyricsAlignment.center,
    this.offsetX = 0,

    this.offsetY = 40,
    this.width = 320,
    this.textOpacity = 1,
    this.fontSize = 16,

    this.textColor = 0xFF4ADE80,
  });

  static const double offsetXMin = -40;
  static const double offsetXMax = 200;
  static const double offsetYMin = -10;
  static const double offsetYMax = 120;
  static const double widthMin = 120;
  static const double widthMax = 420;
  static const double textOpacityMin = 0.1;
  static const double textOpacityMax = 1;
  static const double fontSizeMin = 10;
  static const double fontSizeMax = 32;

  final bool enabled;

  final bool tapToToggle;

  final bool showWhenPaused;

  final StatusBarLyricsContentMode contentMode;
  final StatusBarLyricsAlignment alignment;

  final double offsetX;
  final double offsetY;

  final double width;

  final double textOpacity;

  final double fontSize;

  final int textColor;

  StatusBarLyricsSettings copyWith({
    bool? enabled,
    bool? tapToToggle,
    bool? showWhenPaused,
    StatusBarLyricsContentMode? contentMode,
    StatusBarLyricsAlignment? alignment,
    double? offsetX,
    double? offsetY,
    double? width,
    double? textOpacity,
    double? fontSize,
    int? textColor,
  }) {
    return StatusBarLyricsSettings(
      enabled: enabled ?? this.enabled,
      tapToToggle: tapToToggle ?? this.tapToToggle,
      showWhenPaused: showWhenPaused ?? this.showWhenPaused,
      contentMode: contentMode ?? this.contentMode,
      alignment: alignment ?? this.alignment,
      offsetX: offsetX ?? this.offsetX,
      offsetY: offsetY ?? this.offsetY,
      width: width ?? this.width,
      textOpacity: textOpacity ?? this.textOpacity,
      fontSize: fontSize ?? this.fontSize,
      textColor: textColor ?? this.textColor,
    );
  }

  Map<String, dynamic> toMap() => {
    'enabled': enabled,
    'tapToToggle': tapToToggle,
    'showWhenPaused': showWhenPaused,
    'contentMode': contentMode.storageValue,
    'alignment': alignment.storageValue,
    'offsetX': offsetX,
    'offsetY': offsetY,
    'width': width,
    'textOpacity': textOpacity,
    'fontSize': fontSize,
    'textColor': textColor,
  };

  factory StatusBarLyricsSettings.fromMap(Map<String, dynamic> map) {
    return StatusBarLyricsSettings(
      enabled: map['enabled'] as bool? ?? false,
      tapToToggle: map['tapToToggle'] as bool? ?? false,
      showWhenPaused: map['showWhenPaused'] as bool? ?? false,
      contentMode: StatusBarLyricsContentMode.fromStorage(
        map['contentMode'] as String?,
      ),
      alignment: StatusBarLyricsAlignment.fromStorage(
        map['alignment'] as String?,
      ),
      offsetX: ((map['offsetX'] as num?)?.toDouble() ?? 0).clamp(
        offsetXMin,
        offsetXMax,
      ),
      offsetY: ((map['offsetY'] as num?)?.toDouble() ?? 40).clamp(
        offsetYMin,
        offsetYMax,
      ),
      width: ((map['width'] as num?)?.toDouble() ?? 320).clamp(
        widthMin,
        widthMax,
      ),
      textOpacity: ((map['textOpacity'] as num?)?.toDouble() ?? 1).clamp(
        textOpacityMin,
        textOpacityMax,
      ),
      fontSize: ((map['fontSize'] as num?)?.toDouble() ?? 16).clamp(
        fontSizeMin,
        fontSizeMax,
      ),
      textColor: (map['textColor'] as num?)?.toInt() ?? 0xFF4ADE80,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is StatusBarLyricsSettings &&
      other.enabled == enabled &&
      other.tapToToggle == tapToToggle &&
      other.showWhenPaused == showWhenPaused &&
      other.contentMode == contentMode &&
      other.alignment == alignment &&
      other.offsetX == offsetX &&
      other.offsetY == offsetY &&
      other.width == width &&
      other.textOpacity == textOpacity &&
      other.fontSize == fontSize &&
      other.textColor == textColor;

  @override
  int get hashCode => Object.hash(
    enabled,
    tapToToggle,
    showWhenPaused,
    contentMode,
    alignment,
    offsetX,
    offsetY,
    width,
    textOpacity,
    fontSize,
    textColor,
  );
}

class StatusBarLyricsService {
  static const _channel = MethodChannel('coolquack_music/status_bar_lyrics');

  static bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> hasOverlayPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('hasOverlayPermission') ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestOverlayPermission() async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('requestOverlayPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> update({
    required String text,
    required StatusBarLyricsSettings settings,
  }) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('update', {
        'text': text,
        ...settings.toMap(),
      });
    } on MissingPluginException {
    } catch (_) {}
  }

  Future<void> updateSettings(StatusBarLyricsSettings settings) async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('updateSettings', settings.toMap());
    } on MissingPluginException {
    } catch (_) {}
  }

  Future<void> hide() async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod<void>('hide');
    } on MissingPluginException {
    } catch (_) {}
  }
}
