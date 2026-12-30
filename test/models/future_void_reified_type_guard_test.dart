import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _expressionBodiedWait = RegExp(
  r'Future<void>\s+(?:get\s+)?\w+\s*(?:\([^)]*\))?\s*=>\s*Future\.wait\b',
);

void main() {
  test('lib 下不得出现 `Future<void> x => Future.wait(...)` 式写法', () {
    final lib = Directory('lib');
    expect(
      lib.existsSync(),
      isTrue,
      reason: '测试须在包根目录运行（flutter test 的默认工作目录）',
    );

    final offenders = <String>[];
    for (final entity in lib.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];

        if (line.trimLeft().startsWith('//')) continue;
        if (_expressionBodiedWait.hasMatch(line)) {
          offenders.add('${entity.path}:${i + 1}  ${line.trim()}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          '这些成员的声明类型是 Future<void>，但表达式体返回的是 '
          'Future<List<void>>/Future<其他非 void>：void 是 top type，能静默赋给 '
          'Future<void>，可一旦调用方写 `.timeout(.., onTimeout: () {})`，'
          '运行期就会因 reified 泛型实参不符抛 TypeError（issue #41 开机自启'
          '全灭）。请改成 async 包一层：\n'
          '  Future<void> foo() async { await Future.wait<void>([...]); }\n'
          '命中：\n${offenders.join('\n')}',
    );
  });
}
