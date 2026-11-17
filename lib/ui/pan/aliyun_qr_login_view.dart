import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/catvod/aliyun_web_login.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';

/// 阿里云盘「扫码登录」：统一扫码外壳 + 官方登录页作为码区内容。
///
/// 二维码由官方页面自己生成与轮询，我们只做三件事：
///   · 把官方页裁到外壳的码区里（不缩放失真、不注入脚本）；
///   · 从 Cookie **名字**判断网页是否已登录（不读值、不改结果）；
///   · 登录后如实说明官方网页不下发 refresh_token，保留下方「高级」导入。
class AliyunQrLoginView extends StatefulWidget {
  const AliyunQrLoginView({super.key});

  @override
  State<AliyunQrLoginView> createState() => _AliyunQrLoginViewState();
}

class _AliyunQrLoginViewState extends State<AliyunQrLoginView> {
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  /// 官方页在这个逻辑画布里排版，外壳只露出二维码所在的那一块。
  static const double _canvas = 560;

  late final WebViewController _web;
  int _progress = 0;
  AliyunWebLoginPhase _phase = AliyunWebLoginPhase.loading;
  bool _authorized = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 14; SM-W9025) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageFinished: (String url) => unawaited(_inspect(url)),
        ),
      )
      ..loadRequest(Uri.parse(AliyunWebLoginProbe.loginUrl()));
  }

  AppStrings get _s => AppStrings.of(context);

  Future<void> _reload() async {
    setState(() {
      _phase = AliyunWebLoginPhase.loading;
      _authorized = false;
    });
    await _web.loadRequest(Uri.parse(AliyunWebLoginProbe.loginUrl()));
  }

  /// 只读取 Cookie 名字；值在本地就被丢弃，不进日志也不进状态。
  Future<void> _inspect(String url) async {
    String raw = '';
    try {
      raw = await _cookies.invokeMethod<String>(
            'get',
            <String, String>{'url': 'https://passport.aliyundrive.com/'},
          ) ??
          '';
    } on Object {
      raw = '';
    }
    final bool authorized = AliyunWebLoginProbe.looksAuthorized(raw);
    if (!mounted) return;
    setState(() {
      _authorized = authorized;
      _phase = authorized
          ? AliyunWebLoginPhase.authorized
          : AliyunWebLoginPhase.scanning;
    });
    debugPrint(
      'ALIYUNQR page=${Uri.parse(url).host} cookies=${AliyunWebLoginProbe.namesForLog(raw)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings s = _s;
    return PanQrLoginShell(
      title: s.id('pan.qrLogin'),
      status: _statusText(),
      error: _authorized ? s.id('pan.qrNoCredential') : '',
      finished: _authorized,
      refreshLabel: s.id('pan.qrReload'),
      onRefresh: () => unawaited(_reload()),
      onClose: () =>
          Navigator.of(context).maybePop(_authorized ? 'authorized' : null),
      qrChild: _viewport(s),
    );
  }

  /// 官方页只露出二维码那一块：固定逻辑画布 + 裁切窗口，
  /// 缩放为 1:1（不拉伸），标题栏与「短信/账号登录」标签在窗口外。
  Widget _viewport(AppStrings s) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // 官方页按 560×560 排版；只平移窗口对准二维码（不缩放平台视图，
          // 避免 AndroidView 缩放裁剪异常），标题栏与登录标签留在窗口外。
          Transform.translate(
            offset: const Offset(-143, -62),
            child: OverflowBox(
              alignment: Alignment.topLeft,
              maxWidth: _canvas,
              maxHeight: _canvas,
              child: SizedBox(
                width: _canvas,
                height: _canvas,
                child: WebViewWidget(controller: _web),
              ),
            ),
          ),
          if (_progress < 100)
            Align(
              alignment: Alignment.bottomCenter,
              child: LinearProgressIndicator(
                value: _progress <= 0 ? null : _progress / 100,
                minHeight: 2,
              ),
            ),
        ],
      ),
    );
  }

  String _statusText() {
    switch (_phase) {
      case AliyunWebLoginPhase.loading:
        return _s.id('pan.qrWaiting');
      case AliyunWebLoginPhase.scanning:
        return _s.id('pan.qrScanHint');
      case AliyunWebLoginPhase.authorized:
        return _s.id('pan.qrWebLoggedIn');
      case AliyunWebLoginPhase.blocked:
        return _s.id('pan.qrNoCredential');
    }
  }
}
