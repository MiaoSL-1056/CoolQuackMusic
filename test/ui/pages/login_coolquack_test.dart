// CoolQuack 登录页：浅/深色适配、胶囊点击、跳过登录与标题布局。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/auth_controller.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/pages/login_page.dart';
import 'package:shiyin_music/ui/cool/cool_widgets.dart';

class _FakeAuth extends ChangeNotifier implements AuthController {
  _FakeAuth({this.sendCodeError});

  final String? sendCodeError;
  int sendCodeCalls = 0;
  String? lastMobile;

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
  LoginSession? session;

  @override
  Future<void> sendCode(String mobile) async {
    sendCodeCalls++;
    lastMobile = mobile;
    final error = sendCodeError;
    if (error != null) errorMessage = error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMusicApi implements MusicApi {
  int qrCodeCalls = 0;

  @override
  Future<QrCodeInfo> getQrCode() async {
    qrCodeCalls++;
    return QrCodeInfo(
      key: 'key_$qrCodeCalls',
      imageUrl:
          'data:image/png;base64,'
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
    );
  }

  @override
  Future<QrCheckResult> checkQrStatus(String key) async =>
      const QrCheckResult(status: 1);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _page({
  bool isAddAccount = false,
  VoidCallback? onSkipLogin,
  Brightness brightness = Brightness.light,
  _FakeAuth? auth,
  _FakeMusicApi? api,
}) {
  return MaterialApp(
    theme: brightness == Brightness.dark ? ThemeData.dark() : ThemeData.light(),
    home: LoginPage(
      key: UniqueKey(),
      auth: auth ?? _FakeAuth(),
      api: api ?? _FakeMusicApi(),
      isAddAccount: isAddAccount,
      onSkipLogin: onSkipLogin,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ThemeController.instance.setUiStyle(UiStyle.coolQuack);
  });

  tearDown(() async {
    await ThemeController.instance.setUiStyle(UiStyle.material);
  });

  testWidgets('CQ 登录页在白天模式下为浅色紧凑布局', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    expect(find.text('验证码登录'), findsOneWidget);
    expect(find.text('帮助'), findsNothing);
    expect(find.byTooltip('返回'), findsNothing);
    expect(find.byTooltip('关闭'), findsNothing);
    expect(find.text('+86'), findsOneWidget);
    expect(find.widgetWithText(TextField, '手机号'), findsOneWidget);
    expect(find.widgetWithText(TextField, '验证码'), findsOneWidget);
    expect(find.text('发送验证码'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    // 不再出现旧版的 Logo、副标题和玻璃卡片。
    expect(find.byType(Image), findsNothing);
    expect(find.text('登录以同步收藏、歌单与播放记录'), findsNothing);
    expect(find.byType(SegmentedButton<int>), findsNothing);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.transparent);
    final backdrop = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('cq-login-backdrop')),
    );
    final gradient = (backdrop.decoration as BoxDecoration).gradient!
        as LinearGradient;
    expect(gradient.colors.first, const Color(0xFFFCFDFF));
    final title = tester.widget<Text>(find.text('验证码登录'));
    expect(title.style?.color, const Color(0xFF1C1C1E));
    final phoneField = tester.widget<TextField>(
      find.widgetWithText(TextField, '手机号'),
    );
    expect(phoneField.style?.color, const Color(0xFF1C1C1E));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('cq-mobile-pill')),
        matching: find.byType(CoolGlassPanel),
      ),
      findsOneWidget,
      reason: '输入胶囊使用液态玻璃底座',
    );

    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    expect(overlay.value.statusBarIconBrightness, Brightness.dark);
    expect(overlay.value.systemNavigationBarColor, const Color(0xFFFFFFFF));

    // 校验错误也跟随浅色配色。
    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();
    final errorText = tester.widget<Text>(find.text('请输入正确的手机号'));
    expect(errorText.style?.color, const Color(0xFFFF3B30));
    expect(tester.takeException(), isNull);
  });

  testWidgets('CQ 登录页在夜间模式下保持深色参考风', (tester) async {
    await tester.pumpWidget(_page(brightness: Brightness.dark));
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, Colors.transparent);
    final backdrop = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('cq-login-backdrop')),
    );
    final gradient = (backdrop.decoration as BoxDecoration).gradient!
        as LinearGradient;
    expect(gradient.colors.first, const Color(0xFF05070B));
    final title = tester.widget<Text>(find.text('验证码登录'));
    expect(title.style?.color, const Color(0xFFFFFFFF));
    final phoneField = tester.widget<TextField>(
      find.widgetWithText(TextField, '手机号'),
    );
    expect(phoneField.style?.color, const Color(0xFFFFFFFF));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('cq-mobile-pill')),
        matching: find.byType(CoolGlassPanel),
      ),
      findsOneWidget,
      reason: '输入胶囊使用液态玻璃底座',
    );

    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    expect(overlay.value.statusBarIconBrightness, Brightness.light);
    expect(overlay.value.systemNavigationBarColor, const Color(0xFF000000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('根页无返回/帮助；仅添加账号显示关闭且标题下移', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    expect(find.text('帮助'), findsNothing);
    expect(find.byTooltip('返回'), findsNothing);
    expect(find.byTooltip('关闭'), findsNothing);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    final rootTitleTop = tester.getTopLeft(find.text('验证码登录')).dy;

    await tester.pumpWidget(_page(isAddAccount: true));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭'), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.byTooltip('返回'), findsNothing);
    expect(find.text('帮助'), findsNothing);
    final addTitleTop = tester.getTopLeft(find.text('验证码登录')).dy;
    expect(addTitleTop, greaterThan(rootTitleTop), reason: '根页不应为顶栏留空位');
    expect(tester.takeException(), isNull);
  });

  testWidgets('轻量文字按钮切换扫码登录', (tester) async {
    final api = _FakeMusicApi();
    final auth = _FakeAuth();
    await tester.pumpWidget(_page(auth: auth, api: api));
    await tester.pumpAndSettle();
    expect(find.text('验证码登录'), findsOneWidget);

    await tester.tap(find.text('扫码登录'));
    await tester.pumpAndSettle();

    expect(api.qrCodeCalls, 1);
    expect(find.text('扫码登录'), findsOneWidget, reason: '标题切到扫码登录');
    expect(find.text('手机号登录'), findsOneWidget, reason: '轻量按钮切回手机号登录');
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('验证码登录'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('整胶囊可点聚焦：+86 前缀与验证码左侧留白', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    final phoneFieldFinder = find.widgetWithText(TextField, '手机号');
    await tester.tap(find.text('+86'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(phoneFieldFinder).focusNode!.hasFocus,
      isTrue,
      reason: '点 +86 前缀应聚焦手机号输入框',
    );
    tester.testTextInput.enterText('13800138000');
    await tester.pump();
    expect(
      tester.widget<TextField>(phoneFieldFinder).controller!.text,
      '13800138000',
    );

    final codeFieldFinder = find.widgetWithText(TextField, '验证码');
    final codeFieldRect = tester.getRect(codeFieldFinder);
    await tester.tapAt(Offset(codeFieldRect.left - 8, codeFieldRect.center.dy));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(codeFieldFinder).focusNode!.hasFocus,
      isTrue,
      reason: '点验证码左侧留白应聚焦验证码输入框',
    );
    tester.testTextInput.enterText('123456');
    await tester.pump();
    expect(
      tester.widget<TextField>(codeFieldFinder).controller!.text,
      '123456',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('点输入框本体一次即可聚焦', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    final phoneFieldFinder = find.widgetWithText(TextField, '手机号');
    await tester.tap(phoneFieldFinder);
    await tester.pump();

    expect(
      tester.widget<TextField>(phoneFieldFinder).focusNode!.hasFocus,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击发送验证码只发送且不触发胶囊聚焦', (tester) async {
    final auth = _FakeAuth(sendCodeError: '发送失败');
    await tester.pumpWidget(_page(auth: auth));
    await tester.pumpAndSettle();

    final phoneFieldFinder = find.widgetWithText(TextField, '手机号');
    await tester.enterText(phoneFieldFinder, '13800138000');
    await tester.pump();

    await tester.tap(find.text('发送验证码'));
    await tester.pumpAndSettle();

    expect(auth.sendCodeCalls, 1);
    expect(auth.lastMobile, '13800138000');
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, '验证码'))
          .focusNode!
          .hasFocus,
      isFalse,
      reason: '点击发送验证码不应触发验证码胶囊的聚焦手势',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('根登录页「但我并不需要」调用 onSkipLogin', (tester) async {
    var skipped = 0;
    await tester.pumpWidget(_page(onSkipLogin: () => skipped++));
    await tester.pumpAndSettle();
    expect(find.text('但我并不需要'), findsOneWidget);

    await tester.tap(find.text('但我并不需要'));
    // 触感通道回退的 300ms 看门狗计时器在无动画的点击后不会自动走完。
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(skipped, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('无回调或添加账号模式不显示跳过按钮', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();
    expect(find.text('但我并不需要'), findsNothing);

    await tester.pumpWidget(_page(isAddAccount: true, onSkipLogin: () {}));
    await tester.pumpAndSettle();
    expect(find.text('但我并不需要'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('添加账号模式左上角显示关闭并弹回', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LoginPage(
                        auth: _FakeAuth(),
                        api: _FakeMusicApi(),
                        isAddAccount: true,
                      ),
                    ),
                  ),
                  child: const Text('添加账号'),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('添加账号'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('关闭'), findsOneWidget);
    expect(find.byTooltip('返回'), findsNothing);
    expect(find.text('已保存账号'), findsNothing);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('添加账号'), findsOneWidget);
    expect(find.text('验证码登录'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
