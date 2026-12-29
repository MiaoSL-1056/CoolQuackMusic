import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/controllers/auth_controller.dart';
import 'package:shiyin_music/controllers/player_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/ui/desktop/desktop_window_controls.dart';
import 'package:shiyin_music/ui/form_factor.dart';
import 'package:shiyin_music/ui/pages/player_page.dart';

class _FakePlayerController extends ChangeNotifier
    implements PlayerController {
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  /// PlayerPage 的 KEEP_SCREEN_ON 门控会读写这两个成员。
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
  final ValueNotifier<Duration> positionListenable =
      ValueNotifier<Duration>(Duration.zero);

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
  // 登录页的「已保存账号」快速登录区会读这两个成员（空列表 → 整块不渲染）。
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

/// 拦截 window_manager 平台通道，记录调用到的原生方法名。
///
/// 浮层的按钮/拖拽最终都落到这个通道（close/minimize/maximize/
/// startDragging...），按钮「点得着」只能通过通道调用被触发来验证。
/// isMaximized 的返回值会被直接当 bool 使用、startDragging 在
/// Windows 上先查 isFullScreen，两者必须应答 false。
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

    // 空态分支即可验证：浮层包在整个 PlayerPage 外层，与有无歌曲无关。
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

    // 浮层要真的点得着：关闭按钮点击到达 window_manager 通道
    // （tap 后泵过 300ms 双击窗口，见登录页交互测试的注释）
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

  // 回归：关闭键曾漏传 iconColor，回落到主题 onSurfaceVariant（浅色主题下
  // 近黑），叠在播放页黑色背景上几乎看不见，三键里只有它「消失」。
  // 断言的是「三键同色」而非某个具体色值：浮层传入什么颜色就该渲染什么。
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
