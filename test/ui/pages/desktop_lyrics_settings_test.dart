import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/models/music_models.dart';
import 'package:coolquack_music/controllers/player_controller.dart';
import 'package:coolquack_music/services/desktop_lyrics_service.dart';
import 'package:coolquack_music/ui/desktop/lyrics_karaoke_line.dart';
import 'package:coolquack_music/ui/form_factor.dart';
import 'package:coolquack_music/ui/pages/desktop_lyrics_settings_page.dart';

class _FakePlayerController extends ChangeNotifier implements PlayerController {
  @override
  LyricAppearance lyricAppearance = LyricAppearance.defaults;
  @override
  bool isPersonalFmActive = false;

  @override
  bool isLoadingPersonalFm = false;

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async => false;

  @override
  DesktopLyricsSettings desktopLyricsSettings = const DesktopLyricsSettings();

  @override
  bool desktopLyricsEnabled = true;

  bool previewVisible = false;
  final List<DesktopLyricsSettings> updatedSettingsList = [];

  @override
  Future<void> setDesktopLyricsPreviewVisible(bool visible) async {
    previewVisible = visible;
  }

  @override
  Future<void> updateDesktopLyricsSettings(
    DesktopLyricsSettings settings,
  ) async {
    desktopLyricsSettings = settings;
    updatedSettingsList.add(settings);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlayerController player;

  setUp(() {
    player = _FakePlayerController();
  });

  Future<void> pumpSettingsPage(
    WidgetTester tester, {
    Size size = const Size(1200, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(home: DesktopLyricsSettingsPage(player: player)),
    );
    await tester.pumpAndSettle();
  }

  group('DesktopLyricsSettingsPage', () {
    testWidgets('preview visible is set on init and cleared on dispose', (
      tester,
    ) async {
      await pumpSettingsPage(tester);
      expect(player.previewVisible, isTrue);

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      expect(player.previewVisible, isFalse);
    });

    testWidgets('renders line count selection and toggles single/dual line', (
      tester,
    ) async {
      await pumpSettingsPage(tester);

      expect(find.text('单行显示'), findsOneWidget);
      expect(find.text('双行显示'), findsOneWidget);

      expect(player.desktopLyricsSettings.singleLine, isFalse);

      await tester.tap(find.text('单行显示'));
      await tester.pumpAndSettle();

      expect(player.desktopLyricsSettings.singleLine, isTrue);
      expect(player.updatedSettingsList.last.singleLine, isTrue);

      await tester.tap(find.text('双行显示'));
      await tester.pumpAndSettle();

      expect(player.desktopLyricsSettings.singleLine, isFalse);
      expect(player.updatedSettingsList.last.singleLine, isFalse);
    });

    testWidgets('alignment options follow line count (split is dual-only)', (
      tester,
    ) async {
      await player.updateDesktopLyricsSettings(
        player.desktopLyricsSettings.copyWith(
          singleLine: true,
          alignment: DesktopLyricsAlignment.center,
        ),
      );
      await pumpSettingsPage(tester);

      expect(find.text('居中'), findsOneWidget);
      expect(find.text('左对齐'), findsOneWidget);
      expect(find.text('右对齐'), findsOneWidget);
      expect(find.text('左右分离'), findsNothing);

      var alignmentSelector = tester.widget<SegmentedButton<String>>(
        find.byType(SegmentedButton<String>),
      );
      expect(alignmentSelector.selected, {DesktopLyricsAlignment.center});

      await tester.tap(find.text('左对齐'));
      await tester.pumpAndSettle();
      expect(player.desktopLyricsSettings.alignment, 'left');

      await tester.tap(find.text('双行显示'));
      await tester.pumpAndSettle();
      expect(find.text('左右分离'), findsOneWidget);

      await tester.tap(find.text('左右分离'));
      await tester.pumpAndSettle();
      expect(
        player.desktopLyricsSettings.alignment,
        DesktopLyricsAlignment.split,
      );

      await tester.tap(find.text('单行显示'));
      await tester.pumpAndSettle();
      expect(find.text('左右分离'), findsNothing);
      expect(
        player.desktopLyricsSettings.alignment,
        DesktopLyricsAlignment.center,
      );

      alignmentSelector = tester.widget<SegmentedButton<String>>(
        find.byType(SegmentedButton<String>),
      );
      expect(alignmentSelector.selected, {DesktopLyricsAlignment.center});
    });

    testWidgets('renders text opacity slider and updates textOpacity', (
      tester,
    ) async {
      await pumpSettingsPage(tester);

      expect(find.text('文字透明度'), findsOneWidget);
      expect(find.text('100%'), findsWidgets);

      final slider = tester.widget<Slider>(
        find.descendant(
          of: find.byKey(const Key('slider_text_opacity')),
          matching: find.byType(Slider),
        ),
      );
      expect(slider.min, 0.2);
      expect(slider.max, 1.0);

      slider.onChanged?.call(0.6);
      await tester.pumpAndSettle();

      expect(player.desktopLyricsSettings.textOpacity, closeTo(0.6, 0.01));
      expect(find.text('60%'), findsWidgets);
    });

    testWidgets(
      'renders played and unplayed text color pickers and updates colors',
      (tester) async {
        await pumpSettingsPage(tester);

        expect(find.text('歌词颜色'), findsOneWidget);
        expect(find.text('高亮颜色'), findsOneWidget);

        await tester.tap(find.byKey(const Key('color_field_高亮颜色')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('color_高亮颜色_ffffee58')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        expect(player.desktopLyricsSettings.playedTextColor, 0xFFFFEE58);

        await tester.tap(find.byKey(const Key('color_field_歌词颜色')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('color_歌词颜色_ffffffff')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        expect(player.desktopLyricsSettings.unplayedTextColor, 0xFFFFFFFF);
        expect(player.desktopLyricsSettings.textColor, 0xFFFFFFFF);
      },
    );

    testWidgets('tapping a lyrics color scheme chip updates both colors', (
      tester,
    ) async {
      await pumpSettingsPage(tester);

      final gilded = DesktopLyricsColorScheme.presets[1];
      await tester.tap(find.byKey(ValueKey('scheme_${gilded.name}')));
      await tester.pumpAndSettle();

      expect(player.desktopLyricsSettings.unplayedTextColor, 0xFFFFFFFF);
      expect(player.desktopLyricsSettings.playedTextColor, 0xFFFFD700);
    });

    testWidgets('renders live preview section and updates on settings change', (
      tester,
    ) async {
      await pumpSettingsPage(tester);

      expect(find.text('效果预览'), findsOneWidget);

      expect(find.text('CoolQuack 听我想听'), findsWidgets);
      expect(find.text('让音乐更自由'), findsWidgets);
      expect(find.byType(LyricsKaraokeLine), findsNWidgets(2));

      await tester.tap(find.text('单行显示'));
      await tester.pumpAndSettle();

      expect(find.text('CoolQuack 听我想听'), findsWidgets);
      expect(find.byType(LyricsKaraokeLine), findsOneWidget);
      expect(find.text('让音乐更自由'), findsNothing);
    });

    testWidgets('restore defaults resets appearance and keeps locked', (
      tester,
    ) async {
      await pumpSettingsPage(tester);

      await tester.tap(find.text('单行显示'));
      await tester.pumpAndSettle();
      final fontSlider = tester.widget<Slider>(
        find.descendant(
          of: find.byKey(const Key('slider_font_size')),
          matching: find.byType(Slider),
        ),
      );
      fontSlider.onChanged?.call(40.0);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('color_field_歌词颜色')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('color_歌词颜色_ffff69b4')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(player.desktopLyricsSettings.fontSize, closeTo(40.0, 0.01));

      await player.updateDesktopLyricsSettings(
        player.desktopLyricsSettings.copyWith(locked: true),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('恢复默认'));

      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      final restored = player.updatedSettingsList.last;
      expect(restored.singleLine, isFalse);
      expect(restored.fontSize, DesktopLyricsSettings.defaultFontSize);
      expect(restored.alignment, DesktopLyricsAlignment.split);
      expect(restored.opacity, DesktopLyricsSettings.defaultOpacity);
      expect(
        restored.unplayedTextColor,
        DesktopLyricsSettings.defaultUnplayedTextColor,
      );
      expect(
        restored.playedTextColor,
        DesktopLyricsSettings.defaultPlayedTextColor,
      );
      expect(
        restored.backgroundColor,
        DesktopLyricsSettings.defaultBackgroundColor,
      );
      expect(restored.locked, isTrue);
    });

    testWidgets(
      'updates UI when player desktopLyricsSettings changes externally',
      (tester) async {
        await pumpSettingsPage(tester);

        final alignmentSelector = tester.widget<SegmentedButton<String>>(
          find.byType(SegmentedButton<String>),
        );
        expect(alignmentSelector.selected, {DesktopLyricsAlignment.split});

        await player.updateDesktopLyricsSettings(
          player.desktopLyricsSettings.copyWith(
            alignment: 'right',
            singleLine: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LyricsKaraokeLine), findsNWidgets(2));
        final updatedSelector = tester.widget<SegmentedButton<String>>(
          find.byType(SegmentedButton<String>),
        );
        expect(updatedSelector.selected, {'right'});
      },
    );

    testWidgets(
      'wide layout renders 2-column split view with sticky preview on right',
      (tester) async {
        await pumpSettingsPage(tester, size: const Size(1000, 700));

        final appearanceHeader = find.text('外观');
        final previewHeader = find.text('效果预览');
        expect(appearanceHeader, findsOneWidget);
        expect(previewHeader, findsOneWidget);

        final appearancePos = tester.getTopLeft(appearanceHeader);
        final previewPos = tester.getTopLeft(previewHeader);
        expect(previewPos.dx, greaterThan(appearancePos.dx));

        expect(find.byType(LyricsKaraokeLine), findsNWidgets(2));

        await tester.tap(find.text('单行显示'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.singleLine, isTrue);
        expect(find.byType(LyricsKaraokeLine), findsOneWidget);

        final fontSlider = tester.widget<Slider>(
          find.descendant(
            of: find.byKey(const Key('slider_font_size')),
            matching: find.byType(Slider),
          ),
        );
        fontSlider.onChanged?.call(32.0);
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.fontSize, closeTo(32.0, 0.01));

        await tester.tap(find.byKey(const Key('color_field_歌词颜色')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('color_歌词颜色_ffff69b4')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.unplayedTextColor, 0xFFFF69B4);
      },
    );

    testWidgets(
      'narrow layout renders preview card at top before appearance section',
      (tester) async {
        await pumpSettingsPage(tester, size: const Size(400, 800));

        final appearanceHeader = find.text('外观');
        final previewHeader = find.text('效果预览');
        expect(appearanceHeader, findsOneWidget);
        expect(previewHeader, findsOneWidget);

        final appearancePos = tester.getTopLeft(appearanceHeader);
        final previewPos = tester.getTopLeft(previewHeader);
        expect(previewPos.dy, lessThan(appearancePos.dy));

        await tester.tap(find.text('双行显示'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.singleLine, isFalse);
        expect(find.byType(LyricsKaraokeLine), findsNWidgets(2));

        final fontSlider = tester.widget<Slider>(
          find.descendant(
            of: find.byKey(const Key('slider_font_size')),
            matching: find.byType(Slider),
          ),
        );
        fontSlider.onChanged?.call(30.0);
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.fontSize, closeTo(30.0, 0.01));

        await tester.ensureVisible(find.byKey(const Key('color_field_歌词颜色')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('color_field_歌词颜色')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('color_歌词颜色_ffff69b4')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.unplayedTextColor, 0xFFFF69B4);
      },
    );

    testWidgets(
      'dual line preview uses unified fontSize * 0.82 and bold weight for second line',
      (tester) async {
        await pumpSettingsPage(tester);

        await tester.tap(find.text('双行显示'));
        await tester.pumpAndSettle();

        final lines = tester
            .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
            .toList();
        expect(lines.length, 2);

        final secondLine = lines[1];
        expect(secondLine.text, '让音乐更自由');
        expect(
          secondLine.fontSize,
          closeTo(player.desktopLyricsSettings.fontSize * 0.82, 0.01),
        );
        expect(secondLine.fontWeight, FontWeight.bold);
      },
    );

    testWidgets(
      'mobile form factor renders three-way alignment, no split, preview matches',
      (tester) async {
        debugDesktopFormFactorOverride = false;
        addTearDown(() {
          debugDesktopFormFactorOverride = null;
        });
        await pumpSettingsPage(tester);

        expect(find.text('对齐方式'), findsOneWidget);
        expect(find.text('居中'), findsOneWidget);
        expect(find.text('左对齐'), findsOneWidget);
        expect(find.text('右对齐'), findsOneWidget);
        expect(find.text('左右分离'), findsNothing);

        var alignmentSelector = tester.widget<SegmentedButton<String>>(
          find.byType(SegmentedButton<String>),
        );
        expect(alignmentSelector.selected, {DesktopLyricsAlignment.left});
        var lines = tester
            .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
            .toList();
        expect(lines.length, 2);
        expect(lines.first.alignment, TextAlign.left);

        await tester.tap(find.text('居中'));
        await tester.pumpAndSettle();
        expect(
          player.desktopLyricsSettings.alignment,
          DesktopLyricsAlignment.center,
        );
        lines = tester
            .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
            .toList();
        expect(lines.first.alignment, TextAlign.center);
        expect(lines[1].alignment, TextAlign.center);

        await tester.tap(find.text('右对齐'));
        await tester.pumpAndSettle();
        expect(
          player.desktopLyricsSettings.alignment,
          DesktopLyricsAlignment.right,
        );
        lines = tester
            .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
            .toList();
        expect(lines.first.alignment, TextAlign.right);
        expect(lines[1].alignment, TextAlign.right);

        expect(find.text('显示行数'), findsOneWidget);
        expect(find.text('单行显示'), findsOneWidget);
        expect(find.text('双行显示'), findsOneWidget);
        expect(find.text('字体大小'), findsOneWidget);
        expect(find.text('文字透明度'), findsOneWidget);
        expect(find.text('背景透明度'), findsOneWidget);
        expect(find.text('背景颜色'), findsOneWidget);
        expect(find.text('歌词配色'), findsOneWidget);
        expect(find.text('歌词颜色'), findsOneWidget);
        expect(find.text('高亮颜色'), findsOneWidget);
        expect(find.text('锁定位置'), findsOneWidget);
        expect(find.text('触摸穿透'), findsOneWidget);

        await tester.tap(find.text('单行显示'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.singleLine, isTrue);
        expect(find.text('让音乐更自由'), findsNothing);
        await tester.tap(find.text('双行显示'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.singleLine, isFalse);
        expect(find.text('让音乐更自由'), findsWidgets);
      },
    );

    testWidgets(
      'mobile line-count toggle keeps stored split rendered as left (no center jump)',
      (tester) async {
        debugDesktopFormFactorOverride = false;
        addTearDown(() {
          debugDesktopFormFactorOverride = null;
        });
        await pumpSettingsPage(tester);

        expect(
          player.desktopLyricsSettings.alignment,
          DesktopLyricsAlignment.split,
        );

        await tester.tap(find.text('单行显示'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.singleLine, isTrue);
        expect(
          player.desktopLyricsSettings.alignment,
          DesktopLyricsAlignment.split,
          reason: '移动端切单行不能把存量 split 改写成 center',
        );
        var alignmentSelector = tester.widget<SegmentedButton<String>>(
          find.byType(SegmentedButton<String>),
        );
        expect(alignmentSelector.selected, {DesktopLyricsAlignment.left});

        await tester.tap(find.text('双行显示'));
        await tester.pumpAndSettle();
        expect(player.desktopLyricsSettings.singleLine, isFalse);
        expect(
          player.desktopLyricsSettings.alignment,
          DesktopLyricsAlignment.split,
        );
        alignmentSelector = tester.widget<SegmentedButton<String>>(
          find.byType(SegmentedButton<String>),
        );
        expect(alignmentSelector.selected, {DesktopLyricsAlignment.left});
      },
    );

    testWidgets('mobile: 「显示翻译」开关落盘 showTranslation，预览在当前句下方插入译文（issue #36）', (
      tester,
    ) async {
      debugDesktopFormFactorOverride = false;
      addTearDown(() {
        debugDesktopFormFactorOverride = null;
      });
      await pumpSettingsPage(tester);

      Finder translationSwitch() => find.descendant(
        of: find.byKey(const Key('switch_show_translation')),
        matching: find.byType(Switch),
      );
      List<String> previewTexts() => tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .map((line) => line.text)
          .toList();

      expect(find.text('显示翻译'), findsOneWidget);
      expect(find.text('Listen to what I want to hear'), findsNothing);

      expect(previewTexts(), ['CoolQuack 听我想听', '让音乐更自由']);

      await tester.tap(translationSwitch());
      await tester.pumpAndSettle();
      expect(player.desktopLyricsSettings.showTranslation, isTrue);
      expect(player.updatedSettingsList.last.showTranslation, isTrue);
      expect(previewTexts(), [
        'CoolQuack 听我想听',
        'Listen to what I want to hear',
        '让音乐更自由',
      ]);

      final translation = tester
          .widgetList<LyricsKaraokeLine>(find.byType(LyricsKaraokeLine))
          .firstWhere((line) => line.text == 'Listen to what I want to hear');
      expect(translation.unplayedColor.a, 1.0);
      expect(
        translation.textOpacity,
        closeTo(player.desktopLyricsSettings.textOpacity * 0.65, 0.0001),
      );

      await tester.tap(find.text('单行显示'));
      await tester.pumpAndSettle();
      expect(previewTexts(), [
        'CoolQuack 听我想听',
        'Listen to what I want to hear',
      ]);

      await tester.tap(translationSwitch());
      await tester.pumpAndSettle();
      expect(player.desktopLyricsSettings.showTranslation, isFalse);
      expect(previewTexts(), ['CoolQuack 听我想听']);
    });

    testWidgets('mobile: 「恢复默认」把显示翻译一并还原（与显示行数同属外观）', (tester) async {
      debugDesktopFormFactorOverride = false;
      addTearDown(() {
        debugDesktopFormFactorOverride = null;
      });
      await player.updateDesktopLyricsSettings(
        player.desktopLyricsSettings.copyWith(showTranslation: true),
      );
      await pumpSettingsPage(tester);

      await tester.tap(find.text('恢复默认'));

      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(player.updatedSettingsList.last.showTranslation, isFalse);
    });

    testWidgets('desktop: 不提供「显示翻译」开关，残留的 true 也不让预览画译文（PC 悬浮窗不渲染翻译）', (
      tester,
    ) async {
      await player.updateDesktopLyricsSettings(
        player.desktopLyricsSettings.copyWith(showTranslation: true),
      );
      await pumpSettingsPage(tester);

      expect(find.text('显示翻译'), findsNothing);
      expect(find.byKey(const Key('switch_show_translation')), findsNothing);
      expect(find.text('Listen to what I want to hear'), findsNothing);
      expect(find.byType(LyricsKaraokeLine), findsNWidgets(2));
    });
  });
}
