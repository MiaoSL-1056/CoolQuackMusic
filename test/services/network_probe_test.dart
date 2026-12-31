import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:coolquack_music/services/network_monitor.dart';

void main() {
  final monitor = NetworkMonitor.instance;

  tearDown(() {
    monitor.probeOverride = null;
  });

  test('注入实现返回 true → 探测判定为可达', () async {
    monitor.probeOverride = (_) async => true;
    expect(await monitor.probeInternet(), isTrue);
  });

  test('注入实现返回 false → 探测判定为不可达（隧道里仍探不到外网）', () async {
    monitor.probeOverride = (_) async => false;
    expect(await monitor.probeInternet(), isFalse);
  });

  test('注入实现抛异常 → 按不可达处理，异常不外泄', () async {
    monitor.probeOverride = (_) async => throw TimeoutException('隧道里探测超时');
    expect(
      await monitor.probeInternet(),
      isFalse,
      reason: '探测是尽力而为的旁路：异常必须被吞成 false，不能抛给 timer 回调',
    );

    monitor.probeOverride = (_) => throw const SocketExceptionStub();
    expect(await monitor.probeInternet(), isFalse);
  });

  test('注入实现收到调用方给的 timeout（watchdog 依赖默认 3s）', () async {
    Duration? seen;
    monitor.probeOverride = (timeout) async {
      seen = timeout;
      return true;
    };
    await monitor.probeInternet();
    expect(seen, const Duration(seconds: 3));

    await monitor.probeInternet(timeout: const Duration(milliseconds: 250));
    expect(seen, const Duration(milliseconds: 250));
  });

  test('真实探测：timeout 到点即返回 false，不挂住调用方', () async {
    monitor.probeOverride = null;
    final stopwatch = Stopwatch()..start();
    final reachable = await monitor.probeInternet(timeout: Duration.zero);
    stopwatch.stop();

    expect(
      stopwatch.elapsed,
      lessThan(const Duration(seconds: 2)),
      reason: 'timeout=0 必须立刻收敛；挂住就等于 watchdog 的 tick 卡死',
    );

    expect(reachable, isFalse);
  });
}

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();

  @override
  String toString() => 'SocketExceptionStub: 网络不可达';
}
