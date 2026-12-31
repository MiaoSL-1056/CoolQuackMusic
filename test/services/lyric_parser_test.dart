import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/music_api.dart';

void main() {
  group('KRC language 空行占位与音译逐词空格（上游用例）', () {
    test('空数组行保留占位，翻译/音译按原始行号逐行对齐', () {
      final languageJson = {
        'content': [
          {
            'type': 1,
            'lyricContent': [
              <String>[],
              ['第一句翻译'],
              [''],
              ['第三句翻译'],
            ],
          },
          {
            'type': 0,
            'lyricContent': [
              <String>[],
              ['Day ', 'by ', 'day ', 'u', 'n', 'za', 'ri'],
              [' '],
              ['sa ', 'yo', 'na', 'ra'],
            ],
          },
        ],
      };
      final krc =
          '''
[language:${_encodeLanguage(languageJson)}]
[0,1000]<0,500,0>作词：测试
[1000,2000]<0,500,0>Day by day うんざり
[3000,1500]<0,500,0>(I say I say my heaven)
[4500,2000]<0,500,0>さよなら
''';

      final parsed = parseLyrics(krc);
      expect(parsed.length, 4);
      expect(parsed[0].translation, isNull);
      expect(parsed[0].romanization, isNull);
      expect(parsed[1].translation, '第一句翻译');
      expect(parsed[1].romanization, 'Day by day unzari');
      expect(parsed[2].translation, isNull);
      expect(parsed[2].romanization, isNull);
      expect(parsed[3].translation, '第三句翻译');
      expect(parsed[3].romanization, 'sa yonara');
    });
  });

  group('KRC 原始行号直接索引', () {
    test('原始 KRC 行有空文本（纯音乐段标记）时，后续翻译/音译不错位', () {
      final languageJson = {
        'content': [
          {
            'type': 1,
            'lyricContent': [
              <String>[],
              ['译文一'],
              ['纯音乐段占位'],
              ['译文四'],
            ],
          },
          {
            'type': 0,
            'lyricContent': [
              <String>[],
              ['roman one'],
              ['roman placeholder'],
              ['roman four'],
            ],
          },
        ],
      };
      final krc =
          '''
[language:${_encodeLanguage(languageJson)}]
[0,1000]<0,300,0>作词：测试
[1000,1000]<0,500,0>第一句歌词
[3000,1000]
[4000,1000]<0,500,0>第四句歌词
''';

      final parsed = parseLyrics(krc);
      expect(parsed.length, 3);
      expect(parsed[0].text, '作词：测试');
      expect(parsed[1].text, '第一句歌词');
      expect(parsed[2].text, '第四句歌词');

      expect(parsed[0].translation, isNull);
      expect(parsed[0].romanization, isNull);
      expect(parsed[1].translation, '译文一');
      expect(parsed[1].romanization, 'roman one');
      expect(parsed[2].translation, '译文四');
      expect(parsed[2].romanization, 'roman four');
    });
  });

  group('_parseKrcLanguageRow 空行/脏行行为（经 parseLyrics 入口）', () {
    test('多列脏行不当作定时行（只有 [数字, 文本] 双元素行才取时间）', () {
      final languageJson = {
        'content': [
          {
            'type': 1,
            'lyricContent': [
              [1000, '时间戳译文', '多余列'],
              ['索引译文'],
            ],
          },
        ],
      };
      final krc =
          '''
[language:${_encodeLanguage(languageJson)}]
[0,1000]<0,500,0>第一句
[2000,1000]<0,500,0>第二句
''';

      final parsed = parseLyrics(krc);
      expect(parsed.length, 2);

      expect(parsed[0].translation, '1000 时间戳译文 多余列');
      expect(parsed[1].translation, '索引译文');
    });

    test('[时间戳, 文本] 双元素行仍按时间挂载', () {
      final languageJson = {
        'content': [
          {
            'type': 1,
            'lyricContent': [
              [1000, '时间戳译文'],
              ['索引译文'],
            ],
          },
        ],
      };
      final krc =
          '''
[language:${_encodeLanguage(languageJson)}]
[1000,1000]<0,500,0>第一句
[4000,1000]<0,500,0>第二句
''';

      final parsed = parseLyrics(krc);
      expect(parsed.length, 2);
      expect(parsed[0].time, const Duration(milliseconds: 1000));
      expect(parsed[0].translation, '时间戳译文');
      expect(parsed[1].translation, '索引译文');
    });

    test('变体行数与原始行数不一致时不启用直接索引，退回既有对齐', () {
      final languageJson = {
        'content': [
          {
            'type': 1,
            'lyricContent': [
              ['唯一译文'],
            ],
          },
        ],
      };
      final krc =
          '''
[language:${_encodeLanguage(languageJson)}]
[0,1000]<0,500,0>第一句
[2000,1000]<0,500,0>第二句
''';

      final parsed = parseLyrics(krc);
      expect(parsed.length, 2);
      expect(parsed[0].translation, isNull);
      expect(parsed[1].translation, '唯一译文');
    });
  });

  group('LRC 路径回归', () {
    test('同时间戳的原文+翻译仍合并到同一行', () {
      final parsed = parseLyrics('''
[00:01.00]原文
[00:01.00]翻译
[00:02.00]第二句
''');
      expect(parsed.length, 2);
      expect(parsed[0].text, '原文');
      expect(parsed[0].translation, '翻译');
      expect(parsed[1].text, '第二句');
      expect(parsed[1].translation, isNull);
    });
  });
}

String _encodeLanguage(Map<String, Object?> json) {
  return base64.encode(utf8.encode(jsonEncode(json)));
}
