import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/audio_source/adapter/adapter_factory.dart';

const _aggregated = '''/*!
 * @name 聚合API接口 (CF)
 * @description v3
 */
let{request,on,send,version}=globalThis.lx;
on('request',()=>{});
''';

void main() {
  test('接受 /*! 头注释的洛雪脚本', () {
    expect(AdapterFactory.validate(_aggregated), isNull);
    expect(AdapterFactory.parseName(_aggregated), '聚合API接口 (CF)');
  });

  test('缺少 @name 仍拒绝', () {
    expect(AdapterFactory.validate('globalThis.lx; lx.on;'), isNotNull);
  });
}
