import 'model_parsing.dart';
import 'user_vip.dart';

class SavedAccount {
  const SavedAccount({
    required this.userId,
    this.nickname,
    this.avatarUrl,
    this.token,
    this.t1,
    this.sessionId,
    required this.lastUsedAt,
  });

  final String userId;
  final String? nickname;
  final String? avatarUrl;
  final String? token;
  final String? t1;
  final String? sessionId;
  final int lastUsedAt;

  bool get isValid => userId.isNotEmpty;

  String get displayName {
    final name = nickname?.trim();
    return (name != null && name.isNotEmpty) ? name : '账号 $userId';
  }

  LoginSession toLoginSession() => LoginSession(
    userId: userId,
    token: token,
    t1: t1,
    sessionId: sessionId,
    nickname: nickname,
    avatarUrl: avatarUrl,
  );

  factory SavedAccount.fromLoginSession(
    LoginSession session, {
    int? lastUsedAt,
  }) {
    return SavedAccount(
      userId: session.userId?.trim() ?? '',
      nickname: session.nickname,
      avatarUrl: session.avatarUrl,
      token: session.token,
      t1: session.t1,
      sessionId: session.sessionId,
      lastUsedAt: lastUsedAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'nickname': nickname,
    'avatarUrl': avatarUrl,
    'token': token,
    't1': t1,
    'sessionId': sessionId,
    'lastUsedAt': lastUsedAt,
  };

  factory SavedAccount.fromJson(Map<String, dynamic> json) {
    return SavedAccount(
      userId: asString(json['userId'] ?? json['userid']) ?? '',
      nickname: asString(json['nickname']),
      avatarUrl: asString(json['avatarUrl']),
      token: asString(json['token']),
      t1: asString(json['t1']),
      sessionId: asString(json['sessionId']),
      lastUsedAt: asInt(json['lastUsedAt']) ?? 0,
    );
  }
}
