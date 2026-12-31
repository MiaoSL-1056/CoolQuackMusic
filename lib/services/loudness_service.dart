import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api.dart' as rust;

class LoudnessService {
  LoudnessService() {
    _registerProgressHandler();
  }

  static const _channel = MethodChannel('coolquack_music/audio_effects');
  static const _cacheKey = 'loudness_cache';
  static const _enabledKey = 'loudness_enabled';

  static const double targetLufs = -14.0;

  static const int _maxCacheSize = 1000;

  static const double _maxGainDb = 6.0;

  static const int _rampDurationMs = 250;

  static const int _progressIntervalMs = 500;

  static const double progressGainThreshold = 0.3;

  static const int earlyProgressWallMs = 3000;

  static const double emaAlpha = 0.3;

  static bool verboseLog = false;

  static void log(String msg) {
    if (verboseLog) {
      // ignore: avoid_print
      print('[loudness] $msg');
    }
  }

  final Map<String, double> _cache = {};
  bool _enabled = false;
  bool _initialized = false;

  Timer? _volumeRampTimer;

  Completer<void>? _volumeRampCompleter;

  void Function(double lufs, int analyzedMs)? _activeProgressCallback;

  bool get isEnabled => _enabled;
  bool get isInitialized => _initialized;

  void _registerProgressHandler() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onLoudnessProgress':
          final args = call.arguments as Map?;
          if (args == null) return null;
          final lufs = (args['lufs'] as num?)?.toDouble();
          final analyzedMs = (args['analyzedMs'] as num?)?.toInt();
          if (lufs == null || !lufs.isFinite || analyzedMs == null) return null;

          final cb = _activeProgressCallback;
          if (cb != null) {
            cb(lufs, analyzedMs);
          }
          return null;
        default:
          return null;
      }
    });
  }

  Future<void> clearCache() async {
    _cache.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cacheKey);
  }

  int get cacheCount => _cache.length;

  ({double? gainDb, bool fromCache}) gainFromCache(String songHash) {
    if (!_enabled || songHash.isEmpty) return (gainDb: null, fromCache: false);
    final cached = _cache[songHash];
    if (cached == null) {
      log('cache MISS hash=${_shortHash(songHash)} → 需原生分析');
      return (gainDb: null, fromCache: false);
    }
    final gain = _clampedGainFromLufs(cached);
    log(
      'cache HIT hash=${_shortHash(songHash)} lufs=${cached.toStringAsFixed(1)} gain=${gain.toStringAsFixed(2)}dB',
    );
    return (gainDb: gain, fromCache: true);
  }

  static String _shortHash(String hash) =>
      hash.length > 8 ? hash.substring(0, 8) : hash;

  bool get isAnalysisSupported {
    if (kIsWeb) return false;
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      return true;
    }
    return Platform.isWindows || Platform.isLinux;
  }

  static bool get _useRustAnalyzer {
    assert(!kIsWeb);
    return Platform.isWindows || Platform.isLinux;
  }

  Future<void> init() async {
    if (_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    _enabled = prefs.getBool(_enabledKey) ?? false;
    final json = prefs.getString(_cacheKey);
    if (json != null) {
      try {
        final map = jsonDecode(json) as Map<String, dynamic>;
        _cache.addAll(map.map((k, v) => MapEntry(k, (v as num).toDouble())));
      } catch (_) {}
    }
    _initialized = true;
  }

  Future<void> setEnabled({
    required bool enabled,
    required AudioPlayer audioPlayer,
    int? audioSessionId,
    double userVolume = 1.0,
  }) async {
    if (_enabled == enabled) return;
    _enabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
    if (!enabled) {
      await resetGain(
        audioPlayer: audioPlayer,
        audioSessionId: audioSessionId,
        userVolume: userVolume,
      );
    }
  }

  double _clampedGainFromLufs(double lufs) =>
      (targetLufs - lufs).clamp(-_maxGainDb, _maxGainDb);

  Future<double?> analyzeAndComputeGain({
    required String songHash,
    required String url,
    void Function(double gainDb, double lufs, int analyzedMs, bool isFinal)?
    onProgress,
  }) async {
    if (!_enabled || songHash.isEmpty) return null;

    final cached = _cache.remove(songHash);
    if (cached != null) {
      _cache[songHash] = cached;
      final gain = _clampedGainFromLufs(cached);
      return gain;
    }

    if (!isAnalysisSupported) {
      log('analyze SKIP hash=${_shortHash(songHash)} 平台不支持原生分析');
      return null;
    }

    log(
      'analyze START hash=${_shortHash(songHash)} url=$url interval=${_progressIntervalMs}ms',
    );

    if (_useRustAnalyzer) {
      return _analyzeViaRust(
        songHash: songHash,
        url: url,
        onProgress: onProgress,
      );
    }

    _activeProgressCallback = (lufs, analyzedMs) {
      final gain = _clampedGainFromLufs(lufs);
      log(
        'analyze PROGRESS hash=${_shortHash(songHash)} lufs=${lufs.toStringAsFixed(1)} gain=${gain.toStringAsFixed(2)}dB analyzed=${analyzedMs}ms',
      );
      onProgress?.call(gain, lufs, analyzedMs, false);
    };

    try {
      final result = await _channel.invokeMethod<Map>('analyzeLoudness', {
        'url': url,
        'progressIntervalMs': _progressIntervalMs,
      });

      _activeProgressCallback = null;

      if (result == null) {
        log('analyze CANCELLED hash=${_shortHash(songHash)} (切歌或手动取消)');
        return null;
      }
      final lufs = (result['lufs'] as num?)?.toDouble();
      if (lufs == null || !lufs.isFinite) {
        log('analyze INVALID hash=${_shortHash(songHash)} result=$result');
        return null;
      }
      final gain = _clampedGainFromLufs(lufs);

      final analyzedMs = (result['analyzedMs'] as num?)?.toInt() ?? 0;
      log(
        'analyze DONE hash=${_shortHash(songHash)} lufs=${lufs.toStringAsFixed(1)} gain=${gain.toStringAsFixed(2)}dB analyzed=${analyzedMs}ms sampleRate=${result['sampleRate']}',
      );
      onProgress?.call(gain, lufs, analyzedMs, true);

      _cacheLufs(songHash, lufs);
      return gain;
    } on PlatformException catch (e) {
      _activeProgressCallback = null;
      log(
        'analyze FAILED hash=${_shortHash(songHash)} ${e.code}: ${e.message}',
      );
      return null;
    } on MissingPluginException {
      _activeProgressCallback = null;
      log('analyze NO_PLUGIN hash=${_shortHash(songHash)} (非 Android/iOS)');
      return null;
    }
  }

  Future<double?> _analyzeViaRust({
    required String songHash,
    required String url,
    void Function(double gainDb, double lufs, int analyzedMs, bool isFinal)?
    onProgress,
  }) async {
    final completer = Completer<double?>();
    StreamSubscription<rust.LoudnessEvent>? subscription;
    var settled = false;

    Future<void> finish(double? value) async {
      if (settled) return;
      settled = true;
      await subscription?.cancel();
      if (!completer.isCompleted) completer.complete(value);
    }

    try {
      final stream = rust.analyzeLoudness(url: url);
      subscription = stream.listen(
        (event) {
          final failure = event.failure;
          if (failure != null) {
            log('analyze FAILED(rust) hash=${_shortHash(songHash)} $failure');
            finish(null);
            return;
          }
          final lufs = event.lufs;
          if (!lufs.isFinite) {
            log(
              'analyze INVALID(rust) hash=${_shortHash(songHash)} lufs=$lufs',
            );
            finish(null);
            return;
          }
          final gain = _clampedGainFromLufs(lufs);
          final analyzedMs = event.analyzedMs.toInt();
          onProgress?.call(gain, lufs, analyzedMs, event.isFinal);
          if (event.isFinal) {
            log(
              'analyze DONE(rust) hash=${_shortHash(songHash)} lufs=${lufs.toStringAsFixed(1)} gain=${gain.toStringAsFixed(2)}dB analyzed=${analyzedMs}ms',
            );
            _cacheLufs(songHash, lufs);
            finish(gain);
          }
        },
        onError: (Object error) {
          log('analyze FAILED(rust) hash=${_shortHash(songHash)} $error');
          finish(null);
        },
        onDone: () {
          log('analyze CANCELLED(rust) hash=${_shortHash(songHash)}');
          finish(null);
        },
        cancelOnError: false,
      );
    } catch (error) {
      log('analyze RUST_ERROR hash=${_shortHash(songHash)} $error');
      finish(null);
    }

    return completer.future;
  }

  void _cacheLufs(String songHash, double lufs) {
    _cache.remove(songHash);
    _cache[songHash] = lufs;
    while (_cache.length > _maxCacheSize) {
      _cache.remove(_cache.keys.first);
    }
    unawaited(_persistCache());
    log('cache WRITE hash=${_shortHash(songHash)} size=${_cache.length}');
  }

  Future<void> cancelAnalysis() async {
    log('cancelAnalysis 调用 (切歌/关开关/清缓存)');
    _activeProgressCallback = null;
    if (!isAnalysisSupported) return;
    if (_useRustAnalyzer) {
      try {
        await rust.cancelLoudnessAnalysis();
      } catch (error) {
        debugPrint('[loudness] rust cancelLoudnessAnalysis 失败: $error');
      }
      return;
    }
    try {
      await _channel.invokeMethod<bool>('cancelLoudnessAnalysis');
    } on PlatformException catch (_) {
      // ignore: empty_catches
    } on MissingPluginException {
      // ignore: empty_catches
    }
  }

  Future<void> applyGain({
    required AudioPlayer audioPlayer,
    required int? audioSessionId,
    required double? gainDb,
    double userVolume = 1.0,

    bool instant = false,
  }) async {
    final user = userVolume.clamp(0.0, 1.0);
    if (!_enabled || gainDb == null || !gainDb.isFinite) {
      log('applyGain RESET (未启用或增益无效) instant=$instant user=$user');

      await resetGain(
        audioPlayer: audioPlayer,
        audioSessionId: audioSessionId,
        userVolume: user,
        instant: instant,
      );
      return;
    }

    final clampedGain = gainDb.clamp(-_maxGainDb, _maxGainDb);

    if (clampedGain <= 0) {
      final volume = (user * pow(10, clampedGain / 20)).clamp(0.0, 1.0);
      log(
        'applyGain ATTENUATE gain=${clampedGain.toStringAsFixed(2)}dB volume=${volume.toStringAsFixed(3)} instant=$instant user=$user',
      );
      await _disableNativeEnhancer(audioSessionId);
      await _setVolumeRamped(audioPlayer, volume, instant);
      return;
    }

    if (defaultTargetPlatform == TargetPlatform.android &&
        audioSessionId != null) {
      final gainMb = (clampedGain * 100).round().clamp(0, 1500);
      try {
        await _channel.invokeMethod<bool>('configureLoudnessGain', {
          'audioSessionId': audioSessionId,
          'enabled': true,
          'gainMb': gainMb,
        });

        log(
          'applyGain AMPLIFY(android) gain=${clampedGain.toStringAsFixed(2)}dB gainMb=$gainMb instant=$instant user=$user',
        );

        _abortVolumeRamp();
        await audioPlayer.setVolume(user);
        return;
      } on PlatformException catch (e) {
        log(
          'applyGain AMPLIFY(android) FAILED ${e.code}: ${e.message} → 降级 setVolume',
        );
      } on MissingPluginException {
        log('applyGain AMPLIFY(android) NO_PLUGIN → 降级 setVolume');
      }
    } else if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.windows)) {
      final volume = (user * pow(10, clampedGain / 20)).toDouble().clamp(
        0.0,
        _mpvMaxBoostVolume,
      );
      log(
        'applyGain AMPLIFY(mpv) gain=${clampedGain.toStringAsFixed(2)}dB volume=${volume.toStringAsFixed(3)} instant=$instant user=$user',
      );
      await _disableNativeEnhancer(audioSessionId);
      await _setVolumeRamped(audioPlayer, volume, instant);
      return;
    }

    log(
      'applyGain AMPLIFY_SKIP($defaultTargetPlatform) gain=${clampedGain.toStringAsFixed(2)}dB (平台不支持放大,保持用户音量 $user)',
    );

    _abortVolumeRamp();
    await audioPlayer.setVolume(user);
  }

  static const double _mpvMaxBoostVolume = 2.0;

  static double get _platformMaxVolume =>
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.linux ||
              defaultTargetPlatform == TargetPlatform.windows))
      ? _mpvMaxBoostVolume
      : 1.0;

  Future<void> _setVolumeRamped(
    AudioPlayer audioPlayer,
    double targetVolume, [
    bool instant = false,
  ]) async {
    _abortVolumeRamp();
    final maxVolume = _platformMaxVolume;
    final clampedTarget = targetVolume.clamp(0.0, maxVolume);
    final current = audioPlayer.volume;
    if (instant || (current - clampedTarget).abs() < 0.002) {
      await audioPlayer.setVolume(clampedTarget);
      return;
    }

    const steps = 12;
    final stepDuration = _rampDurationMs ~/ steps;
    var i = 0;
    final completer = Completer<void>();
    _volumeRampCompleter = completer;
    void finish() {
      if (!completer.isCompleted) completer.complete();
    }

    _volumeRampTimer = Timer.periodic(Duration(milliseconds: stepDuration), (
      t,
    ) {
      i++;
      final t01 = i / steps;
      final v = current + (clampedTarget - current) * t01;

      audioPlayer
          .setVolume(v.clamp(0.0, maxVolume))
          .then(
            (_) {
              if (i >= steps && !completer.isCompleted) {
                t.cancel();
                if (identical(_volumeRampCompleter, completer)) {
                  _volumeRampCompleter = null;
                }
                audioPlayer
                    .setVolume(clampedTarget)
                    .then((_) => finish(), onError: (_, _) => finish());
              }
            },
            onError: (Object error, StackTrace stack) {
              debugPrint('[loudness] 音量渐变 setVolume 失败（终止 ramp）: $error');
              t.cancel();
              if (identical(_volumeRampCompleter, completer)) {
                _volumeRampCompleter = null;
              }
              finish();
            },
          );
    });
    return completer.future;
  }

  void _abortVolumeRamp() {
    _volumeRampTimer?.cancel();
    _volumeRampTimer = null;
    final pending = _volumeRampCompleter;
    _volumeRampCompleter = null;

    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
  }

  Future<void> _disableNativeEnhancer(int? audioSessionId) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;

    if (audioSessionId == null) return;
    try {
      await _channel.invokeMethod<bool>('configureLoudnessGain', {
        'audioSessionId': audioSessionId,
        'enabled': false,
        'gainMb': 0,
      });
    } on PlatformException catch (_) {
      // ignore: empty_catches
    } on MissingPluginException {
      // ignore: empty_catches
    }
  }

  Future<void> resetGain({
    required AudioPlayer audioPlayer,
    int? audioSessionId,
    double userVolume = 1.0,
    bool instant = false,
  }) async {
    if (defaultTargetPlatform == TargetPlatform.android &&
        audioSessionId != null) {
      try {
        await _channel.invokeMethod<bool>('configureLoudnessGain', {
          'audioSessionId': audioSessionId,
          'enabled': false,
          'gainMb': 0,
        });
      } on PlatformException catch (_) {
        // ignore: empty_catches
      } on MissingPluginException {
        // ignore: empty_catches
      }
    }
    await _setVolumeRamped(audioPlayer, userVolume.clamp(0.0, 1.0), instant);
  }

  Future<void> releaseNative() async {
    _abortVolumeRamp();
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<bool>('releaseLoudnessGain');
      } on PlatformException catch (_) {
        // ignore: empty_catches
      } on MissingPluginException {
        // ignore: empty_catches
      }
    }
  }

  Future<void> _persistCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(_cache));
  }
}
