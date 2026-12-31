import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/ui/cool/cool_backdrop.dart';

void main() {
  test('全局背景的压图层在浅色模式是浅色而不是黑色', () {
    final light = coolBackdropScrimColor(Brightness.light, .35);
    final dark = coolBackdropScrimColor(Brightness.dark, .35);

    expect(light.computeLuminance(), greaterThan(.5));
    expect(dark, Colors.black.withValues(alpha: .65));
  });
}
