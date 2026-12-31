import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/ui/pages/login_page.dart';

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

class _FakeMusicApi implements MusicApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _pumpLoginPage(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LoginPage(auth: _FakeAuthController(), api: _FakeMusicApi()),
      ),
    ),
  );

  expect(find.text('手机号登录'), findsWidgets);
}

void main() {
  testWidgets('短信登录使用标准 TextField：hint 可见、输入后隐藏', (tester) async {
    await _pumpLoginPage(tester);

    expect(find.byType(TextField), findsNWidgets(2));
    final mobileField = find.widgetWithText(TextField, '手机号');
    final codeField = find.widgetWithText(TextField, '验证码');
    expect(mobileField, findsOneWidget);
    expect(codeField, findsOneWidget);
    expect(find.text('手机号'), findsOneWidget);
    expect(find.text('验证码'), findsOneWidget);

    await tester.enterText(mobileField, '13800138000');
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(mobileField).controller?.text,
      '13800138000',
    );
    expect(find.text('13800138000'), findsOneWidget);
    expect(
      find
          .text('手机号')
          .evaluate()
          .single
          .findAncestorWidgetOfExactType<AnimatedOpacity>()
          ?.opacity,
      0.0,
    );

    await tester.enterText(codeField, '123456');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(codeField).controller?.text, '123456');
    expect(find.text('123456'), findsOneWidget);
    expect(
      find
          .text('验证码')
          .evaluate()
          .single
          .findAncestorWidgetOfExactType<AnimatedOpacity>()
          ?.opacity,
      0.0,
    );
  });

  testWidgets('验证码框持有焦点时切后台再回来：焦点恢复且不抛异常', (tester) async {
    await _pumpLoginPage(tester);

    final codeField = find.widgetWithText(TextField, '验证码');
    await tester.tap(codeField);
    await tester.pump();
    final focusNode = tester.widget<TextField>(codeField).focusNode!;
    expect(focusNode.hasFocus, isTrue);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(focusNode.hasFocus, isTrue);
  });
}
