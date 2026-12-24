import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/auth_controller.dart';
import 'package:shiyin_music/controllers/player_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/cool/cool_collection_page.dart';

class _FakeAuth extends ChangeNotifier implements AuthController {
  @override
  PlaylistSummary? likedPlaylist;
  @override
  int likedRevision = 0;
  @override
  int identityRevision = 0;
  @override
  bool get isLoggedIn => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeApi implements MusicApi {
  final List<Song> songs = [
    const Song(id: '1', title: '第一首', artist: '歌手', hash: 'h1'),
  ];
  int calls = 0;

  @override
  Future<List<Song>> playlistSongs(
    String id, {
    int page = 1,
    int pageSize = 30,
    bool fetchAll = false,
  }) async {
    calls++;
    return List<Song>.of(songs);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlayer extends ChangeNotifier implements PlayerController {
  @override
  Song? get currentSong => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('CQ 收藏列表在红心内容修订变化时重新加载', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final auth = _FakeAuth()
      ..likedPlaylist = const PlaylistSummary(id: 'liked', title: '我喜欢');
    final api = _FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CoolCollectionPage(
            api: api,
            auth: auth,
            player: _FakePlayer(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.calls, 1);
    expect(find.text('第一首'), findsOneWidget);

    // toggleLike 不改变 likedPlaylist.id；只改变红心内容修订号。
    api.songs
      ..clear()
      ..add(const Song(id: '2', title: '第二首', artist: '歌手', hash: 'h2'));
    auth.likedRevision++;
    auth.notifyListeners();
    await tester.pumpAndSettle();

    expect(api.calls, 2);
    expect(find.text('第二首'), findsOneWidget);
    expect(find.text('第一首'), findsNothing);
  });
}
