import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/controllers/player_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/ui/m3/m3_navigation.dart';

class _FakeM3Player extends ChangeNotifier implements PlayerController {
  @override
  Song? get currentSong => const Song(
        id: 'id',
        title: '测试歌',
        artist: '测试歌手',
        hash: 'hash',
      );

  @override
  bool get isPlaying => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> pumpAt(WidgetTester tester, Size size, VoidCallback onOpen) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: M3NavigationScaffold(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          onSearch: () {},
          body: const SizedBox.shrink(),
          player: _FakeM3Player(),
          onOpenPlayer: onOpen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('medium rail 的迷你播放器入口打开播放页', (tester) async {
    var opened = 0;
    await pumpAt(tester, const Size(700, 800), () => opened++);
    await tester.tap(find.byIcon(Icons.album_outlined));
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('large drawer 的迷你播放器入口打开播放页', (tester) async {
    var opened = 0;
    await pumpAt(tester, const Size(1300, 800), () => opened++);
    await tester.tap(find.text('测试歌'));
    await tester.pump();
    expect(opened, 1);
  });
}
