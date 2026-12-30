import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../core/api_client.dart';
import '../core/api_client_interface.dart';
import '../core/rust_api_client.dart';
import '../models/music_models.dart';
import 'qq_playlist_service.dart';

part 'music_api_auth.dart';
part 'music_api_artist.dart';
part 'music_api_lyric.dart';
part 'music_api_lyric_parser.dart';
part 'music_api_playlist.dart';
part 'music_api_rank.dart';
part 'music_api_search.dart';
part 'music_api_song.dart';

class MusicApi extends _MusicApiBase
    with
        _MusicApiAuth,
        _MusicApiPlaylist,
        _MusicApiRank,
        _MusicApiArtist,
        _MusicApiSearch,
        _MusicApiSong,
        _MusicApiLyric {
  MusicApi(super.client);

  String? get clientSessionId => _client.sessionId;
}

abstract class _MusicApiBase {
  _MusicApiBase(ApiClientInterface client) : _client = client;

  final ApiClientInterface _client;

  Object? _firstListValue(Map<String, dynamic> json) {
    for (final value in json.values) {
      if (value is List) {
        return value;
      }
      if (value is Map) {
        final nested = _firstListValue(asMap(value));
        if (nested != null) {
          return nested;
        }
      }
    }
    return null;
  }
}
