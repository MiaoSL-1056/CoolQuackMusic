import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

enum LogLevel { debug, info, warning, error }

extension LogLevelLabel on LogLevel {
  String get label => switch (this) {
    LogLevel.debug => 'DEBUG',
    LogLevel.info => 'INFO',
    LogLevel.warning => 'WARNING',
    LogLevel.error => 'ERROR',
  };
}

class LogEntry {
  const LogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
    this.tag,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String message;

  final String? tag;

  String toLogLine() =>
      '${formatTimestamp(timestamp)} [${level.label}] $message';

  String format({bool includeTag = true}) {
    final tagPart = includeTag && tag != null && tag!.isNotEmpty
        ? ' [$tag]'
        : '';
    return '${formatTimestamp(timestamp)} [${level.label}]$tagPart $message';
  }

  static String formatTimestamp(DateTime dt) =>
      dt.toIso8601String().substring(0, 23);
}

class LogStats {
  const LogStats({
    required this.fileCount,
    required this.totalBytes,
    required this.entryCount,
    this.earliestDate,
    this.latestDate,
  });

  final int fileCount;
  final int totalBytes;

  final int entryCount;
  final DateTime? earliestDate;
  final DateTime? latestDate;

  String get formattedSize {
    if (totalBytes < 1024) return '$totalBytes B';
    if (totalBytes < 1024 * 1024) {
      return '${(totalBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(totalBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

class AppLogService {
  AppLogService._({
    required String? filePath,
    required int maxBufferLines,
    required int maxFileBytes,
    required int maxArchivedFiles,
  }) : _logFilePath = filePath,
       _maxBufferLines = maxBufferLines,
       _maxFileBytes = maxFileBytes,
       _maxArchivedFiles = maxArchivedFiles;

  static final AppLogService instance = AppLogService._(
    filePath: null,
    maxBufferLines: _kMaxBufferLines,
    maxFileBytes: _kMaxFileBytes,
    maxArchivedFiles: _kMaxArchivedFiles,
  );

  static const int _kMaxBufferLines = 2000;

  static const int _kMaxFileBytes = 1024 * 1024;

  static const int _kMaxArchivedFiles = 3;

  static const int _kMaxRecentEntries = 1000;

  static const int _kMaxMessageChars = 16 * 1024;
  static const Duration _flushInterval = Duration(milliseconds: 500);

  @visibleForTesting
  static AppLogService createForTest({
    required String filePath,
    int maxBufferLines = 64,
    int maxFileBytes = 1024,
    int maxArchivedFiles = 3,
  }) => AppLogService._(
    filePath: filePath,
    maxBufferLines: maxBufferLines,
    maxFileBytes: maxFileBytes,
    maxArchivedFiles: maxArchivedFiles,
  );

  final int _maxBufferLines;
  final int _maxFileBytes;
  final int _maxArchivedFiles;

  final List<String> _pending = [];

  final List<LogEntry> _recentEntries = [];
  final StreamController<LogEntry> _streamController =
      StreamController<LogEntry>.broadcast();

  Timer? _flushTimer;
  bool _flushing = false;
  String? _logFilePath;
  bool _debugPrintHooked = false;
  bool _hooksInstalled = false;
  static bool _installed = false;

  bool _suppressDebugPrintCapture = false;

  String? get logFilePath => _logFilePath;

  String? get logDirectoryPath =>
      _logFilePath == null ? null : File(_logFilePath!).parent.path;

  Stream<LogEntry> get logStream => _streamController.stream;

  List<LogEntry> get recentEntries => List.unmodifiable(_recentEntries);

  static Future<String?> resolveLogFilePath() async {
    try {
      final Directory base;
      if (!kIsWeb && Platform.isAndroid) {
        base =
            await getExternalStorageDirectory() ??
            await getApplicationDocumentsDirectory();
      } else {
        base = await getApplicationDocumentsDirectory();
      }
      final dir = Directory('${base.path}${Platform.pathSeparator}logs');
      await dir.create(recursive: true);
      return '${dir.path}${Platform.pathSeparator}app.log';
    } catch (_) {
      return null;
    }
  }

  static Future<void> install() async {
    if (_installed) return;
    _installed = true;
    instance._installHooks();
    instance._logFilePath = await resolveLogFilePath();
    instance.record(
      '=== ${AppConfig.appName} 日志会话开始 v${AppConfig.appVersion} ===',
    );
  }

  @visibleForTesting
  static bool get hooksInstalled => instance._hooksInstalled;

  void _installHooks() {
    if (_hooksInstalled) return;
    _hooksInstalled = true;
    installDebugPrintHook();

    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final stack = details.stack;
      record(
        '[FlutterError] ${details.exceptionAsString()}'
        '${stack == null ? '' : '\n$stack'}',
        level: LogLevel.error,
        tag: 'FlutterError',
      );
      _suppressDebugPrintCapture = true;
      try {
        originalOnError?.call(details);
      } finally {
        _suppressDebugPrintCapture = false;
      }
    };
  }

  static void installDebugPrintHook() {
    if (instance._debugPrintHooked) return;
    instance._debugPrintHooked = true;
    final original = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null &&
          message.isNotEmpty &&
          !instance._suppressDebugPrintCapture) {
        instance.log(message);
      }
      original(message, wrapWidth: wrapWidth);
    };
  }

  void log(String message) => record(message);

  void record(String message, {LogLevel? level, String? tag}) {
    final entry = LogEntry(
      timestamp: DateTime.now(),
      level: level ?? _inferLevel(message),
      message: _truncate(message),
      tag: tag ?? _extractTag(message),
    );

    _recentEntries.add(entry);
    if (_recentEntries.length > _kMaxRecentEntries) {
      _recentEntries.removeRange(0, _recentEntries.length - _kMaxRecentEntries);
    }
    if (!_streamController.isClosed) {
      _streamController.add(entry);
    }

    _pending.add(entry.toLogLine());
    if (_pending.length > _maxBufferLines) {
      _pending.removeAt(0);
    }
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_logFilePath == null) return;
    if (_flushTimer?.isActive ?? false) return;
    _flushTimer = Timer(_flushInterval, _onFlushTimer);
  }

  void _onFlushTimer() {
    _flushTimer = null;
    unawaited(flush());
  }

  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (_flushing) return;
    await _flushNow();
  }

  Future<void> _flushNow() async {
    if (_pending.isEmpty || _logFilePath == null) return;
    _flushing = true;
    try {
      final file = File(_logFilePath!);
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      await _rotateIfNeeded(file);

      final linesToWrite = List<String>.of(_pending);
      _pending.clear();

      final buffer = StringBuffer();
      final isFreshFile = !await file.exists() || await file.length() == 0;
      if (isFreshFile) {
        buffer.write(_buildDiagnosticsHeader());
      }
      for (final line in linesToWrite) {
        buffer.writeln(line);
      }
      await file.writeAsString(
        buffer.toString(),
        mode: FileMode.append,
        flush: false,
      );
    } catch (_) {
    } finally {
      _flushing = false;

      if (_pending.isNotEmpty) {
        _scheduleFlush();
      }
    }
  }

  Future<void> _rotateIfNeeded(File file) async {
    if (!await file.exists()) return;
    if (await file.length() <= _maxFileBytes) return;

    final base = file.path;
    if (_maxArchivedFiles <= 1) {
      final old = File('$base.old');
      if (await old.exists()) await old.delete();
      await file.rename(old.path);
      return;
    }

    final oldest = File('$base.old.${_maxArchivedFiles - 1}');
    if (await oldest.exists()) await oldest.delete();
    for (var i = _maxArchivedFiles - 2; i >= 1; i--) {
      final from = File('$base.old.$i');
      if (await from.exists()) await from.rename('$base.old.${i + 1}');
    }
    final firstArchive = File('$base.old');
    if (await firstArchive.exists()) await firstArchive.rename('$base.old.1');
    await file.rename('$base.old');
  }

  String _buildDiagnosticsHeader({bool forExport = false}) {
    final buffer = StringBuffer()
      ..writeln('==================================================')
      ..writeln('${AppConfig.appName}诊断日志')
      ..writeln(
        'App Version : ${AppConfig.appVersion} (${AppConfig.appVersionCode})',
      )
      ..writeln('Renderer    : ${AppConfig.rendererLabel} / ${AppConfig.abi}')
      ..writeln('OS Platform : ${_platformLabel()}')
      ..writeln('Screen      : ${_screenLabel()}');
    if (forExport) {
      buffer.writeln(
        'Exported At : ${LogEntry.formatTimestamp(DateTime.now())}',
      );
    }
    buffer
      ..writeln('Log Started : ${LogEntry.formatTimestamp(DateTime.now())}')
      ..writeln('==================================================');
    return buffer.toString();
  }

  String _platformLabel() {
    if (kIsWeb) return 'web';
    try {
      final os = Platform.operatingSystem;
      final version = Platform.operatingSystemVersion;
      return version.isEmpty ? os : '$os $version';
    } catch (_) {
      return 'unknown';
    }
  }

  String _screenLabel() {
    try {
      final views = WidgetsBinding.instance.platformDispatcher.views;
      if (views.isEmpty) return 'unknown';
      final view = views.first;
      final physical = view.physicalSize;
      if (physical.isEmpty) return 'unknown';
      final dpr = view.devicePixelRatio;
      if (dpr <= 0) return 'unknown';
      final logicalWidth = (physical.width / dpr).round();
      final logicalHeight = (physical.height / dpr).round();
      return '${physical.width.toInt()}x${physical.height.toInt()} '
          '@${dpr.toStringAsFixed(2)}x → ${logicalWidth}x$logicalHeight dp';
    } catch (_) {
      return 'unknown';
    }
  }

  List<String> _allLogFilePaths() {
    final base = _logFilePath;
    if (base == null) return const [];
    final paths = <String>[];
    for (var i = _maxArchivedFiles - 1; i >= 1; i--) {
      paths.add('$base.old.$i');
    }
    paths.add('$base.old');
    paths.add(base);
    return paths;
  }

  Future<LogStats> getLogStats() async {
    await flush();
    var fileCount = 0;
    var totalBytes = 0;
    DateTime? earliest;
    DateTime? latest;
    for (final path in _allLogFilePaths()) {
      try {
        final file = File(path);
        if (!await file.exists()) continue;
        final stat = await file.stat();
        fileCount++;
        totalBytes += stat.size;
        final modified = stat.modified;
        if (earliest == null || modified.isBefore(earliest)) {
          earliest = modified;
        }
        if (latest == null || modified.isAfter(latest)) {
          latest = modified;
        }
      } catch (_) {}
    }
    return LogStats(
      fileCount: fileCount,
      totalBytes: totalBytes,
      entryCount: _recentEntries.length,
      earliestDate: earliest,
      latestDate: latest,
    );
  }

  Future<String> exportLogsText({int? maxLines}) async {
    await flush();
    final buffer = StringBuffer()
      ..write(_buildDiagnosticsHeader(forExport: true));

    final lines = <String>[];
    for (final path in _allLogFilePaths()) {
      try {
        final file = File(path);
        if (!await file.exists()) continue;
        lines.addAll(await file.readAsLines());
      } catch (_) {}
    }
    if (lines.isEmpty) {
      for (final entry in _recentEntries) {
        lines.add(entry.toLogLine());
      }
    }

    buffer.writeln();
    if (maxLines != null && lines.length > maxLines) {
      buffer.writeln('... [较早日志已按行数上限截断，仅保留最近 $maxLines 行] ...');
      for (final line in lines.sublist(lines.length - maxLines)) {
        buffer.writeln(line);
      }
    } else {
      for (final line in lines) {
        buffer.writeln(line);
      }
    }
    return redactSensitive(buffer.toString());
  }

  static Future<Directory?> resolveExportDirectory({
    String? customDestinationDir,
  }) async {
    try {
      final custom = customDestinationDir?.trim();
      if (custom != null && custom.isNotEmpty) {
        return await _ensureDir(Directory(custom));
      }
      if (!kIsWeb && Platform.isAndroid) {
        final external = await getExternalStorageDirectory();
        if (external != null) {
          return await _ensureDir(
            Directory('${external.path}${Platform.pathSeparator}coolquack_logs'),
          );
        }
      } else if (!kIsWeb &&
          (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
        final downloads = await getDownloadsDirectory();
        if (downloads != null) {
          return await _ensureDir(
            Directory('${downloads.path}${Platform.pathSeparator}coolquack_logs'),
          );
        }
      }
      final base = await getApplicationDocumentsDirectory();
      return await _ensureDir(
        Directory('${base.path}${Platform.pathSeparator}logs'),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Directory> _ensureDir(Directory dir) async {
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<String?> exportLogsToFile({
    bool fullLogs = true,
    String? customContent,
    String? customDestinationDir,
  }) async {
    try {
      final text = customContent != null
          ? redactSensitive(customContent)
          : await exportLogsText(maxLines: fullLogs ? null : 2000);
      final dir = await resolveExportDirectory(
        customDestinationDir: customDestinationDir,
      );
      if (dir == null) return null;

      final prefix = customContent != null
          ? 'coolquack_filtered_log'
          : (fullLogs ? 'coolquack_full_log' : 'coolquack_recent_log');
      final name = '${prefix}_${_fileTimestamp(DateTime.now())}.txt';
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      await file.writeAsString(text, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<bool> copyLogsToClipboard({
    int? maxLines = 2000,
    String? customContent,
  }) async {
    try {
      final text = customContent != null
          ? redactSensitive(customContent)
          : await exportLogsText(maxLines: maxLines);
      await Clipboard.setData(ClipboardData(text: text));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearLogs() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    _pending.clear();
    _recentEntries.clear();

    for (final path in _allLogFilePaths()) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }

    record('=== 本地日志已清空，新会话开始 ===');
  }

  static String _fileTimestamp(DateTime now) {
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${now.year}${pad(now.month)}${pad(now.day)}'
        '_${pad(now.hour)}${pad(now.minute)}${pad(now.second)}';
  }

  String _truncate(String message) {
    if (message.length <= _kMaxMessageChars) return message;
    return '${message.substring(0, _kMaxMessageChars)}'
        '…（单条截断，共${message.length}字）';
  }

  static const List<String> _errorKeywords = [
    'error',
    'exception',
    'failed',
    'fatal',
    '失败',
    '异常',
    '错误',
    '崩溃',
  ];

  static const List<String> _warningKeywords = [
    'warning',
    'timeout',
    '超时',
    '警告',
    '降级',
  ];

  static LogLevel _inferLevel(String message) {
    final lower = message.toLowerCase();
    for (final keyword in _errorKeywords) {
      if (lower.contains(keyword)) return LogLevel.error;
    }
    for (final keyword in _warningKeywords) {
      if (lower.contains(keyword)) return LogLevel.warning;
    }
    return LogLevel.info;
  }

  static final RegExp _tagPrefixPattern = RegExp(
    r'^\[([^\[\]]{1,24})\](?:\[([^\[\]]{1,24})\])?',
  );

  static String? _extractTag(String message) {
    final match = _tagPrefixPattern.firstMatch(message);
    if (match == null) return null;
    final second = match.group(2);
    if (second != null && second.isNotEmpty) return second;
    return match.group(1);
  }

  static final RegExp _newLinePattern = RegExp(
    r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}) '
    r'\[(DEBUG|INFO|WARNING|ERROR)\] (.*)$',
  );

  static final RegExp _legacyLinePattern = RegExp(
    r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}) (.*)$',
  );

  static LogLevel _levelFromLabel(String label) {
    return switch (label) {
      'DEBUG' => LogLevel.debug,
      'WARNING' => LogLevel.warning,
      'ERROR' => LogLevel.error,
      _ => LogLevel.info,
    };
  }

  @visibleForTesting
  static LogEntry? parseLogLine(String line) {
    final modern = _newLinePattern.firstMatch(line);
    if (modern != null) {
      return LogEntry(
        timestamp: DateTime.parse(modern.group(1)!),
        level: _levelFromLabel(modern.group(2)!),
        message: modern.group(3)!,
      );
    }
    final legacy = _legacyLinePattern.firstMatch(line);
    if (legacy != null) {
      return LogEntry(
        timestamp: DateTime.parse(legacy.group(1)!),
        level: LogLevel.info,
        message: legacy.group(2)!,
      );
    }
    return null;
  }

  static final RegExp _sensitivePattern = RegExp(
    r'''(\b(?:token|t1|session(?:id)?|authorization|userid|user_id|cookie|password|passwd|signature)\b["']?\s*[=:]\s*["']?)((?:(?:bearer|basic)\s+)?[^&\s,;"']+)''',
    caseSensitive: false,
  );

  static String redactSensitive(String text) =>
      text.replaceAllMapped(_sensitivePattern, (match) => '${match[1]}***');
}
