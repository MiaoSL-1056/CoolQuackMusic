import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../adapter/audio_source_adapter.dart';
import '../models.dart';

/// 花濑音乐（music.api.hoilai.cn）内置源。
///
/// 纯 Dart 实现，不依赖脚本引擎：
/// - 搜索：`GET /search?keywords=`
/// - 播放：`GET /song/url?hash=`
///
/// 该服务的播放接口对部分出口 IP 会返回「本次请求需要验证」
/// （errcode 20028，酷狗风控），此时给出明确提示。
class HoilaiSource implements AudioSourceAdapter {
  HoilaiSource({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  static const base = 'https://music.api.hoilai.cn';

  static const _ua =
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/122.0 Mobile Safari/537.36';

  SourceHealth _health = SourceHealth.unknown;

  /// 花濑音乐的访问凭证：登录后由 `/login/qr/check` 与 `/login/token` 给出。
  /// 取播放地址必须带这两个头，否则返回「本次请求需要验证」。
  static String token = '';
  static String t1 = '';
  static String sessionId = '';

  static const _tokenKey = 'hoilai_token';
  static const _t1Key = 'hoilai_t1';
  static const _sessionKey = 'hoilai_session';

  static Future<void> loadAuth() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // 优先用花濑自己的登录态；没有则复用 KGGM 已登录的酷狗凭证
      // （两者都是酷狗 token / t1），用户无需再扫码。
      token = prefs.getString(_tokenKey) ??
          prefs.getString('shiyin_token') ??
          '';
      t1 = prefs.getString(_t1Key) ?? prefs.getString('shiyin_t1') ?? '';
      sessionId = prefs.getString(_sessionKey) ??
          prefs.getString('shiyin_session_id') ??
          '';
    } catch (_) {}
  }

  static Future<void> saveAuth({
    String? newToken,
    String? newT1,
    String? newSession,
  }) async {
    if (newToken != null) token = newToken;
    if (newT1 != null) t1 = newT1;
    if (newSession != null) sessionId = newSession;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, token);
      await prefs.setString(_t1Key, t1);
      await prefs.setString(_sessionKey, sessionId);
    } catch (_) {}
  }

  static bool get isLoggedIn => token.isNotEmpty;

  @override
  String get sourceId => 'hoilai';

  @override
  String get displayName => '花濑音乐';

  @override
  SourceHealth get health => _health;

  @override
  SourceCapabilities get capabilities => const SourceCapabilities(
    search: true,
    mediaUrl: true,
    lyric: false,
    recommend: false,
  );

  Future<dynamic> _getJson(String path) async {
    final req = await _client
        .getUrl(Uri.parse('$base$path'))
        .timeout(const Duration(seconds: 6));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Accept', 'application/json');
    if (token.isNotEmpty) req.headers.set('X-Kg-Session-Id', token);
    if (t1.isNotEmpty) req.headers.set('t1', t1);
    if (sessionId.isNotEmpty) {
      req.headers.set('X-Kg-Session-Id', sessionId);
    }
    final resp = await req.close().timeout(const Duration(seconds: 8));
    final sid = resp.headers.value('x-kg-session-id');
    if (sid != null && sid.isNotEmpty) sessionId = sid;
    final body = await resp.transform(utf8.decoder).join();
    return jsonDecode(body);
  }

  @override
  Future<void> initialize() async {
    _health = SourceHealth.initializing;
    try {
      final data = await _getJson('/search?keywords=test');
      _health = data is List ? SourceHealth.ready : SourceHealth.failed;
    } catch (_) {
      _health = SourceHealth.failed;
    }
  }

  /// 搜索返回的 `FileName` 形如「歌手 - 歌名」，优先用 `OriSongName`。
  static String _songName(Map e) {
    final ori = (e['OriSongName'] ?? '').toString().trim();
    if (ori.isNotEmpty) return ori;
    final full = (e['FileName'] ?? '').toString().trim();
    final i = full.indexOf(' - ');
    return i > 0 ? full.substring(i + 3).trim() : full;
  }

  @override
  Future<List<SongResult>> search(String keyword, {int page = 1}) async {
    final data = await _getJson(
      '/search?keywords=${Uri.encodeQueryComponent(keyword)}',
    );
    if (data is! List) return const [];
    return data.whereType<Map>().map((e) {
      return SongResult(
        id: (e['FileHash'] ?? '').toString(),
        name: _songName(e),
        artist: (e['SingerName'] ?? '').toString(),
        album: (e['AlbumName'] ?? '').toString(),
        sourceId: sourceId,
        coverUrl: (e['Image'] ?? e['AlbumImage'] ?? '')
            .toString()
            .replaceFirst('http://', 'https://'),
        duration: _duration(e['Duration']),
        raw: e,
      );
    }).where((s) => s.id.isNotEmpty).toList();
  }

  static Duration? _duration(Object? raw) {
    final seconds = int.tryParse('${raw ?? ''}');
    return seconds == null || seconds <= 0
        ? null
        : Duration(seconds: seconds);
  }

  @override
  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality}) async {
    final data = await _getJson(
      '/song/url?hash=${Uri.encodeComponent(song.id)}',
    );
    if (data is! Map) throw SourceException(sourceId, '返回格式异常');
    final url = (data['url'] ?? '').toString();
    if (url.isEmpty || url == 'null') {
      final code = data['errcode'];
      final msg = (data['error'] ?? '').toString();
      if (code == 20028 || msg.contains('验证')) {
        throw SourceException(sourceId, '该源需要验证，请稍后重试或更换网络');
      }
      throw SourceException(sourceId, '未返回播放地址');
    }
    return MediaUrl(url: url, userAgent: _ua);
  }

  @override
  Future<String?> lyric(SongResult song) async => null;

  /// 申请二维码（返回 `qrcode` key 与 `qrcode_img` data URI）。
  Future<Map<String, dynamic>> requestQr() async {
    final data = await _getJson('/login/qr/key');
    if (data is Map<String, dynamic>) return data;
    throw SourceException(sourceId, '二维码获取失败');
  }

  /// 轮询扫码状态。返回 `status` / `token` / `nickname` 等。
  Future<Map<String, dynamic>> checkQr(String key) async {
    final data = await _getJson(
      '/login/qr/check?key=${Uri.encodeComponent(key)}',
    );
    if (data is Map<String, dynamic>) return data;
    throw SourceException(sourceId, '扫码状态查询失败');
  }

  /// 扫码成功后调用：刷新拿到 `t1`（部分接口需要）。
  Future<Map<String, dynamic>> refreshToken() async {
    final req = await _client
        .postUrl(Uri.parse('$base/login/token'))
        .timeout(const Duration(seconds: 6));
    req.headers
      ..set('User-Agent', _ua)
      ..set('Accept', 'application/json');
    if (token.isNotEmpty) req.headers.set('X-Kg-Session-Id', token);
    final resp = await req.close().timeout(const Duration(seconds: 8));
    final body = await resp.transform(utf8.decoder).join();
    final data = jsonDecode(body);
    if (data is Map) {
      final t = data['t1']?.toString() ?? '';
      final tk = data['token']?.toString() ?? '';
      if (t.isNotEmpty || tk.isNotEmpty) {
        await saveAuth(newT1: t, newToken: tk.isEmpty ? null : tk);
      }
      return data.cast<String, dynamic>();
    }
    return const {};
  }

  @override
  Future<void> dispose() async {
    _client.close(force: true);
    _health = SourceHealth.unknown;
  }
}
