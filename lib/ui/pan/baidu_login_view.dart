import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/catvod/baidu_session.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 百度网盘登录：走官方网页（扫码 / 账号都行），登录后由原生侧读 cookie。
///
/// 与夸克网页登录的区别（这是本轮刻意加的）：
/// 夸克那边只要「看到 `__puus` 就算登录」，百度这边**必须再验一次**——
/// 拿 cookie 打 `/api/gettemplatevariable`，只有 `errno == 0` 才保存。
/// 原因：百度网页上很容易只拿到 `BAIDUID`（游客）就想保存，
/// 之后的 `playerContent` 会报 `errno -6`，用户看到的是「登录了但播不了」。
class BaiduLoginView extends StatefulWidget {
  const BaiduLoginView({super.key, this.embedded = true});

  final bool embedded;

  @override
  State<BaiduLoginView> createState() => _BaiduLoginViewState();
}

class _BaiduLoginViewState extends State<BaiduLoginView> {
  static const String _home = 'https://pan.baidu.com/';
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  late final WebViewController _web;
  int _progress = 0;
  String _cookie = '';
  String _hint = '在下面登录百度账号（扫码或账号密码都行）';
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
      ..loadRequest(Uri.parse(_home));
  }

  bool get _ready => BaiduCredential.isSessionCookie(_cookie);

  Future<void> _readCookies() async {
    try {
      final String? raw = await _cookies.invokeMethod<String>(
        'get',
        <String, String>{'url': _home},
      );
      final String joined = raw ?? '';
      if (!mounted) {
        return;
      }
      setState(() {
        _cookie = joined;
        _hint = _ready ? '已检测到 BDUSS，点下面按钮校验并保存' : '还没有登录态，请先登录';
      });
    } catch (e) {
      debugPrint('BAIDUWEB read failed: $e');
    }
  }

  Future<void> _finish() async {
    if (_busy) {
      return;
    }
    setState(() {
      _busy = true;
      _hint = '正在向百度校验登录态…';
    });
    final BaiduSessionResult result = await refreshBaiduSession(_cookie);
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    switch (result.valid) {
      case true:
        await BaiduCredential().save(result.cookie);
        ExpressiveHaptics.success();
        if (!mounted) {
          return;
        }
        if (widget.embedded) {
          Navigator.of(context).pop(true);
        }
      case false:
        setState(() => _hint = '百度说这个会话未登录（errno -6），请重新登录后再试');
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
              '百度网盘登录',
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
    // 嵌入抽屉时**不能**用 Scaffold + Expanded：底部面板给的是松高约束，
    // Expanded 会分到 0 高度，WebView 与页脚整个塌掉（真机实测：抽屉里只剩标题）。
    // 嵌入态用「定高 + 内部 Expanded」：整体 430dp，网页区吃剩余，页脚永远可见。
    if (widget.embedded) {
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
