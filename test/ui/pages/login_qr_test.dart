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
  int qrCodeCalls = 0;
  int checkCalls = 0;
  QrCheckResult Function() checkResult = () => const QrCheckResult(status: 1);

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
  Future<QrCheckResult> checkQrStatus(String key) async {
    checkCalls++;
    return checkResult();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_FakeMusicApi> _pumpLoginPage(WidgetTester tester) async {
  final api = _FakeMusicApi();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: LoginPage(auth: _FakeAuthController(), api: api),
      ),
    ),
  );

  await tester.tap(find.text('扫码登录'));
  await tester.pumpAndSettle();
  expect(find.byType(Image), findsOneWidget);
  return api;
}

void main() {
  testWidgets('状态轮询触发重建时二维码图片流保持不变（不闪）', (tester) async {
    final api = await _pumpLoginPage(tester);

    ImageProvider? providerBefore;
    tester.widget<Image>(find.byType(Image));
    providerBefore = tester.widget<Image>(find.byType(Image)).image;

    api.checkResult = () => const QrCheckResult(status: 2);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('扫码成功，请在手机上确认'), findsOneWidget);
    expect(tester.widget<Image>(find.byType(Image)).image, providerBefore);

    api.checkResult = () => const QrCheckResult(status: 1);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('请使用酷狗音乐App扫码'), findsNothing);
    expect(tester.widget<Image>(find.byType(Image)).image, providerBefore);
  });

  testWidgets('未扫码时 30 秒自动换码，换码后才出现加载过渡', (tester) async {
    final api = await _pumpLoginPage(tester);
    expect(api.qrCodeCalls, 1);

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(api.qrCodeCalls, 2);
    expect(find.byType(Image), findsOneWidget);

    expect(api.checkCalls, greaterThan(0));
  });

  testWidgets('已扫码等待确认期间不自动换码（避免作废待确认的扫码）', (tester) async {
    final api = await _pumpLoginPage(tester);
    api.checkResult = () => const QrCheckResult(status: 2);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(api.qrCodeCalls, 1);
    expect(find.text('扫码成功，请在手机上确认'), findsOneWidget);
  });

  testWidgets('二维码过期停止轮询与换码，展示手动刷新按钮', (tester) async {
    final api = await _pumpLoginPage(tester);
    api.checkResult = () => const QrCheckResult(status: 0);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('二维码已过期，点击刷新'), findsOneWidget);
    expect(find.text('刷新二维码'), findsOneWidget);

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(api.qrCodeCalls, 1);

    await tester.ensureVisible(find.text('刷新二维码'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新二维码'));
    await tester.pumpAndSettle();
    expect(api.qrCodeCalls, 2);
    expect(find.text('请使用酷狗音乐App扫码'), findsNothing);
  });
}
