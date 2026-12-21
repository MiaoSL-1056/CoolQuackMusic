import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../hoilai/hoilai_source.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// 花濑音乐二维码登录页。
///
/// 取播放地址需要登录凭证（token / t1），未登录时 `/song/url`
/// 会返回「本次请求需要验证」。
class HoilaiLoginPage extends StatefulWidget {
  const HoilaiLoginPage({super.key});

  @override
  State<HoilaiLoginPage> createState() => _HoilaiLoginPageState();
}

class _HoilaiLoginPageState extends State<HoilaiLoginPage> {
  final _source = HoilaiSource();
  Timer? _timer;
  String? _key;
  Uint8List? _qrBytes;
  String _status = '正在获取二维码…';
  bool _done = false;
  bool _expired = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _source.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _status = '正在获取二维码…';
      _expired = false;
      _qrBytes = null;
    });
    try {
      final data = await _source.requestQr();
      final raw = data['qrcode_img']?.toString() ?? '';
      final base64Part = raw.contains(',') ? raw.split(',').last : raw;
      final bytes = base64Decode(base64Part);
      if (!mounted) return;
      setState(() {
        _key = data['qrcode']?.toString();
        _qrBytes = bytes;
        _status = '请使用酷狗音乐 App 扫码';
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() => _status = '二维码加载失败：$e');
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final key = _key;
      if (key == null || _done) return;
      try {
        final data = await _source.checkQr(key);
        if (!mounted) return;
        final status = data['status'];
        final token = data['token']?.toString() ?? '';
        if (token.isNotEmpty) {
          _done = true;
          _timer?.cancel();
          await HoilaiSource.saveAuth(newToken: token);
          try {
            await _source.refreshToken();
          } catch (_) {
            // t1 获取失败不阻塞登录；部分接口可能仍可工作。
          }
          if (!mounted) return;
          setState(() {
            _status = '登录成功';
          });
          await Future<void>.delayed(const Duration(milliseconds: 600));
          if (!mounted) return;
          Navigator.of(context).pop(true);
          return;
        }
        setState(() {
          _status = switch (status) {
            0 => '扫码成功，请在手机上确认',
            1 => '请使用酷狗音乐 App 扫码',
            800 => '二维码已过期，请刷新',
            801 => '等待扫码',
            802 => '等待确认',
            _ => '等待扫码（$status）',
          };
          _expired = status == 800;
        });
      } catch (_) {
        // 轮询异常忽略，等下一轮。
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('花濑音乐登录')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 220,
                height: 220,
                decoration: CqSquircleDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: _qrBytes == null
                    ? const Center(child: CircularProgressIndicator())
                    : Image.memory(_qrBytes!, fit: BoxFit.contain),
              ),
              const SizedBox(height: 16),
              Text(
                _status,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              if (_expired) ...[
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _load,
                  child: const Text('刷新二维码'),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                '登录用于获取花濑音乐的播放地址；\n未登录时该源只能搜索，无法播放。',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
