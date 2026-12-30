import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/cache_service.dart';
import '../../services/network_monitor.dart';

abstract class SwrSectionState<W extends StatefulWidget, T> extends State<W> {
  CacheService get cache;

  T? get cachedData;
  set cachedData(T? value);

  String get cacheKey;
  Duration get cacheTtl;

  T decodeCache(Map<String, dynamic> json);
  Map<String, dynamic> encodeCache(T data);

  bool hasContent(T data);

  Future<T> fetchData();

  bool get readyToFetch => true;

  Object? get dataOwnerToken => null;

  void onDataArrived(T data) {}

  void onManualRefreshStart() {}

  Future<void> restoreSidecarFromDisk() async {}

  void onSectionRestored() {}

  Future<void>? loadSidecar(int epoch) => null;

  Future<T>? _future;
  int _loadEpoch = 0;

  int _refreshSerial = 0;
  bool _silentRefreshing = false;
  bool _manualRefreshing = false;
  int _railResetEpoch = 0;
  StreamSubscription<void>? _networkRestoredSub;

  @protected
  Future<T>? get sectionFuture => _future;

  @protected
  bool get showRefreshEqualizer => _silentRefreshing || _manualRefreshing;

  @protected
  int get railResetEpoch => _railResetEpoch;

  @protected
  int get currentEpoch => _loadEpoch;

  @override
  void initState() {
    super.initState();
    final cached = cachedData;
    if (cached != null) {
      _future = Future.value(cached);
      onDataArrived(cached);
      onSectionRestored();
      _silentRefresh();
    } else {
      _initFromDiskOrNetwork();
    }

    _networkRestoredSub = NetworkMonitor.instance.onConnectivityRestored.listen(
      (_) => _silentRefresh(),
    );
  }

  @override
  void dispose() {
    _networkRestoredSub?.cancel();
    super.dispose();
  }

  Future<void> _initFromDiskOrNetwork() async {
    final epoch = ++_loadEpoch;

    final sidecarFuture = restoreSidecarFromDisk();
    try {
      final result = await cache.read<T>(
        cacheKey,
        decode: decodeCache,
        ttl: cacheTtl,
      );

      if (!mounted || epoch != _loadEpoch) return;
      if (result != null) {
        try {
          final data = result.data;
          if (hasContent(data)) {
            await _adoptRestoredData(data, sidecarFuture, epoch);
            return;
          }
        } catch (_) {}
      }
    } catch (_) {}
    if (!mounted || epoch != _loadEpoch) return;
    try {
      await sidecarFuture;
    } catch (_) {}
    if (!mounted || epoch != _loadEpoch) return;
    if (!readyToFetch) return;
    _startNetworkLoad(epoch);
  }

  Future<void> _adoptRestoredData(
    T data,
    Future<void> sidecarFuture,
    int epoch,
  ) async {
    cachedData = data;
    try {
      await sidecarFuture;
    } catch (_) {}

    if (!mounted || epoch != _loadEpoch) return;
    setState(() {
      _future = Future.value(data);
    });
    onSectionRestored();
    onDataArrived(data);
    _silentRefresh();
  }

  void _startNetworkLoad(int epoch) {
    final future = fetchData();

    final ownerToken = dataOwnerToken;
    _future = future;
    unawaited(_runSidecar(loadSidecar(epoch)));

    unawaited(
      future
          .then((data) {
            if (epoch == _loadEpoch &&
                dataOwnerToken == ownerToken &&
                hasContent(data)) {
              cachedData = data;
              unawaited(_persist(data));
              onDataArrived(data);
            }
          })
          .catchError((Object _) {}),
    );
    setState(() {});
  }

  Future<void> _silentRefresh() async {
    if (_silentRefreshing) return;

    if (_future == null && cachedData == null) return;
    final epoch = ++_loadEpoch;
    final serial = ++_refreshSerial;
    final ownerToken = dataOwnerToken;
    _silentRefreshing = true;

    if (mounted) setState(() {});
    try {
      final sidecarFuture = loadSidecar(epoch);
      final data = await fetchData();

      if (!mounted || epoch != _loadEpoch) return;
      if (dataOwnerToken != ownerToken) return;
      if (!hasContent(data)) return;
      cachedData = data;
      unawaited(_persist(data));
      setState(() {
        _future = Future.value(data);
      });
      onDataArrived(data);

      await _runSidecar(sidecarFuture);
    } catch (_) {
    } finally {
      if (serial == _refreshSerial) _silentRefreshing = false;

      if (mounted) setState(() {});
    }
  }

  static const _refreshWarmup = Duration(milliseconds: 100);

  Future<void> refresh() async {
    if (_manualRefreshing) {
      return;
    }
    final epoch = ++_loadEpoch;
    final serial = ++_refreshSerial;
    _manualRefreshing = true;

    setState(() {});
    await Future<void>.delayed(_refreshWarmup);
    if (!mounted) return;
    if (epoch != _loadEpoch) {
      if (serial == _refreshSerial) _manualRefreshing = false;
      setState(() {});
      return;
    }

    _railResetEpoch++;
    onManualRefreshStart();
    final sidecarFuture = loadSidecar(epoch);
    final future = fetchData();
    final ownerToken = dataOwnerToken;
    _future = future;
    setState(() {});
    try {
      final data = await future;

      if (mounted &&
          epoch == _loadEpoch &&
          dataOwnerToken == ownerToken &&
          hasContent(data)) {
        cachedData = data;
        unawaited(_persist(data));
        onDataArrived(data);
      }
    } catch (_) {}
    await _runSidecar(sidecarFuture);
    if (!mounted) return;

    if (serial == _refreshSerial) _manualRefreshing = false;
    setState(() {});
  }

  @protected
  void loadIfNeverLoaded() {
    if (!mounted || _future != null) return;
    _startNetworkLoad(++_loadEpoch);
  }

  @protected
  Future<void> revalidateSilently() => _silentRefresh();

  @protected
  void invalidateForIdentityChange() {
    _loadEpoch++;

    _silentRefreshing = false;
    _manualRefreshing = false;

    cachedData = null;

    _railResetEpoch++;
    if (!mounted) return;
    setState(() {
      _future = null;
    });
  }

  @protected
  Future<void> reloadForIdentityChange({bool skipDisk = false}) async {
    invalidateForIdentityChange();
    if (skipDisk) {
      if (!mounted) return;
      _startNetworkLoad(++_loadEpoch);
      return;
    }
    await _initFromDiskOrNetwork();
  }

  Future<void> _persist(T data) async {
    try {
      await cache.write(cacheKey, encodeCache(data));
    } catch (_) {}
  }

  Future<void> _runSidecar(Future<void>? sidecar) async {
    if (sidecar == null) return;
    try {
      await sidecar;
    } catch (_) {}
  }
}
