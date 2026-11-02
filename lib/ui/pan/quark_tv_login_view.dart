import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:m3_catvod/common/haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/loading.dart';

/// 夸克 TV（设备码）原生扫码登录。
///
/// 全程走原生：Kotlin 侧取码 / 轮询 / HTTPS 换 token / Keystore 加密落盘，
/// Dart 只负责把二维码画出来和把状态文案讲清楚。没有 WebView、没有浏览器。
class QuarkTvLoginView extends StatefulWidget {
  const QuarkTvLoginView({super.key, this.embedded = true});

  final bool embedded;

  @override
  State<QuarkTvLoginView> createState() => _QuarkTvLoginViewState();
}

class _QuarkTvLoginViewState extends State<QuarkTvLoginView> {
  static const MethodChannel _ch = MethodChannel('m3catvod/quark');

  String _queryToken = '';
  Uint8List? _qr;
  String _status = '正在获取二维码…';
  String _error = '';
  bool _busy = true;
  bool _finished = false;
  Timer? _poll;
  Timer? _ttl;
  int _sinceRenew = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _ttl?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _poll?.cancel();
    _ttl?.cancel();
    setState(() {
      _busy = true;
      _error = '';
      _status = '正在获取二维码…';
      _qr = null;
      _sinceRenew = 0;
    });
    try {
      final Map<dynamic, dynamic>? res =
          await _ch.invokeMapMethod<dynamic, dynamic>('startAuth');
      final String b64 = (res?['qrBase64'] as String?) ?? '';
      _queryToken = (res?['queryToken'] as String?) ?? '';
      if (b64.isEmpty || _queryToken.isEmpty) {
        setState(() {
          _busy = false;
          _error = '服务端没有返回二维码';
        });
        return;
      }
      setState(() {
        _qr = base64Decode(b64);
        _busy = false;
        _status = '用夸克 App 扫一扫，手机上点确认';
      });
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_tick()));
      // 二维码约 160 秒有效：只提示，不自己换码（换码会让正在扫的那张失效）。
      _ttl = Timer(const Duration(seconds: 150), () {
        if (mounted && !_finished) {
          setState(() => _status = '二维码快过期了，扫不动就点刷新');
        }
      });
    } on PlatformException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message ?? '取码失败';
      });
    }
  }

  Future<void> _tick() async {
    if (_finished || _queryToken.isEmpty) return;
    _sinceRenew += 2;
    try {
      final Map<dynamic, dynamic>? res =
          await _ch.invokeMapMethod<dynamic, dynamic>('poll', <String, dynamic>{
        'queryToken': _queryToken,
      });
      final String state = (res?['state'] as String?) ?? 'waiting';
      if (_finished || !mounted) return;
      switch (state) {
        case 'confirmed':
          await _exchange((res?['code'] as String?) ?? '');
          break;
        case 'expired':
          _poll?.cancel();
          setState(() => _status = '二维码已过期，正在换新码…');
          unawaited(_start());
          break;
        case 'waiting':
          if (_status.startsWith('正在换') || _sinceRenew % 30 == 0) {
            setState(() => _status = '用夸克 App 扫一扫，手机上点确认');
          }
          break;
        default:
          break;
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _status = '轮询异常：${e.message}');
    }
  }

  Future<void> _exchange(String code) async {
    _poll?.cancel();
    _ttl?.cancel();
    setState(() {
      _busy = true;
      _status = '已扫码，正在换取登录凭据…';
    });
    try {
      final Map<dynamic, dynamic>? res =
          await _ch.invokeMapMethod<dynamic, dynamic>('exchange', <String, dynamic>{
        'code': code,
      });
      final bool ok = (res?['ok'] as bool?) ?? false;
      if (!ok) {
        setState(() {
          _busy = false;
          _error = (res?['message'] as String?) ?? '换取凭据失败';
          _status = '登录失败';
        });
        return;
      }
      _finished = true;
      Haptics.success();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '登录成功';
      });
      await Future<void>.delayed(const Duration(milliseconds: 420));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on PlatformException catch (e) {
      setState(() {
        _busy = false;
        _error = e.message ?? '换取凭据失败';
      });
    }
  }

  void _cancel() {
    _poll?.cancel();
    _ttl?.cancel();
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: const Text('夸克网盘登录'),
        leading: IconButton(
          onPressed: _cancel,
          icon: GlyphIcon(AppGlyphs.arrowBack, size: 22, color: cs.onSurface),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _busy ? null : () => unawaited(_start()),
            child: const Text('刷新二维码'),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _qrFrame(cs),
              const SizedBox(height: 18),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.5,
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              if (_error.isNotEmpty) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _error,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: cs.error),
                ),
              ],
              const SizedBox(height: 22),
              Text(
                '扫码后在本机完成授权，凭据用 Android Keystore 加密保存在设备上。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: cs.outline),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qrFrame(ColorScheme cs) {
    final Uint8List? qr = _qr;
    return Container(
      width: 260,
      height: 260,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: qr == null
          ? Center(child: CommonCircleLoading.page())
          : Padding(
              padding: const EdgeInsets.all(10),
              child: Image.memory(qr, gaplessPlayback: true, filterQuality: FilterQuality.none),
            ),
    );
  }
}

/// 弹层入口：详情页点云盘线路 → 原生二维码。
Future<bool?> showQuarkTvLogin(BuildContext context) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (BuildContext ctx) => const QuarkTvLoginView(embedded: true),
    ),
  );
}
