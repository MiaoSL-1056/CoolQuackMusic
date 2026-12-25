import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/ui/pages/about_page.dart';

/// 关于页更新日志只铺较新版本（见 ChangelogVersion.oldestShownVersion）：
/// update.md 保持全量历史，上屏时按 v1.31 截断。
void main() {
  const sample = '''
# 时音更新日志

## v1.35

> v1.34 因问题撤回未正式发布。

### 修复
- 最新一版的修复项

## v1.32

### 优化
- 中间版本

## v1.31
- 边界版本（含）

## v1.30
- 边界以下的第一个版本（不含）

## v1.2
- 更老的历史

## v0.9
- 最早的一版
''';

  group('ChangelogVersion.parseForAbout', () {
    test('只保留 v1.31 及更新的版本，且顺序沿用原文（新版本在前）', () {
      final versions = ChangelogVersion.parseForAbout(sample);

      expect(versions.map((v) => v.version).toList(), [
        'v1.35',
        'v1.32',
        'v1.31',
      ]);
      // 条目仍然照常解析（截断不影响每版内容）。
      expect(versions.first.lines, contains('最新一版的修复项'));
    });

    test('边界严格：v1.30 被截掉、v1.31 保留', () {
      final kept = ChangelogVersion.parseForAbout(
        sample,
      ).map((v) => v.version).toList();

      expect(kept, contains('v1.31'));
      expect(kept, isNot(contains('v1.30')));
      expect(kept, isNot(contains('v0.9')));
    });

    test('版本号按段比较，不做字符串比较（v1.40.0 > v1.31）', () {
      final versions = ChangelogVersion.parseForAbout('''
## v1.40.0
- 十位小版本
## v1.31
- 边界
## v1.9.0
- 老版本
''');

      expect(versions.map((v) => v.version).toList(), ['v1.40.0', 'v1.31']);
    });

    test('重置代括号后缀参与解析并视为新版本线', () {
      const content = '## v1.1.4(33)\n- 新版本\n## v1.31\n- 旧版本\n## v1.30\n- 更早';
      final versions = ChangelogVersion.parseForAbout(content);

      expect(versions.map((v) => v.version).toList(), ['v1.1.4(33)', 'v1.31']);
    });

    test('全量解析不受影响（update.md 里仍保留全部历史）', () {
      final all = ChangelogVersion.parse(sample);

      expect(all.map((v) => v.version).toList(), [
        'v1.35',
        'v1.32',
        'v1.31',
        'v1.30',
        'v1.2',
        'v0.9',
      ]);
    });

    test('真实 update.md：截断后最老一版就是 v1.31，且少于全量', () {
      final content = File('update.md').readAsStringSync();

      final all = ChangelogVersion.parse(content);
      final shown = ChangelogVersion.parseForAbout(content);

      expect(shown, isNotEmpty);
      expect(shown.first.version, all.first.version);
      expect(shown.last.version, ChangelogVersion.oldestShownVersion);
      expect(shown.length, lessThan(all.length));
    });
  });
}
