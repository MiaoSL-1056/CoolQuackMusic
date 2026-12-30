enum StartupPlaySource {
  lastSession('last_session', '上次播放', '接着上次退出时的歌曲继续'),
  dailyRecommend('daily_recommend', '每日推荐', '每天根据听歌口味更新'),
  liked('liked', '我喜欢的音乐', '红心歌单'),
  playlist('playlist', '指定歌单', '自建或收藏的歌单'),
  rank('rank', '指定排行榜', '如 TOP500、飙升榜'),
  personalFm('personal_fm', '猜你喜欢', '红心 Radio 私人 FM');

  const StartupPlaySource(this.storageValue, this.label, this.description);

  final String storageValue;
  final String label;
  final String description;

  bool get needsLogin =>
      this == liked || this == playlist || this == personalFm;

  bool get needsTarget => this == playlist || this == rank;

  static StartupPlaySource fromStorageValue(String? raw) {
    for (final value in values) {
      if (value.storageValue == raw) return value;
    }
    return StartupPlaySource.lastSession;
  }
}

class StartupPlaySelection {
  const StartupPlaySelection({
    this.source = StartupPlaySource.lastSession,
    this.targetId,
    this.targetName,
  });

  final StartupPlaySource source;

  final String? targetId;

  final String? targetName;

  bool get needsTarget => source.needsTarget;

  String get summary {
    switch (source) {
      case StartupPlaySource.lastSession:
        return '上次播放的歌曲';
      case StartupPlaySource.dailyRecommend:
        return '每日推荐';
      case StartupPlaySource.liked:
        return '我喜欢的音乐';
      case StartupPlaySource.playlist:
        return targetName == null ? '指定歌单' : '歌单  $targetName';
      case StartupPlaySource.rank:
        return targetName == null ? '指定排行榜' : '排行榜  $targetName';
      case StartupPlaySource.personalFm:
        return '猜你喜欢';
    }
  }

  StartupPlaySelection copyWith({
    StartupPlaySource? source,
    String? targetId,
    String? targetName,
  }) {
    return StartupPlaySelection(
      source: source ?? this.source,
      targetId: targetId ?? this.targetId,
      targetName: targetName ?? this.targetName,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'source': source.storageValue,
      if (needsTarget) 'targetId': targetId,
      if (needsTarget) 'targetName': targetName,
    };
  }

  factory StartupPlaySelection.fromJson(Map<String, dynamic> json) {
    final rawSource = json['source'];
    final source = StartupPlaySource.fromStorageValue(
      rawSource is String ? rawSource : null,
    );
    if (!source.needsTarget) {
      return StartupPlaySelection(source: source);
    }
    final id = json['targetId'];
    if (id is! String || id.isEmpty) {
      return const StartupPlaySelection();
    }
    final name = json['targetName'];
    return StartupPlaySelection(
      source: source,
      targetId: id,
      targetName: name is String && name.isNotEmpty ? name : null,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is StartupPlaySelection &&
        other.source == source &&
        other.targetId == targetId &&
        other.targetName == targetName;
  }

  @override
  int get hashCode => Object.hash(source, targetId, targetName);
}
