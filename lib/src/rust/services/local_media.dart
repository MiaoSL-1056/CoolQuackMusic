// ignore_for_file: invalid_use_of_internal_member, unused_import, unnecessary_import

import '../frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

class LocalSongEntry {
  final String path;

  final String title;
  final String artist;
  final String album;

  final PlatformInt64 durationMs;

  const LocalSongEntry({
    required this.path,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
  });

  @override
  int get hashCode =>
      path.hashCode ^
      title.hashCode ^
      artist.hashCode ^
      album.hashCode ^
      durationMs.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalSongEntry &&
          runtimeType == other.runtimeType &&
          path == other.path &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          durationMs == other.durationMs;
}
