import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:coolquack_music/controllers/auth_controller.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/controllers/theme_controller.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/player_page.dart';
import 'package:coolquack_music/ui/player/player_route.dart';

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
  Song? get currentSong => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthController extends ChangeNotifier implements AuthController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestNavigatorObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushedRoutes = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    pushedRoutes.add(route);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ThemeController();
    debugDesktopFormFactorOverride = null;
  });

  tearDown(() {
    debugDesktopFormFactorOverride = null;
  });

  group('PlayerPageRoute', () {
    test('has expected non-opaque route properties', () {
      final route = PlayerPageRoute<void>(
        builder: (context) => const SizedBox(),
      );

      expect(route.opaque, isFalse);
      expect(route.barrierColor, Colors.black45);
      expect(route.barrierDismissible, isFalse);
      expect(route.transitionDuration, const Duration(milliseconds: 300));

      expect(
        route.reverseTransitionDuration,
        const Duration(milliseconds: 220),
      );
    });

    testWidgets('减少动画时直接渲染播放页，不创建滑入转场', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    PlayerPageRoute<void>(
                      builder: (_) => const Scaffold(
                        body: Center(child: Text('Motionless Player')),
                      ),
                    ),
                  );
                },
                child: const Text('Open Player'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Player'));
      await tester.pumpAndSettle();
      expect(find.text('Motionless Player'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Motionless Player'),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
    });

    testWidgets('slides up from bottom and keeps background route rendered', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        PlayerPageRoute<void>(
                          builder: (_) => const Scaffold(
                            backgroundColor: Colors.transparent,
                            body: Center(child: Text('Player Content')),
                          ),
                        ),
                      );
                    },
                    child: const Text('Background Page'),
                  ),
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('Background Page'), findsOneWidget);
      expect(find.text('Player Content'), findsNothing);

      await tester.tap(find.text('Background Page'));
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 150));

      final slideFinder = find.ancestor(
        of: find.text('Player Content'),
        matching: find.byType(SlideTransition),
      );
      expect(slideFinder, findsOneWidget);

      final slideWidget = tester.widget<SlideTransition>(slideFinder);
      expect(slideWidget.position.value.dy, greaterThan(0.0));
      expect(slideWidget.position.value.dy, lessThan(1.0));

      await tester.pumpAndSettle();

      expect(find.text('Player Content'), findsOneWidget);

      expect(find.text('Background Page'), findsOneWidget);
      final bgElement = tester.element(find.text('Background Page'));
      expect(bgElement.renderObject?.attached, isTrue);

      final finishedSlide = tester.widget<SlideTransition>(slideFinder);
      expect(finishedSlide.position.value, Offset.zero);

      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pop();
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 125));
      final reverseSlide = tester.widget<SlideTransition>(slideFinder);
      expect(reverseSlide.position.value.dy, greaterThan(0.0));

      await tester.pumpAndSettle();
      expect(find.text('Player Content'), findsNothing);
      expect(find.text('Background Page'), findsOneWidget);
    });

    group('PlayerPageRoute.open', () {
      testWidgets('pushes PlayerPageRoute on mobile form factor', (
        tester,
      ) async {
        debugDesktopFormFactorOverride = false;
        final observer = _TestNavigatorObserver();
        final player = _FakePlayerController();
        final auth = _FakeAuthController();

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: [observer],
            home: Builder(
              builder: (context) {
                return Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      PlayerPageRoute.open<void>(
                        context,
                        player: player,
                        auth: auth,
                      );
                    },
                    child: const Text('Open Player'),
                  ),
                );
              },
            ),
          ),
        );

        await tester.tap(find.text('Open Player'));
        await tester.pump();

        expect(observer.pushedRoutes.last, isA<PlayerPageRoute<void>>());
        expect((observer.pushedRoutes.last as ModalRoute).opaque, isFalse);

        await tester.pumpAndSettle();
        expect(find.byType(PlayerPage), findsOneWidget);
      });

      testWidgets('pushes MaterialPageRoute on desktop form factor', (
        tester,
      ) async {
        debugDesktopFormFactorOverride = true;
        final observer = _TestNavigatorObserver();
        final player = _FakePlayerController();
        final auth = _FakeAuthController();

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: [observer],
            home: Builder(
              builder: (context) {
                return Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      PlayerPageRoute.open<void>(
                        context,
                        player: player,
                        auth: auth,
                      );
                    },
                    child: const Text('Open Player'),
                  ),
                );
              },
            ),
          ),
        );

        await tester.tap(find.text('Open Player'));
        await tester.pump();

        expect(observer.pushedRoutes.last, isA<MaterialPageRoute<void>>());
        expect(observer.pushedRoutes.last, isNot(isA<PlayerPageRoute<void>>()));

        await tester.pumpAndSettle();
        expect(find.byType(PlayerPage), findsOneWidget);
      });

      testWidgets(
        'pushes MaterialPageRoute on landscape when carMode is enabled',
        (tester) async {
          debugDesktopFormFactorOverride = false;
          await ThemeController.instance.setCarModeEnabled(true);
          final observer = _TestNavigatorObserver();
          final player = _FakePlayerController();
          final auth = _FakeAuthController();

          await tester.pumpWidget(
            MaterialApp(
              navigatorObservers: [observer],
              home: MediaQuery(
                data: const MediaQueryData(size: Size(1024, 600)),
                child: Builder(
                  builder: (context) {
                    return Scaffold(
                      body: ElevatedButton(
                        onPressed: () {
                          PlayerPageRoute.open<void>(
                            context,
                            player: player,
                            auth: auth,
                          );
                        },
                        child: const Text('Open Player'),
                      ),
                    );
                  },
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open Player'));
          await tester.pump();

          expect(observer.pushedRoutes.last, isA<MaterialPageRoute<void>>());
          expect(
            observer.pushedRoutes.last,
            isNot(isA<PlayerPageRoute<void>>()),
          );

          await tester.pumpAndSettle();
          expect(find.byType(PlayerPage), findsOneWidget);
        },
      );

      testWidgets(
        'pushes PlayerPageRoute on landscape when carMode is disabled',
        (tester) async {
          debugDesktopFormFactorOverride = false;
          await ThemeController.instance.setCarModeEnabled(false);
          final observer = _TestNavigatorObserver();
          final player = _FakePlayerController();
          final auth = _FakeAuthController();

          await tester.pumpWidget(
            MaterialApp(
              navigatorObservers: [observer],
              home: MediaQuery(
                data: const MediaQueryData(size: Size(1024, 600)),
                child: Builder(
                  builder: (context) {
                    return Scaffold(
                      body: ElevatedButton(
                        onPressed: () {
                          PlayerPageRoute.open<void>(
                            context,
                            player: player,
                            auth: auth,
                          );
                        },
                        child: const Text('Open Player'),
                      ),
                    );
                  },
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open Player'));
          await tester.pump();

          expect(observer.pushedRoutes.last, isA<PlayerPageRoute<void>>());
          expect((observer.pushedRoutes.last as ModalRoute).opaque, isFalse);

          await tester.pumpAndSettle();
          expect(find.byType(PlayerPage), findsOneWidget);
        },
      );

      testWidgets(
        'pushes PlayerPageRoute on portrait even when carMode is enabled',
        (tester) async {
          debugDesktopFormFactorOverride = false;
          await ThemeController.instance.setCarModeEnabled(true);
          final observer = _TestNavigatorObserver();
          final player = _FakePlayerController();
          final auth = _FakeAuthController();

          await tester.pumpWidget(
            MaterialApp(
              navigatorObservers: [observer],
              home: MediaQuery(
                data: const MediaQueryData(size: Size(390, 844)),
                child: Builder(
                  builder: (context) {
                    return Scaffold(
                      body: ElevatedButton(
                        onPressed: () {
                          PlayerPageRoute.open<void>(
                            context,
                            player: player,
                            auth: auth,
                          );
                        },
                        child: const Text('Open Player'),
                      ),
                    );
                  },
                ),
              ),
            ),
          );

          await tester.tap(find.text('Open Player'));
          await tester.pump();

          expect(observer.pushedRoutes.last, isA<PlayerPageRoute<void>>());
          expect((observer.pushedRoutes.last as ModalRoute).opaque, isFalse);

          await tester.pumpAndSettle();
          expect(find.byType(PlayerPage), findsOneWidget);
        },
      );
    });
  });

  group('popPlayerRouteIfTop', () {
    Future<BuildContext> pumpHost(WidgetTester tester) async {
      BuildContext? captured;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              captured = context;
              return Scaffold(
                body: ElevatedButton(
                  onPressed: () {},
                  child: const Text('Action'),
                ),
              );
            },
          ),
        ),
      );
      return captured!;
    }

    testWidgets('根导航顶层是桌面播放页路由时退出播放页', (tester) async {
      final homeContext = await pumpHost(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));

      unawaited(
        nav.push(
          DesktopPlayerPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Player')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Player'), findsOneWidget);

      expect(popPlayerRouteIfTop(homeContext), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Player'), findsNothing);
    });

    testWidgets('根导航顶层是移动端播放页路由时同样退出', (tester) async {
      final homeContext = await pumpHost(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));

      unawaited(
        nav.push(
          PlayerPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Player')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Player'), findsOneWidget);

      expect(popPlayerRouteIfTop(homeContext), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Player'), findsNothing);
    });

    testWidgets('顶层不是播放页路由时不 pop 任何页面', (tester) async {
      final homeContext = await pumpHost(tester);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));

      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Other Page')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Other Page'), findsOneWidget);

      expect(popPlayerRouteIfTop(homeContext), isFalse);
      await tester.pumpAndSettle();
      expect(find.text('Other Page'), findsOneWidget);
    });
  });

  group('PlayerSlidePosition', () {
    test('收起位移曲线：起点 0，终点 1，单调递增', () {
      expect(
        PlayerSlidePosition.dismissOffsetForValue(1.0),
        closeTo(0.0, 1e-9),
      );
      expect(
        PlayerSlidePosition.dismissOffsetForValue(0.0),
        closeTo(1.0, 1e-6),
      );
      var prev = 2.0;
      for (final t in [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]) {
        final dy = PlayerSlidePosition.dismissOffsetForValue(t);

        expect(dy, lessThanOrEqualTo(prev));
        prev = dy;
      }
    });

    test('拖拽接续：给定进度反解出的动画值映射回同一位移', () {
      for (final p in [0.0, 0.1, 0.3, 0.5, 0.75, 1.0]) {
        final t = PlayerSlidePosition.valueForDismissProgress(p);
        expect(PlayerSlidePosition.dismissOffsetForValue(t), closeTo(p, 1e-3));
      }
    });

    test('收起曲线比 easeOut 反放更早离开（不拖沓）', () {
      expect(PlayerSlidePosition.dismissOffsetForValue(0.5), greaterThan(0.7));
    });
  });
}
