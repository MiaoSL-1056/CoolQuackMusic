import '../models.dart';

abstract class AudioSourceAdapter {
  String get sourceId;

  String get displayName;

  SourceHealth get health;

  SourceCapabilities get capabilities;

  Future<void> initialize();

  Future<List<SongResult>> search(String keyword, {int page = 1});

  Future<MediaUrl> resolveMediaUrl(SongResult song, {String? quality});

  Future<String?> lyric(SongResult song);

  Future<void> dispose();
}

mixin SourceErrorReporter {
  String? get lastError;
}

class SourceRegistry {
  SourceRegistry(this._adapters);

  final List<AudioSourceAdapter> _adapters;

  List<AudioSourceAdapter> get all => List.unmodifiable(_adapters);

  List<AudioSourceAdapter> get enabled => _adapters
      .where((a) => a.health == SourceHealth.ready)
      .toList(growable: false);

  AudioSourceAdapter? byId(String id) {
    for (final a in _adapters) {
      if (a.sourceId == id) return a;
    }
    return null;
  }

  AudioSourceAdapter? get primary {
    final p = byId(SourceId.primary);
    return p != null && p.health == SourceHealth.ready ? p : null;
  }
}
