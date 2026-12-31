import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/desktop/desktop_window_controls.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/player_page.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  bool keepScreenOnEnabled = true;

  @override
  bool isPlaying = false;

  @override
  Future<void> setKeepScreenOnEnabled(bool enabled) async {
    keepScreenOnEnabled = enabled;
    notifyListeners();
  }

  @override
  Song? currentSong;

  @override
  List<Song> queue = const [];

  @override
  Duration duration = Duration.zero;

  @override
  final ValueNotifier<Duration> positionListenable = ValueNotifier<Duration>(
    Duration.zero,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  @override
  bool isRestoring = false;
  @override
  bool get isLoggedIn => false;
  @override
  String? errorMessage;
  @override
  bool isLoading = false;

  @override
  List<SavedAccount> get savedAccounts => const [];
  @override
  String? get currentUserId => null;
  @override
  int identityRevision = 0;
  @override
  bool isLiked(Song song) => false;
  @override
  Future<void> toggleLike(Song song) async {}
  @override
  List<PlaylistSummary> get createdPlaylists => const [];
  @override
  List<PlaylistSummary> get collectedPlaylists => const [];
  @override
  List<PlaylistSummary> get collectedAlbums => const [];
  @override
  PlaylistSummary? get likedPlaylist => null;
  @override
  int get likedCount => 0;
  @override
  UserProfile? get profile => null;
  @override
  UserVipInfo? get vipInfo => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<String> stubWindowManagerChannel(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('window_manager'),
    (call) async {
      calls.add(call.method);
      if (call.method == 'isMaximized' || call.method == 'isFullScreen') {
        return false;
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      null,
    ),
  );
  return calls;
}

void main() {
  testWidgets('桌面形态播放页（整屏路由）叠加窗口控制浮层', (tester) async {
    debugDesktopFormFactorOverride = true;
    addTearDown(() => debugDesktopFormFactorOverride = null);
    final calls = stubWindowManagerChannel(tester);

    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          player: _FakePlayerController(),
          auth: _FakeAuthController(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopWindowControlsOverlay), findsOneWidget);
    expect(find.byTooltip('关闭'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(calls, contains('close'));

    debugDesktopFormFactorOverride = false;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          player: _FakePlayerController(),
          auth: _FakeAuthController(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopWindowControlsOverlay), findsNothing);
  });

  testWidgets('播放页浮层三键同色：关闭键不再比相邻两键更暗', (tester) async {
    debugDesktopFormFactorOverride = true;
    addTearDown(() => debugDesktopFormFactorOverride = null);
    stubWindowManagerChannel(tester);

    await tester.pumpWidget(
      MaterialApp(
        home: PlayerPage(
          player: _FakePlayerController(),
          auth: _FakeAuthController(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Color iconColorOf(String tooltip) {
      return tester
          .widget<Icon>(
            find.descendant(
              of: find.byTooltip(tooltip),
              matching: find.byType(Icon),
            ),
          )
          .color!;
    }

    final minimize = iconColorOf('最小化');
    final maximize = iconColorOf('最大化');
    final close = iconColorOf('关闭');

    expect(minimize, Colors.white);
    expect(close, minimize);
    expect(close, maximize);
  });
}
