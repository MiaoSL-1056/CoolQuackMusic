import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/core/api_client_interface.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/cache_service.dart';
import 'package:coolquack_music/services/music_api.dart';

class _FakeAccountsClient implements ApiClientInterface {
  @override
  String? token;
  @override
  String? t1;
  @override
  String? sessionId;

  bool offline = false;

  bool logoutThrows = false;

  final Set<String> expiredAccounts = {};

  Completer<void>? detailGate;

  Completer<void>? vipGate;

  Completer<void>? vipStarted;

  Completer<void>? addGate;

  final List<String> detailTokens = [];

  final List<Map<String, dynamic>> phoneLoginResponses = [];

  String? get _accountOf {
    final current = token;
    if (current == null) return null;
    if (current.contains('1002')) return '1002';
    if (current.contains('1001')) return '1001';
    return null;
  }

  String _nicknameOf(String uid) => uid == '1002' ? '乙' : '甲';

  final List<String> getPaths = [];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, Object?> query = const {},
  ]) async {
    if (offline) throw Exception('network down');
    getPaths.add(path);
    switch (path) {
      case '/user/detail':
        final uid = _accountOf ?? '1001';
        detailTokens.add(token ?? '');
        final gate = detailGate;
        if (gate != null) await gate.future;
        return <String, dynamic>{'userid': uid, 'nickname': _nicknameOf(uid)};
      case '/user/vip/detail':
        return <String, dynamic>{'status': 1};
      case '/user/playlist':
        return <String, dynamic>{
          'userid': _accountOf ?? '1001',
          'info': <Map<String, dynamic>>[],
        };
      case '/playlist/track/all':
        return <String, dynamic>{'songs': <Map<String, dynamic>>[]};
      case '/youth/month/vip/record':
        final started = vipStarted;
        if (started != null && !started.isCompleted) started.complete();
        final vip = vipGate;
        if (vip != null) await vip.future;

        final today = DateTime.now().toIso8601String().split('T').first;
        return <String, dynamic>{
          'status': 1,
          'list': [
            <String, dynamic>{'day': today, 'vip_type': 'tvip'},
          ],
        };
      default:
        return <String, dynamic>{'status': 1};
    }
  }

  Completer<void>? tokenGate;

  @override
  Future<dynamic> post(
    String path, {
    Map<String, Object?> query = const {},
    Map<String, Object?>? body,
  }) async {
    if (offline) throw Exception('network down');
    switch (path) {
      case '/login/token':
        final account = _accountOf;
        final tokenWait = tokenGate;
        if (tokenWait != null) await tokenWait.future;
        if (account == null || expiredAccounts.contains(account)) {
          return <String, dynamic>{'status': 0, 'error_code': 20010};
        }
        return <String, dynamic>{
          'status': 1,
          'userid': int.parse(account),
          'token': 'token-$account-refreshed',
          't1': 't1-$account-refreshed',
        };
      case '/login/cellphone':
        if (phoneLoginResponses.isEmpty) {
          return <String, dynamic>{'status': 0};
        }
        return phoneLoginResponses.removeAt(0);
      case '/login/logout':
        if (logoutThrows) throw Exception('logout boom');
        return <String, dynamic>{'status': 1};
      case '/playlist/tracks/add':
        final owner = _accountOf;
        final gate = addGate;
        if (gate != null) await gate.future;
        return <String, dynamic>{
          'status': 1,
          'info': [
            <String, dynamic>{'fileid': 900 + (owner == '1002' ? 1 : 0)},
          ],
        };
      default:
        return <String, dynamic>{'status': 1};
    }
  }

  @override
  void close() {}
}

const _tokenKey = 'coolquack_token';
const _t1Key = 'coolquack_t1';
const _sessionIdKey = 'coolquack_session_id';
const _userIdKey = 'coolquack_user_id';
const _savedAccountsKey = 'coolquack_saved_accounts';

Map<String, Object?> _accountJson(
  String uid, {
  String? nickname,
  String? token,
  String? t1,
  String? sessionId,
  int lastUsedAt = 0,
}) {
  return <String, Object?>{
    'userId': uid,
    'nickname': nickname,
    'avatarUrl': null,
    'token': token ?? 'token-$uid',
    't1': t1 ?? 't1-$uid',
    'sessionId': sessionId ?? 'sid-$uid',
    'lastUsedAt': lastUsedAt,
  };
}

Map<String, Object> _activeSession(String uid) {
  return <String, Object>{
    _tokenKey: 'token-$uid',
    _t1Key: 't1-$uid',
    _sessionIdKey: 'sid-$uid',
    _userIdKey: uid,
  };
}

String _cacheEntry(Map<String, Object?> payload) {
  return jsonEncode(<String, Object?>{
    'savedAt': DateTime.now().millisecondsSinceEpoch,
    'payload': payload,
  });
}

AuthController _buildAuth(_FakeAccountsClient client) {
  final auth = AuthController(MusicApi(client), CacheService());
  addTearDown(auth.dispose);
  return auth;
}

Map<String, Object> _basePrefs() => <String, Object>{
  'settings.auto_claim_vip_enabled': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('restore() 后旧单账号用户进入保存列表（昵称由 refreshProfile 补全）', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);

    await auth.restore();

    expect(auth.isLoggedIn, isTrue);
    expect(auth.savedAccounts.length, 1, reason: '存量单账号升级即入列');
    expect(auth.savedAccounts.first.userId, '1001');
    expect(auth.savedAccounts.first.nickname, '甲', reason: '真实资料应回填条目');

    final prefs = await SharedPreferences.getInstance();
    final persisted =
        jsonDecode(prefs.getString(_savedAccountsKey)!) as List<dynamic>;
    expect(persisted.length, 1, reason: '列表要落盘，重启后才有一键切换');
  });

  test('连续登录两个账号：列表两条、按最后使用时间降序、按 userId 去重', () async {
    SharedPreferences.setMockInitialValues(_basePrefs());
    final client = _FakeAccountsClient()
      ..phoneLoginResponses.addAll([
        <String, dynamic>{
          'status': 1,
          'userid': 1001,
          'token': 'token-1001',
          't1': 't1-1001',
        },
        <String, dynamic>{
          'status': 1,
          'userid': 1002,
          'token': 'token-1002',
          't1': 't1-1002',
        },

        <String, dynamic>{
          'status': 1,
          'userid': 1001,
          'token': 'token-1001',
          't1': 't1-1001',
        },
      ]);
    final auth = _buildAuth(client);

    await auth.login('13800138000', '111111');
    expect(auth.savedAccounts.map((a) => a.userId), ['1001']);

    await auth.login('13800138000', '222222');
    expect(auth.savedAccounts.map((a) => a.userId), ['1002', '1001']);

    await auth.login('13800138000', '333333');
    expect(auth.savedAccounts.map((a) => a.userId), [
      '1001',
      '1002',
    ], reason: '同一毫秒内重复登录也必须把刚用的账号顶到最前');
    expect(auth.savedAccounts.length, 2, reason: 'userId 去重，不能出现两条 1001');
    expect(
      auth.savedAccounts.first.lastUsedAt,
      greaterThan(auth.savedAccounts.last.lastUsedAt),
      reason: '排序键必须严格递减（否则列表顺序不确定）',
    );
  });

  test('switchAccount 成功：会话/活动键改写、profile 先清空再由刷新填充', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);
    await auth.restore();
    expect(auth.profile?.nickname, '甲');

    var sawClearedProfile = false;
    auth.addListener(() {
      if (auth.session?.userId == '1002' && auth.profile == null) {
        sawClearedProfile = true;
      }
    });

    final ok = await auth.switchAccount('1002');

    expect(ok, isTrue);
    expect(auth.session?.userId, '1002');
    expect(auth.session?.token, 'token-1002-refreshed');
    expect(auth.profile?.nickname, '乙', reason: '资料必须由目标账号的刷新填充');
    expect(sawClearedProfile, isTrue, reason: '切号必须先清空旧账号 profile');
    expect(auth.savedAccounts.first.userId, '1002', reason: '刚切换的账号置顶');
    expect(auth.savedAccounts.first.nickname, '乙', reason: '刷新后回填真实昵称');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_tokenKey), 'token-1002-refreshed');
    expect(prefs.getString(_t1Key), 't1-1002-refreshed');
    expect(prefs.getString(_userIdKey), '1002');
    expect(prefs.getString(_sessionIdKey), 'sid-1002');
  });

  test('switchAccount 目标 token 已失效：返回 false、给出提示并回滚会话', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient()..expiredAccounts.add('1002');
    final auth = _buildAuth(client);
    await auth.restore();
    expect(auth.session?.userId, '1001');

    final prefs = await SharedPreferences.getInstance();
    final tokenBefore = prefs.getString(_tokenKey);
    final t1Before = prefs.getString(_t1Key);
    final sessionIdBefore = prefs.getString(_sessionIdKey);
    final clientTokenBefore = client.token;

    final ok = await auth.switchAccount('1002');

    expect(ok, isFalse, reason: '登录态失效不能报「切换成功」再看空歌单');
    expect(auth.errorMessage, isNotNull);
    expect(auth.errorMessage, contains('登录态已失效'));
    expect(auth.session?.userId, '1001', reason: '必须回滚到原账号');
    expect(auth.profile?.nickname, '甲');

    expect(prefs.getString(_tokenKey), tokenBefore);
    expect(prefs.getString(_t1Key), t1Before);
    expect(prefs.getString(_sessionIdKey), sessionIdBefore);
    expect(prefs.getString(_userIdKey), '1001');
    expect(client.token, clientTokenBefore, reason: '客户端会话也要回滚');
  });

  test('switchAccount 期间并发 refreshProfile（旧账号）不会污染新账号', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);
    await auth.restore();

    client.detailGate = Completer<void>();
    final staleRefresh = auth.refreshProfile(silent: true);
    await pumpEventQueue();
    expect(
      client.detailTokens.any((t) => t.contains('1001')),
      isTrue,
      reason: '旧账号请求已发出',
    );

    final switching = auth.switchAccount('1002');
    await pumpEventQueue();

    final gate = client.detailGate;
    client.detailGate = null;
    gate!.complete();
    await staleRefresh;

    expect(await switching, isTrue);
    expect(auth.session?.userId, '1002');
    expect(auth.profile?.nickname, '乙', reason: '旧账号响应不得覆盖新账号资料');
    expect(
      auth.savedAccounts.firstWhere((a) => a.userId == '1002').nickname,
      '乙',
      reason: '旧账号响应不得写进新账号的保存条目',
    );

    final prefs = await SharedPreferences.getInstance();
    final cached =
        jsonDecode(prefs.getString('cache_user_1002')!) as Map<String, dynamic>;
    expect(
      (cached['payload'] as Map<String, dynamic>)['nickname'],
      '乙',
      reason: '新账号的资料缓存不能被旧账号响应写入',
    );
  });

  test('离线切号：refreshToken 失败仍可按分键缓存装载歌单与红心', () async {
    final likedPlaylist = <String, Object?>{
      'id': 'liked-1002',
      'title': '我喜欢',
      'isDefault': 2,
      'listId': '77',
    };
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),

      'coolquack_liked_hashes_1002': jsonEncode(['h-offline']),
      'coolquack_liked_fileids_1002': jsonEncode({'h-offline': 55}),
      'cache_user_playlists_1002': _cacheEntry({
        'playlists': [likedPlaylist],
      }),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);
    await auth.restore();
    expect(auth.session?.userId, '1001');

    client.offline = true;
    final ok = await auth.switchAccount('1002');

    expect(ok, isTrue, reason: '网络异常不等于登录态失效，离线切号必须可用');
    expect(auth.session?.userId, '1002');
    expect(auth.playlists.map((p) => p.id), [
      'liked-1002',
    ], reason: '歌单应来自目标账号的分键缓存');
    expect(
      auth.isLiked(
        const Song(id: '55', title: '离线喜欢', artist: '歌手', hash: 'h-offline'),
      ),
      isTrue,
      reason: '红心应来自目标账号的分键缓存（不是空集）',
    );
  });

  test('removeAccount 非当前账号：条目消失且该账号分键数据被清', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
      'coolquack_liked_hashes_1002': jsonEncode(['h-1002']),
      'coolquack_liked_fileids_1002': jsonEncode({'h-1002': 66}),
      'coolquack_cached_playlists_1002': jsonEncode(<Object?>[]),
      'coolquack_playlist_empty_count_1002': 1,
      'cache_user_1002': _cacheEntry({'nickname': '乙'}),
      'cache_user_playlists_1002': _cacheEntry({'playlists': <Object?>[]}),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);
    await auth.restore();

    await auth.removeAccount('1002');

    expect(auth.savedAccounts.map((a) => a.userId), ['1001']);
    expect(auth.session?.userId, '1001', reason: '非当前账号移除不得影响活动会话');

    final prefs = await SharedPreferences.getInstance();
    for (final key in [
      'coolquack_liked_hashes_1002',
      'coolquack_liked_fileids_1002',
      'coolquack_cached_playlists_1002',
      'coolquack_playlist_empty_count_1002',
      'cache_user_1002',
      'cache_user_playlists_1002',
    ]) {
      expect(prefs.containsKey(key), isFalse, reason: '$key 应被清理');
    }
    final persisted =
        jsonDecode(prefs.getString(_savedAccountsKey)!) as List<dynamic>;
    expect(persisted.length, 1, reason: '移除后要立即持久化');
  });

  test('logout：服务端登出失败也不抛异常，当前账号出列且本地清理完成', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
      'coolquack_liked_hashes_1001': jsonEncode(['h-1001']),
      'coolquack_liked_hashes_1002': jsonEncode(['h-1002']),
    });
    final client = _FakeAccountsClient()..logoutThrows = true;
    final auth = _buildAuth(client);
    await auth.restore();

    await auth.logout();

    expect(auth.isLoggedIn, isFalse, reason: '半登出不可接受');
    expect(auth.session, isNull);
    expect(auth.errorMessage, isNull, reason: '服务端登出失败不应报成登录错误');
    expect(auth.savedAccounts.map((a) => a.userId), ['1002']);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_tokenKey), isNull);
    expect(prefs.getString(_t1Key), isNull);
    expect(prefs.getString(_sessionIdKey), isNull);
    expect(prefs.getString(_userIdKey), isNull);
    expect(prefs.containsKey('coolquack_liked_hashes_1001'), isFalse);
    expect(
      prefs.containsKey('coolquack_liked_hashes_1002'),
      isTrue,
      reason: '其他已保存账号的离线数据必须保留',
    );
  });

  test('旧全局红心键：活动 userId 与会话一致时迁移到分键并删除旧键', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
      ]),
      'coolquack_liked_hashes': jsonEncode(['h-legacy']),
      'coolquack_liked_fileids': jsonEncode({'h-legacy': 42}),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);

    await auth.restore();

    expect(
      auth.isLiked(
        const Song(id: '42', title: '老收藏', artist: '歌手', hash: 'h-legacy'),
      ),
      isTrue,
      reason: '能认定归属时必须迁移旧红心',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('coolquack_liked_hashes_1001'), contains('h-legacy'));
    expect(prefs.getString('coolquack_liked_fileids_1001'), contains('42'));
    expect(prefs.containsKey('coolquack_liked_hashes'), isFalse, reason: '迁移后删旧键');
    expect(prefs.containsKey('coolquack_liked_fileids'), isFalse);
  });

  test('旧全局红心键：无法认定归属（活动 userId 缺失）时不迁移', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),

      _tokenKey: 'token-1001',
      _t1Key: 't1-1001',
      _sessionIdKey: 'sid-1001',
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
      ]),
      'coolquack_liked_hashes': jsonEncode(['h-legacy']),
      'coolquack_liked_fileids': jsonEncode({'h-legacy': 42}),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);

    await auth.restore();

    expect(auth.session?.userId, '1001', reason: '/login/token 给出了真实身份');
    expect(
      auth.isLiked(
        const Song(id: '42', title: '老收藏', artist: '歌手', hash: 'h-legacy'),
      ),
      isFalse,
      reason: '无法认定归属时不能把旧红心塞给该账号',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('coolquack_liked_hashes_1001'), isFalse);
    expect(prefs.containsKey('coolquack_liked_hashes'), isTrue, reason: '旧键保持不动');
  });

  test('每日 VIP 领取在途时切号：切号等领取结束才改写会话', () async {
    SharedPreferences.setMockInitialValues({
      'settings.auto_claim_vip_enabled': true,
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient()
      ..vipGate = Completer<void>()
      ..vipStarted = Completer<void>();
    final auth = _buildAuth(client);

    await auth.restore();

    await client.vipStarted!.future;
    expect(auth.vipClaim.isClaiming, isTrue);

    final switching = auth.switchAccount('1002');
    await pumpEventQueue(times: 40);

    expect(auth.isLoading, isTrue, reason: '切号已经开始，正在等领取结束');
    expect(auth.session?.userId, '1001', reason: '领取在途时不得先改写会话（否则请求会落到新账号）');
    expect(client.token, isNot(contains('1002')), reason: '客户端会话同样必须等领取结束才改写');

    client.vipGate!.complete();
    client.vipGate = null;
    expect(await switching, isTrue);
    expect(auth.session?.userId, '1002');
    expect(client.token, 'token-1002-refreshed');
  });

  testWidgets('VIP 领取超时未结束：切号照常落地，旧领取丢弃并补排新账号的领取', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings.auto_claim_vip_enabled': true,
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient()
      ..vipGate = Completer<void>()
      ..vipStarted = Completer<void>();
    final auth = _buildAuth(client);

    await auth.restore();
    await client.vipStarted!.future;
    expect(auth.vipClaim.isClaiming, isTrue);

    final switching = auth.switchAccount('1002');
    await tester.pump();

    await tester.pump(const Duration(seconds: 13));
    expect(await switching, isTrue, reason: '超时也要继续切号');
    expect(auth.session?.userId, '1002');

    client.vipGate!.complete();
    client.vipGate = null;
    for (var i = 0; i < 6; i++) {
      await tester.pump();
    }

    expect(
      client.getPaths.where((p) => p == '/youth/month/vip/record').length,
      2,
      reason: '超时后要为新账号补排一次领取',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('settings.vip_last_run_key'),
      startsWith('1002@'),
      reason: '去重 key 只能是新账号的（旧账号那次结果必须丢弃）',
    );
  });

  test('已登录 A 时登录 B：A 的 sessionId 不会被带进 B 的会话', () async {
    SharedPreferences.setMockInitialValues(_basePrefs());
    final client = _FakeAccountsClient()
      ..phoneLoginResponses.addAll([
        <String, dynamic>{
          'status': 1,
          'userid': 1001,
          'token': 'token-1001',
          't1': 't1-1001',
        },
        <String, dynamic>{
          'status': 1,
          'userid': 1002,
          'token': 'token-1002',
          't1': 't1-1002',
        },
      ]);
    final auth = _buildAuth(client);

    await auth.login('13800138000', '111111');
    expect(auth.session?.userId, '1001');

    client.sessionId = 'sid-1001';

    await auth.login('13800138000', '222222');

    expect(auth.session?.userId, '1002');
    expect(auth.session?.sessionId, isNull, reason: 'B 的会话不能继承 A 的 sessionId');
    expect(
      client.sessionId,
      isNull,
      reason: '发登录请求前必须清掉客户端上属于 A 的 session key',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_sessionIdKey) ?? '', isNot('sid-1001'));
    expect(
      auth.savedAccounts.firstWhere((a) => a.userId == '1002').sessionId,
      isNull,
      reason: 'B 的保存条目同样不得写入 A 的 sessionId',
    );
  });

  test('收藏请求在途时切号：旧账号的点赞结果不写进新账号', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);
    await auth.restore();

    auth.playlists = const [
      PlaylistSummary(
        id: 'liked-1001',
        title: '我喜欢',
        isDefault: 2,
        listId: '77',
      ),
    ];

    const song = Song(
      id: '55',
      title: '在途收藏',
      artist: '歌手',
      hash: 'h-inflight',
    );
    client.addGate = Completer<void>();
    final like = auth.toggleLike(song);
    await pumpEventQueue();
    expect(auth.isLiked(song), isTrue, reason: '乐观更新先落地');

    final switching = auth.switchAccount('1002');
    await pumpEventQueue();
    client.addGate!.complete();
    client.addGate = null;
    await like.catchError((Object _) {});
    expect(await switching, isTrue);

    expect(auth.isLiked(song), isFalse, reason: '切号后内存是目标账号的集合，旧账号在途的乐观项不得残留');
    final prefs = await SharedPreferences.getInstance();
    final newAccountKey = prefs.getString('coolquack_liked_hashes_1002');
    expect(
      newAccountKey == null || !newAccountKey.contains('h-inflight'),
      isTrue,
      reason: '目标账号的分键缓存不得写入旧账号的在途收藏',
    );
  });

  test('切号成功后单槽首页缓存被清（首页未挂载也生效）', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      'cache_home': jsonEncode({
        'savedAt': 1,
        'payload': {'ownerUid': '1001'},
      }),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);
    await auth.restore();
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('cache_home'),
      isNotNull,
      reason: 'restore 没换人，缓存应保留',
    );

    expect(await auth.switchAccount('1002'), isTrue);

    expect(prefs.getString('cache_home'), isNull, reason: '切号提交点必须删掉单槽首页缓存');
  });

  test('restore 卡在 /login/token 时用户退出登录：会话不得被写回来', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1001', nickname: '甲', lastUsedAt: 100),
      ]),
    });
    final client = _FakeAccountsClient()..tokenGate = Completer<void>();
    final auth = _buildAuth(client);

    final restoring = auth.restore();
    await pumpEventQueue();
    expect(auth.isRestoring, isTrue, reason: 'restore 还卡在刷新令牌');

    final loggingOut = auth.logout();
    await pumpEventQueue();

    final gate = client.tokenGate!;
    client.tokenGate = null;
    gate.complete();
    await restoring;
    await loggingOut;

    expect(auth.isLoggedIn, isFalse, reason: '退出登录不得被 restore 的迟到响应撤销');
    expect(auth.session, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_userIdKey), isNull, reason: '活动键必须保持清空');
    expect(prefs.getString(_tokenKey), isNull);
  });

  test('移除当前账号只差最后一步就被杀：restore 不得让该账号复活', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),

      _savedAccountsKey: jsonEncode([
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),

      'coolquack_pending_account_removal': '1001',
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);

    await auth.restore();

    expect(auth.isLoggedIn, isFalse, reason: '已移除的账号不得复活');
    expect(
      auth.savedAccounts.any((account) => account.userId == '1001'),
      isFalse,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_userIdKey), isNull);
    expect(
      prefs.getString('coolquack_pending_account_removal'),
      isNull,
      reason: '标记用完即删，否则下次 restore 会重复清一遍',
    );
  });

  test('活动会话不在保存列表里但没有移除标记：不误判为已移除', () async {
    SharedPreferences.setMockInitialValues({
      ..._basePrefs(),
      ..._activeSession('1001'),
      _savedAccountsKey: jsonEncode([
        _accountJson('1002', nickname: '乙', lastUsedAt: 200),
      ]),
    });
    final client = _FakeAccountsClient();
    final auth = _buildAuth(client);

    await auth.restore();

    expect(auth.isLoggedIn, isTrue, reason: '没有移除标记就必须照常恢复会话');
    expect(auth.session?.userId, '1001');
  });
}
