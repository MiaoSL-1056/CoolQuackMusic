// CoolQuack 登录页：深色参考风格、圆角胶囊、帮助弹窗、扫码切换与返回行为。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shiyin_music/controllers/auth_controller.dart';
import 'package:shiyin_music/controllers/theme_controller.dart';
import 'package:shiyin_music/models/music_models.dart';
import 'package:shiyin_music/services/music_api.dart';
import 'package:shiyin_music/ui/pages/login_page.dart';

class _FakeAuth extends ChangeNotifier implements AuthController {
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

Widget _page({bool isAddAccount = false}) {
  return MaterialApp(
    theme: ThemeData.light(),
    home: LoginPage(
      auth: _FakeAuth(),
      api: _FakeMusicApi(),
      isAddAccount: isAddAccount,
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

  testWidgets('CQ 登录页亮暗主题跟随应用当前模式', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    expect(find.text('验证码登录'), findsOneWidget);
    expect(find.text('帮助'), findsOneWidget);
    expect(find.text('+86'), findsOneWidget);
    expect(find.widgetWithText(TextField, '手机号'), findsOneWidget);
    expect(find.widgetWithText(TextField, '验证码'), findsOneWidget);
    expect(find.text('发送验证码'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    // 不再出现旧版的 Logo、副标题和玻璃卡片。
    expect(find.byType(Image), findsNothing);
    expect(find.text('登录以同步收藏、歌单与播放记录'), findsNothing);
    expect(find.byType(SegmentedButton<int>), findsNothing);

    // 默认亮色模式下登录页用浅色底 + 深色状态栏图标。
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFFFFFFFF));
    final overlay = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    expect(overlay.value.statusBarIconBrightness, Brightness.dark);
    expect(overlay.value.systemNavigationBarColor, const Color(0xFFFFFFFF));
    expect(tester.takeException(), isNull);
  });

  testWidgets('帮助按钮打开说明并可直接关闭', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    await tester.tap(find.text('帮助'));
    await tester.pumpAndSettle();
    expect(find.text('登录帮助'), findsOneWidget);
    expect(find.text('如何获取验证码'), findsOneWidget);
    expect(find.textContaining('酷狗音乐 App 扫描二维码'), findsOneWidget);

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('登录帮助'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('轻量文字按钮切换扫码登录', (tester) async {
    final api = _FakeMusicApi();
    final auth = _FakeAuth();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(),
        home: LoginPage(auth: auth, api: api),
      ),
    );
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

  testWidgets('返回按钮在可弹出时返回上一页', (tester) async {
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
                      ),
                    ),
                  ),
                  child: const Text('打开登录页'),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('打开登录页'));
    await tester.pumpAndSettle();
    expect(find.text('验证码登录'), findsOneWidget);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('打开登录页'), findsOneWidget);
    expect(find.text('验证码登录'), findsNothing);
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
    expect(find.text('已保存账号'), findsNothing);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('添加账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
