import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 一次会话校验的结果：`valid == null` 表示没探清（网络/网关错误页）。
typedef CookieSessionCheck = Future<({String cookie, bool? valid})> Function(
  String cookie,
);

/// 通用「网页登录 + Cookie 校验」容器（百度、UC 共用同一套形态）。
///
/// 三条规矩（都是真机踩出来的）：
/// 1. 嵌入抽屉时**不能**用 `Scaffold + Expanded`：底部面板给松高约束，
///    `Expanded` 会分到 0 高度，网页区与页脚一起塌掉。
/// 2. 也不能给网页区写死高度：抽屉可用高度有限，写死会把页脚（校验按钮）顶出去。
///    正确做法是整体定高 + 网页区 `Expanded` 吃剩余。
/// 3. **先校验再保存**：网页一打开就会有访客 Cookie，直接存下来等于假登录。
class WebCookieLoginView extends StatefulWidget {
  const WebCookieLoginView({
    super.key,
    required this.title,
    required this.homeUrl,
    required this.cookieMarker,
    required this.check,
    required this.onAuthorized,
    this.embedded = true,
    this.loginHint = '在下面登录账号（扫码或账号密码都行）',
  });

  final String title;
  final String homeUrl;

  /// 登录态 Cookie 的特征串（百度 `BDUSS=`、UC `__puus=`）。
  final String cookieMarker;
  final CookieSessionCheck check;
  final Future<void> Function(String cookie) onAuthorized;
  final bool embedded;
  final String loginHint;

  @override
  State<WebCookieLoginView> createState() => _WebCookieLoginViewState();
}

class _WebCookieLoginViewState extends State<WebCookieLoginView> {
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  late final WebViewController _web;
  int _progress = 0;
  String _cookie = '';
  late String _hint = widget.loginHint;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/126.0.6478.61 Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) => setState(() => _progress = p),
          onPageFinished: (String url) => unawaited(_readCookies()),
        ),
      )
      ..loadRequest(Uri.parse(widget.homeUrl));
  }

  bool get _ready =>
      _cookie.contains(widget.cookieMarker) && _cookie.trim().length > 8;

  Future<void> _readCookies() async {
    try {
      final String? raw = await _cookies.invokeMethod<String>(
        'get',
        <String, String>{'url': widget.homeUrl},
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _cookie = raw ?? '';
        _hint = _ready ? '已检测到登录 Cookie，点下面按钮校验并保存' : '还没有登录态，请先登录';
      });
    } catch (e) {
      debugPrint('WEBCOOKIE read failed: $e');
    }
  }

  Future<void> _finish() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _hint = '正在校验登录态…';
    });
    ({String cookie, bool? valid}) result;
    try {
      result = await widget.check(_cookie);
    } catch (_) {
      result = (cookie: _cookie, valid: null);
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    switch (result.valid) {
      case true:
        await widget.onAuthorized(result.cookie);
        ExpressiveHaptics.success();
        if (!mounted) {
          return;
        }
        if (widget.embedded) {
          Navigator.of(context).pop(true);
        }
      case false:
        setState(() => _hint = '服务端说这个会话未登录，请重新登录后再试');
      case null:
        setState(() => _hint = '网络没通，校验结果未知；为了安全没有保存，请重试');
    }
  }

  Widget _header(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
      child: Row(
        children: <Widget>[
          GlassIconButton(
            glyph: AppGlyphs.arrowBack,
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              widget.title,
              style: AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(fontSize: 19),
            ),
          ),
          ExpressiveButton(
            variant: ExpressiveButtonVariant.text,
            onPressed: () => unawaited(_readCookies()),
            label: '检测登录',
          ),
        ],
      ),
    );
  }

  Widget _progressBar() {
    if (_progress >= 100) {
      return const SizedBox.shrink();
    }
    return ExpressiveLinearProgress(
      value: (_progress <= 0 ? 0 : _progress / 100).toDouble(),
      height: 2,
    );
  }

  Widget _footer(ColorScheme cs) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      color: cs.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _hint,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ExpressiveButton(
              variant: ExpressiveButtonVariant.filled,
              onPressed: _busy
                  ? null
                  : () => unawaited(_ready ? _finish() : _readCookies()),
              icon: GlyphIcon(
                _ready ? AppGlyphs.check : AppGlyphs.refresh,
                size: 18,
              ),
              label: _busy ? '校验中…' : (_ready ? '校验并保存' : '检测登录状态'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    if (widget.embedded) {
      // 抽屉可用高度有限（约 430dp）：整体定高，网页区吃剩余，页脚常驻。
      return LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double available = constraints.maxHeight;
          final double body = available.isFinite
              ? available.clamp(220.0, 430.0)
              : 430.0;
          return SizedBox(
            height: body,
            child: Column(
              children: <Widget>[
                _header(cs),
                _progressBar(),
                Expanded(child: WebViewWidget(controller: _web)),
                _footer(cs),
              ],
            ),
          );
        },
      );
    }
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _header(cs),
            _progressBar(),
            Expanded(child: WebViewWidget(controller: _web)),
            _footer(cs),
          ],
        ),
      ),
    );
  }
}
