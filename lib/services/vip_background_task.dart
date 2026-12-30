import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'music_api.dart';
import 'prefs_write.dart';

enum VipClaimStatus { none, success, alreadyClaimed, failed }

class VipClaimResult {
  const VipClaimResult(this.status, this.message);

  final VipClaimStatus status;
  final String message;

  static const empty = VipClaimResult(VipClaimStatus.none, '');
}

class VipBackgroundTask extends ChangeNotifier {
  VipBackgroundTask(this._api);

  final MusicApi _api;

  VoidCallback? onClaimSuccess;

  static const _autoEnabledKey = 'settings.auto_claim_vip_enabled';
  static const _lastRunKeyKey = 'settings.vip_last_run_key';
  static const _lastStatusKey = 'settings.vip_last_status';
  static const _lastMessageKey = 'settings.vip_last_message';
  static const _lastTimeKey = 'settings.vip_last_time';

  static const _displayOwnerKey = 'settings.vip_display_owner';

  bool _loaded = false;
  bool _autoEnabled = true;
  bool _isClaiming = false;
  VipClaimStatus _lastStatus = VipClaimStatus.none;
  String _lastMessage = '';
  DateTime? _lastClaimTime;

  String? _lastRunKey;

  LoginSession? _lastSession;

  LoginSession? _scheduledSession;

  LoginSession? _claimingSession;

  Completer<void>? _claimIdle;

  int _claimEpoch = 0;

  int _claimingEpoch = 0;

  Future<void> _persistChain = Future<void>.value();

  String? _displayOwnerUid;

  bool get autoEnabled => _autoEnabled;
  bool get isClaiming => _isClaiming;

  Future<void> get idle => _claimIdle?.future ?? Future<void>.value();

  VipClaimStatus get lastStatus => _lastStatus;
  String get lastMessage => _lastMessage;
  DateTime? get lastClaimTime => _lastClaimTime;

  Future<void> loadPrefsOnce() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _autoEnabled = prefs.getBool(_autoEnabledKey) ?? true;
    _lastRunKey = prefs.getString(_lastRunKeyKey);
    _lastStatus = VipClaimStatus.values.firstWhere(
      (s) => s.name == prefs.getString(_lastStatusKey),
      orElse: () => VipClaimStatus.none,
    );
    _lastMessage = prefs.getString(_lastMessageKey) ?? '';
    final millis = prefs.getInt(_lastTimeKey);
    if (millis != null) {
      _lastClaimTime = DateTime.fromMillisecondsSinceEpoch(millis);
    }

    _displayOwnerUid ??= prefs.getString(_displayOwnerKey);
    _loaded = true;
    notifyListeners();
  }

  Future<void> setAutoEnabled(bool enabled) async {
    if (_autoEnabled == enabled) return;
    _autoEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoEnabledKey, enabled);
    notifyListeners();
  }

  void schedule(LoginSession? session) {
    _scheduledSession = session;
    if (session == null) {
      _lastSession = null;
    } else if (session.isValid) {
      _lastSession = session;
    }

    unawaited(_syncClaimOwner(session));
    if (!_autoEnabled) return;

    if (_isClaiming) return;
    final runKey = _buildRunKey(session);
    if (runKey == null) return;

    _beginClaim();
    var enteredClaimBody = false;
    unawaited(() async {
      try {
        await loadPrefsOnce();
        if (!_autoEnabled || runKey == _lastRunKey) {
          _endClaim();
          return;
        }
        enteredClaimBody = true;
        await _performClaim(runKey, identity: session);
      } catch (error, stackTrace) {
        debugPrint('[KGGM][vip-task] 自动领取启动失败: $error');
        debugPrintStack(stackTrace: stackTrace);
      } finally {
        if (!enteredClaimBody && _isClaiming) _endClaim();
      }
    }());
  }

  Future<VipClaimResult> claimNow(LoginSession? session) async {
    await loadPrefsOnce();
    if (_isClaiming) return const VipClaimResult(VipClaimStatus.none, '正在领取中');
    final effectiveSession = session ?? _lastSession;
    final runKey = _buildRunKey(effectiveSession);
    if (runKey == null) {
      return const VipClaimResult(VipClaimStatus.failed, '未登录，无法领取');
    }

    _scheduledSession = effectiveSession;

    if (_noteClaimOwner(effectiveSession)) {
      _resetClaimDisplayState();
    }
    _beginClaim();
    try {
      return await _performClaim(runKey, identity: effectiveSession);
    } finally {
      _endClaim();
    }
  }

  void _resetClaimDisplayState() {
    if (_lastStatus == VipClaimStatus.none &&
        _lastMessage.isEmpty &&
        _lastClaimTime == null) {
      return;
    }
    _lastStatus = VipClaimStatus.none;
    _lastMessage = '';
    _lastClaimTime = null;

    _queuePersistState();
    notifyListeners();
  }

  void _queuePersistState() {
    _persistChain = _persistChain.then((_) => _persistState());
  }

  Future<void> _syncClaimOwner(LoginSession? session) async {
    try {
      await loadPrefsOnce();
    } catch (_) {
      return;
    }
    if (_noteClaimOwner(session)) {
      _resetClaimDisplayState();
    }
  }

  bool _noteClaimOwner(LoginSession? session) {
    final uid = session?.userId;
    if (uid == null || uid.isEmpty) return false;
    final changed = _displayOwnerUid != null && _displayOwnerUid != uid;
    _displayOwnerUid = uid;

    unawaited(_persistDisplayOwner(uid));
    return changed;
  }

  Future<void> _persistDisplayOwner(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringIfChanged(_displayOwnerKey, uid);
    } catch (error) {
      debugPrint('[KGGM][vip-task] persist display owner failed: $error');
    }
  }

  void invalidateInflightClaim() {
    _scheduledSession = null;

    _claimEpoch++;
  }

  void _beginClaim() {
    _isClaiming = true;
    _claimIdle = Completer<void>();
    notifyListeners();
  }

  void _endClaim() {
    if (!_isClaiming && _claimIdle == null) return;
    _isClaiming = false;
    final completer = _claimIdle;
    _claimIdle = null;
    if (completer != null && !completer.isCompleted) completer.complete();
    notifyListeners();
  }

  String statusText() {
    if (_lastStatus == VipClaimStatus.none) {
      return '登录后自动领取每日 VIP';
    }
    final time = _lastClaimTime == null ? '' : _formatTime(_lastClaimTime!);
    switch (_lastStatus) {
      case VipClaimStatus.success:
        return '上次领取：$time 成功';
      case VipClaimStatus.alreadyClaimed:
        return '今日已领取 $time';
      case VipClaimStatus.failed:
        return '上次失败：${_lastMessage.isEmpty ? '请稍后重试' : _lastMessage}';
      case VipClaimStatus.none:
        return '登录后自动领取每日 VIP';
    }
  }

  String? _buildRunKey(LoginSession? session) {
    if (session?.isValid != true) return null;

    final identity = [
      session?.userId,
      session?.sessionId,
      session?.token,
    ].firstWhere((s) => s != null && s.isNotEmpty, orElse: () => null);
    if (identity == null || identity.isEmpty) return null;
    final today = DateTime.now().toIso8601String().split('T').first;
    return '$identity@$today';
  }

  Future<VipClaimResult> _performClaim(
    String runKey, {
    required LoginSession? identity,
  }) async {
    _claimingSession = identity;

    _claimingEpoch = _claimEpoch;
    try {
      VipClaimResult result;
      try {
        final history = await _api.vipReceiveHistory();
        if (!_identityUnchanged) return _discardClaim('查询领取记录后');
        if (history.status != 1) {
          result = VipClaimResult(
            VipClaimStatus.failed,
            '查询领取记录失败（${history.errorCode ?? '未知'}）',
          );
        } else {
          final today = DateTime.now().toIso8601String().split('T').first;
          VipReceiveItem? todayRecord;
          for (final item in history.items) {
            if (item.day == today) {
              todayRecord = item;
              break;
            }
          }

          if (todayRecord == null) {
            final daily = await _api.dailyVip();
            if (!_identityUnchanged) return _discardClaim('领取每日 VIP 后');
            if (daily.status != 1) {
              result = VipClaimResult(
                VipClaimStatus.failed,
                '领取失败（${daily.errorCode ?? '未知'}）',
              );
            } else {
              await Future<void>.delayed(const Duration(seconds: 1));
              if (!_identityUnchanged) return _discardClaim('领取每日 VIP 后');
              final upgraded = await _upgradeVipReward();
              if (!_identityUnchanged) return _discardClaim('升级概念版 VIP 后');
              result = upgraded
                  ? const VipClaimResult(
                      VipClaimStatus.success,
                      '今日已领取并升级为概念版 VIP',
                    )
                  : const VipClaimResult(
                      VipClaimStatus.success,
                      '今日 VIP 已领取，升级未成功',
                    );
            }
          } else if (todayRecord.vipType == 'tvip') {
            final upgraded = await _upgradeVipReward();
            if (!_identityUnchanged) return _discardClaim('升级概念版 VIP 后');
            result = upgraded
                ? const VipClaimResult(VipClaimStatus.success, '已升级为概念版 VIP')
                : const VipClaimResult(
                    VipClaimStatus.alreadyClaimed,
                    '今日概念版 VIP 已领取',
                  );
          } else {
            result = const VipClaimResult(
              VipClaimStatus.alreadyClaimed,
              '今日 VIP 已领取',
            );
          }
        }
      } catch (error, stackTrace) {
        result = VipClaimResult(VipClaimStatus.failed, '领取异常：$error');
        debugPrint('[KGGM][vip-task] claim failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }

      if (!_identityUnchanged) return _discardClaim('写回结果前');

      _lastStatus = result.status;
      _lastMessage = result.message;
      _lastClaimTime = DateTime.now();

      if (result.status == VipClaimStatus.success ||
          result.status == VipClaimStatus.alreadyClaimed) {
        _lastRunKey = runKey;
      }

      _queuePersistState();
      await _persistChain;

      if (result.status == VipClaimStatus.success && _identityUnchanged) {
        onClaimSuccess?.call();
      }
      notifyListeners();
      return result;
    } finally {
      _claimingSession = null;

      _endClaim();
    }
  }

  bool get _identityUnchanged {
    if (_claimingEpoch != _claimEpoch) return false;
    final claiming = _claimingSession;
    if (claiming == null) return true;
    final scheduled = _scheduledSession;
    return claiming.userId == scheduled?.userId &&
        claiming.token == scheduled?.token;
  }

  VipClaimResult _discardClaim(String stage) {
    debugPrint('[KGGM][vip-task] 领取期间身份已切换，丢弃本次结果（$stage）');
    return VipClaimResult.empty;
  }

  Future<bool> _upgradeVipReward() async {
    final result = await _api.upgradeVipReward();
    return result.status == 1;
  }

  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastStatusKey, _lastStatus.name);
      await prefs.setString(_lastMessageKey, _lastMessage);

      final time = _lastClaimTime;
      if (time == null) {
        await prefs.removeIfExists(_lastTimeKey);
      } else {
        await prefs.setInt(_lastTimeKey, time.millisecondsSinceEpoch);
      }
      if (_lastRunKey != null) {
        await prefs.setString(_lastRunKeyKey, _lastRunKey!);
      }
    } catch (error) {
      debugPrint('[KGGM][vip-task] persist state failed: $error');
    }
  }

  String _formatTime(DateTime t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${t.month}-${t.day} $hh:$mm';
  }
}
