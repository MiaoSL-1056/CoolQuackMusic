import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/services/music_api.dart';
import 'package:coolquack_music/ui/widgets/account_switcher_sheet.dart';

class _FakeSheetAuth extends ChangeNotifier implements AuthController {
  _FakeSheetAuth({this.switchGate, this.switchSucceeds = false});

  final Completer<void>? switchGate;
  final bool switchSucceeds;

  @override
  UserProfile? profile;

  @override
  List<SavedAccount> savedAccounts = const [
    SavedAccount(userId: '1001', nickname: '甲', lastUsedAt: 100),
    SavedAccount(userId: '1002', nickname: '乙', lastUsedAt: 200),
  ];

  @override
  String? get currentUserId => '1001';
  @override
  int identityRevision = 0;

  @override
  bool isLoading = false;

  @override
  String? errorMessage;

  @override
  Future<bool> switchAccount(String userId) async {
    final gate = switchGate;
    if (gate != null) await gate.future;
    return switchSucceeds;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMusicApi implements MusicApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _openSheet(WidgetTester tester, AuthController auth) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () =>
                  showAccountSwitcherSheet(context, auth, _FakeMusicApi()),
              child: const Text('打开面板'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开面板'));
  await tester.pumpAndSettle();
  expect(find.text('切换账号'), findsOneWidget);
}

IconButton _closeButton(WidgetTester tester) {
  return tester.widget<IconButton>(
    find.ancestor(of: find.byTooltip('关闭'), matching: find.byType(IconButton)),
  );
}

void main() {
  testWidgets('空闲时点遮罩可关闭面板，下滑关不掉，右上角关闭按钮可以关', (tester) async {
    final auth = _FakeSheetAuth();
    addTearDown(auth.dispose);
    await _openSheet(tester, auth);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('切换账号'), findsNothing, reason: '空闲时点遮罩应关闭面板');

    await _openSheet(tester, auth);
    await tester.drag(find.text('切换账号'), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('切换账号'), findsOneWidget, reason: '不得下滑关闭面板');

    expect(_closeButton(tester).onPressed, isNotNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('切换账号'), findsNothing);
  });

  testWidgets('切号成功：面板主动关闭不受在途 PopScope 影响', (tester) async {
    final auth = _FakeSheetAuth(switchSucceeds: true);
    addTearDown(auth.dispose);
    await _openSheet(tester, auth);

    await tester.tap(find.text('UID 1002'));
    await tester.pumpAndSettle();
    expect(
      find.text('切换账号'),
      findsNothing,
      reason: '切号成功后面板应主动关闭（强制 pop 不被在途 PopScope 拦截）',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('切号在途：关闭按钮禁用，系统返回与遮罩都关不掉面板', (tester) async {
    final gate = Completer<void>();
    final auth = _FakeSheetAuth(switchGate: gate);
    addTearDown(auth.dispose);
    await _openSheet(tester, auth);

    await tester.tap(find.text('UID 1002'));
    await tester.pump();
    expect(
      find.byType(LinearProgressIndicator),
      findsOneWidget,
      reason: '在途时应显示进度条',
    );

    expect(_closeButton(tester).onPressed, isNull, reason: '在途时关闭按钮必须禁用');

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('切换账号'), findsOneWidget, reason: '在途时系统返回不得关闭面板');

    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(find.text('切换账号'), findsOneWidget, reason: '在途时点遮罩不得关闭面板');

    gate.complete();
    await tester.pumpAndSettle();
    expect(_closeButton(tester).onPressed, isNotNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('切换账号'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
