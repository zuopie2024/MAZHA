import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/catvod/aliyun_web_login.dart';
import 'package:m3_catvod/l10n/app_strings.dart';

/// 阿里云盘「扫码登录」：装的是**官方登录页**，二维码由官方页面自己生成与轮询。
///
/// 边界（必须如实）：
///   · 不自绘二维码、不伪造状态——页面显示什么就是什么；
///   · 只从 Cookie **名字**判断网页是否已登录，不读值、不注入脚本改结果；
///   · 网页登录成功 ≠ 拿到 refresh_token。官方网页只下发 Cookie 会话，
///     换 refresh_token 需要已注册的 OAuth 应用；本页在检测到网页已登录后
///     给出明确阻断说明，并保留下方"高级"入口由用户自行导入令牌。
class AliyunQrLoginView extends StatefulWidget {
  const AliyunQrLoginView({super.key});

  @override
  State<AliyunQrLoginView> createState() => _AliyunQrLoginViewState();
}

class _AliyunQrLoginViewState extends State<AliyunQrLoginView> {
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  late final WebViewController _web;
  int _progress = 0;
  AliyunWebLoginPhase _phase = AliyunWebLoginPhase.loading;
  Set<String> _cookieNames = <String>{};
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
    final Set<String> names = AliyunWebLoginProbe.cookieNames(raw);
    final bool authorized = AliyunWebLoginProbe.looksAuthorized(raw);
    if (!mounted) return;
    setState(() {
      _cookieNames = names;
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
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_s.id('pan.qrLogin')),
        actions: <Widget>[
          IconButton(
            tooltip: _s.id('pan.qrReload'),
            onPressed: () => unawaited(_reload()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_progress < 100)
            LinearProgressIndicator(
              value: _progress <= 0 ? null : _progress / 100,
              minHeight: 2,
            ),
          Expanded(child: WebViewWidget(controller: _web)),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            color: cs.surfaceContainerHigh,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  _statusText(),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: _authorized ? cs.primary : cs.onSurfaceVariant,
                  ),
                ),
                if (_authorized) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    _s.id('pan.qrNoCredential'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => unawaited(_reload()),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: Text(_s.id('pan.qrReload')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextButton(
                        onPressed: () => Navigator.of(context).maybePop(
                          _authorized ? 'authorized' : null,
                        ),
                        child: Text(_s.id('pan.qrCancel')),
                      ),
                    ),
                  ],
                ),
                if (_cookieNames.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      // 只展示名字数量，不展示值。
                      'cookies: ${_cookieNames.length}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
              ],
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
