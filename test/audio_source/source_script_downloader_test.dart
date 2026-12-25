import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shiyin_music/audio_source/ui/source_script_downloader.dart';

void main() {
  group('buildSourceScriptMirrors', () {
    test('旧 gitmirror 链接归一化为 raw.githubusercontent.com 并补充 jsDelivr', () {
      final mirrors = buildSourceScriptMirrors(
        'https://raw.gitmirror.com/demo/source/main/plugins/example.js',
      );

      expect(mirrors, hasLength(2));
      expect(mirrors.first.host, 'raw.githubusercontent.com');
      expect(mirrors.first.path, '/demo/source/main/plugins/example.js');
      expect(
        mirrors.last.toString(),
        contains('cdn.jsdelivr.net/gh/demo/source@main/plugins/example.js'),
      );
      expect(mirrors.any((uri) => uri.host.contains('gitmirror')), isFalse);
    });

    test('GitHub raw 链接保留原地址并增加 jsDelivr', () {
      final mirrors = buildSourceScriptMirrors(
        'https://raw.githubusercontent.com/demo/source/main/plugin.js',
      );

      expect(mirrors.first.host, 'raw.githubusercontent.com');
      expect(mirrors.last.host, 'cdn.jsdelivr.net');
    });

    test('其他来源只保留原始地址', () {
      final mirrors = buildSourceScriptMirrors(
        'https://example.com/plugins/source.js',
      );

      expect(mirrors.map((uri) => uri.toString()), [
        'https://example.com/plugins/source.js',
      ]);
    });

    test('拒绝非法协议与空主机', () {
      expect(
        () => buildSourceScriptMirrors('ftp://example.com/source.js'),
        throwsFormatException,
      );
      expect(
        () => buildSourceScriptMirrors('not-a-url'),
        throwsFormatException,
      );
    });
  });

  group('downloadSourceScript', () {
    test('主镜像失败后自动切换到 jsDelivr', () async {
      final attempted = <String>[];
      final script = await downloadSourceScript(
        'https://raw.gitmirror.com/demo/source/main/plugin.js',
        fetch: (uri) async {
          attempted.add(uri.toString());
          if (uri.host == 'raw.githubusercontent.com') {
            throw const SocketException('Failed host lookup');
          }
          return 'console.log("ok")';
        },
      );

      expect(script, 'console.log("ok")');
      expect(attempted, hasLength(2));
      expect(attempted.first, contains('raw.githubusercontent.com'));
      expect(attempted.last, contains('cdn.jsdelivr.net'));
    });

    test('所有镜像失败时聚合每个来源的可读原因', () async {
      await expectLater(
        downloadSourceScript(
          'https://raw.githubusercontent.com/demo/source/main/plugin.js',
          fetch: (uri) async {
            if (uri.host == 'raw.githubusercontent.com') {
              throw const SocketException('Failed host lookup');
            }
            throw const HttpException('HTTP 503');
          },
        ),
        throwsA(
          isA<SourceScriptDownloadException>().having(
            (error) => error.toString(),
            'toString()',
            allOf(
              contains('raw.githubusercontent.com'),
              contains('网络连接失败'),
              contains('cdn.jsdelivr.net'),
              contains('HTTP 503'),
            ),
          ),
        ),
      );
    });
  });
}
