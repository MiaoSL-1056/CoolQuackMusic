import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/ui/player/player_controls.dart';

class _FakeControlsPlayer extends ChangeNotifier implements PlayerController {
  bool _playing = true;

  @override
  bool get isPlaying => _playing;

  @override
  bool get isPreparing => false;

  @override
  PlaybackMode get playbackMode => PlaybackMode.playlistLoop;

  @override
  String get playbackModeLabel => '列表循环';

  @override
  Future<void> togglePlay() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}

  @override
  PlaybackMode cyclePlaybackMode() => PlaybackMode.playlistLoop;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Controls 随播放状态刷新：暂停后按钮切回播放图标', (tester) async {
    final player = _FakeControlsPlayer();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Controls(player: player, onQueue: () {}),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('暂停'), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await player.togglePlay();
    await tester.pump();

    expect(player.isPlaying, isFalse);
    expect(find.byTooltip('播放'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
  });
}
