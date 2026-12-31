import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/config/app_config.dart';
import 'package:coolquack_music/models/app_version.dart';

void main() {
  test('semverToCode 与发布流程公式一致：2.5.1 → 2005001', () {
    expect(semverToCode('2.5.1'), 2005001);
    expect(semverToCode('2.4.2'), 2004002);
    expect(semverToCode('v2.5.1'), 2005001);
  });

  test('semverToCode 单调：版本越大 code 越大', () {
    expect(semverToCode('2.4.2'), lessThan(semverToCode('2.5.1')));
    expect(semverToCode('2.5.1'), lessThan(semverToCode('2.5.2')));
    expect(semverToCode('2.5.1'), lessThan(semverToCode('3.0.0')));
  });

  test('minor 达两位数仍单调（旧口径的进位冲突回归）', () {
    expect(semverToCode('2.9.9'), lessThan(semverToCode('2.10.0')));
    expect(semverToCode('2.10.0'), lessThan(semverToCode('2.11.0')));
    expect(semverToCode('2.10.0'), lessThan(semverToCode('3.0.0')));
    expect(semverToCode('2.10.0'), isNot(semverToCode('3.0.0')));
  });

  test('新口径 code 恒大于旧口径 code', () {
    int legacyCode(String v) {
      final p = v
          .replaceFirst(RegExp(r'^v'), '')
          .split('.')
          .map(int.parse)
          .toList();
      return p[0] * 100 + p[1] * 10 + p[2];
    }

    expect(semverToCode('2.5.2'), greaterThan(legacyCode('2.5.1')));
    expect(semverToCode('2.5.1'), greaterThan(legacyCode('2.9.9')));
  });

  test('同版本 GitHub 信息不判为更新（口径分叉回归）', () {
    final fromGithub = AppVersionInfo.fromGitHubRelease({
      'tag_name': 'v${AppConfig.appVersionSemver}',
      'body': '',
      'assets': [],
    });
    expect(fromGithub.isNewerThanCurrent, isFalse);
  });

  test('高版本 GitHub 仍判为更新', () {
    final parts = AppConfig.appVersionSemver.split('.');
    final patch = parts.length > 2 ? int.parse(parts[2]) : 0;
    final bumped = '${parts[0]}.${parts[1]}.${patch + 1}';
    final newer = AppVersionInfo.fromGitHubRelease({
      'tag_name': 'v$bumped',
      'body': '',
      'assets': [],
    });
    expect(newer.isNewerThanCurrent, isTrue);
  });
}
