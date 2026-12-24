import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';
import 'package:m3_catvod/ui/qr_code.dart';

/// 原生网盘二维码登录：夸克 / 阿里 / 百度 / UC / 115 共用一套状态机。
///
/// 二维码内容全部来自官方接口（文本或官方图片），不在 WebView 里截屏，
/// 也不把网页 Cookie 冒充 refresh_token。Provider 负责取码、轮询和凭据落盘，
/// 本组件只负责展示与在授权成功后把 `true` 交回给打开抽屉的一方。
class PanNativeQrLoginView extends ConsumerStatefulWidget {
  const PanNativeQrLoginView({
    super.key,
    required this.providerId,
    this.qrSize = 240,
  });

  final String providerId;
  final double qrSize;

  @override
  ConsumerState<PanNativeQrLoginView> createState() =>
      _PanNativeQrLoginViewState();
}

class _PanNativeQrLoginViewState extends ConsumerState<PanNativeQrLoginView> {
  PanQrProvider? _provider;
  PanQrChallenge? _challenge;
  Timer? _poll;
  Timer? _ttl;
  bool _busy = true;
  bool _finished = false;
  bool _authorizing = false;
  String _status = '正在获取二维码…';
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void didUpdateWidget(covariant PanNativeQrLoginView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providerId != widget.providerId) {
      _cancelCurrent();
      _resetState();
      _start();
    }
  }

  void _resetState() {
    _challenge = null;
    _finished = false;
    _authorizing = false;
    _busy = true;
    _error = '';
    _status = '正在获取二维码…';
  }

  Future<void> _start() async {
    _poll?.cancel();
    _ttl?.cancel();
    final PanQrRegistry registry = ref.read(panQrRegistryProvider);
    final PanQrProvider? provider = registry.byId(widget.providerId);
    if (provider == null || provider.engine != PanQrEngine.native) {
      setState(() {
        _busy = false;
        _provider = null;
        _status = '当前网盘没有可用的原生二维码协议';
        _error = '请刷新网盘账号后重试';
      });
      return;
    }
    _provider = provider;
    if (mounted) {
      setState(() {
        _busy = true;
        _finished = false;
        _error = '';
        _status = '正在获取二维码…';
        _challenge = null;
      });
    }
    try {
      final PanQrChallenge challenge = await provider.request();
      if (!mounted) return;
      if (!challenge.hasNativePayload) {
        setState(() {
          _busy = false;
          _status = '服务端没有返回二维码';
          _error = '请刷新二维码后重试';
        });
        return;
      }
      setState(() {
        _challenge = challenge;
        _busy = false;
        _status = '请使用${provider.label} App 扫描二维码';
      });
      _schedulePoll(challenge);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '获取二维码失败';
        _error = _describe(error);
      });
    }
  }

  void _schedulePoll(PanQrChallenge challenge) {
    _poll?.cancel();
    _ttl?.cancel();
    if (challenge.expiresAt > 0) {
      final int remaining =
          challenge.expiresAt - DateTime.now().millisecondsSinceEpoch;
      if (remaining > 0) {
        _ttl = Timer(Duration(milliseconds: remaining), () {
          if (!mounted || _finished) return;
          _poll?.cancel();
          setState(() {
            _busy = false;
            _status = '二维码已过期';
            _error = '请刷新二维码后重新扫码';
          });
        });
      }
    }
    _poll = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_pollOnce());
    });
  }

  Future<void> _pollOnce() async {
    final PanQrChallenge? challenge = _challenge;
    final PanQrProvider? provider = _provider;
    if (challenge == null ||
        provider == null ||
        _finished ||
        _authorizing ||
        !mounted) {
      return;
    }
    if (challenge.expiresAt > 0 &&
        DateTime.now().millisecondsSinceEpoch > challenge.expiresAt) {
      _poll?.cancel();
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '二维码已过期';
          _error = '请刷新二维码后重新扫码';
        });
      }
      return;
    }
    _authorizing = true;
    try {
      final PanQrUpdate update = await provider.poll(challenge);
      if (!mounted) return;
      switch (update.state) {
        case PanQrState.pending:
          setState(() => _busy = false);
          break;
        case PanQrState.scanned:
          setState(() {
            _busy = false;
            _error = '';
            _status = update.message.isEmpty ? '已扫码，请在手机上确认登录' : update.message;
          });
          break;
        case PanQrState.authorized:
          _poll?.cancel();
          _ttl?.cancel();
          _finished = true;
          setState(() {
            _busy = false;
            _error = '';
            _status = '登录成功，正在继续';
          });
          if (mounted) {
            Navigator.of(context).pop(true);
          }
          break;
        case PanQrState.expired:
          _poll?.cancel();
          setState(() {
            _busy = false;
            _status = '二维码已过期';
            _error = update.message.isEmpty ? '请刷新二维码后重新扫码' : update.message;
          });
          break;
        case PanQrState.cancelled:
          _poll?.cancel();
          setState(() {
            _busy = false;
            _status = '已取消登录';
            _error = '';
          });
          break;
        case PanQrState.failed:
          _poll?.cancel();
          setState(() {
            _busy = false;
            _status = '登录失败';
            _error = update.message.isEmpty ? '请刷新二维码后重试' : update.message;
          });
          break;
      }
    } catch (error) {
      _poll?.cancel();
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '登录失败';
          _error = _describe(error);
        });
      }
    } finally {
      _authorizing = false;
    }
  }

  String _describe(Object error) {
    final String text = error.toString();
    return text.length > 180 ? '${text.substring(0, 180)}…' : text;
  }

  void _cancelCurrent() {
    _poll?.cancel();
    _ttl?.cancel();
    final PanQrChallenge? challenge = _challenge;
    final PanQrProvider? provider = _provider;
    if (challenge != null && provider != null) {
      unawaited(provider.cancel(challenge));
    }
  }

  @override
  void dispose() {
    _cancelCurrent();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PanQrChallenge? challenge = _challenge;
    final Widget? qrChild = challenge == null || challenge.qrImageBytes != null
        ? null
        : QrCodeView(data: challenge.payload, size: widget.qrSize);
    return PanQrLoginBody(
      status: _status,
      error: _error,
      finished: _finished,
      busy: _busy,
      refreshLabel: '刷新二维码',
      onRefresh: _busy ? null : _start,
      qr: challenge?.qrImageBytes,
      qrChild: qrChild,
      qrSize: widget.qrSize,
      dense: true,
      footnote: '登录凭据只保存在本机安全存储；扫码成功后自动继续刚才的操作。',
    );
  }
}
