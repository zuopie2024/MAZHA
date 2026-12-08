import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/catvod/quark_pan.dart';
import 'package:m3_catvod/ui/expressive/expressive_haptics.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';
import 'package:m3_catvod/ui/icons/glyph_icon.dart';
import 'package:m3_catvod/ui/widgets/glass.dart';
import 'package:m3_catvod/ui/expressive/expressive_buttons.dart';
import 'package:m3_catvod/ui/expressive/expressive_progress.dart';
import 'package:m3_catvod/ui/expressive/expressive_feedback.dart';
import 'package:m3_catvod/ui/typography.dart';

/// 夸克网盘网页登录：走官方登录页（扫码/手机号都行），登录后由原生侧读 cookie。
///
/// 自绘二维码为什么不行：`su.quark.cn` 的确认页要调
/// `loginWithKpsAndQrcodeToken`，参数里的 `kps_wg/sign_wg/vcode` 只能由夸克 App
/// 注入，第三方页面拿不到 → 确认必回「登录请求已过期」。网页登录拿 `__puus`
/// 这套 cookie 才是稳定路径。
class PanWebLoginView extends StatefulWidget {
  const PanWebLoginView({super.key, this.embedded = true});

  final bool embedded;

  @override
  State<PanWebLoginView> createState() => _PanWebLoginViewState();
}

class _PanWebLoginViewState extends State<PanWebLoginView> {
  static const String _home = 'https://pan.quark.cn/';
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  late final WebViewController _web;
  int _progress = 0;
  String _cookie = '';
  String _hint = '在下面登录夸克账号（扫码或手机号都行）';

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        // 桌面 UA：手机版落地页只有「立即下载」，桌面版才有扫码/账号登录面板。
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) => setState(() => _progress = p),
          onPageFinished: (String url) => unawaited(_readCookies()),
        ),
      )
      ..loadRequest(Uri.parse(_home));
  }

  bool get _ready => _cookie.contains('__pus') || _cookie.contains('__puus');

  Future<void> _readCookies() async {
    try {
      final String? raw = await _cookies.invokeMethod<String>(
        'get',
        <String, String>{'url': _home},
      );
      final String joined = raw ?? '';
      if (!mounted) return;
      setState(() {
        _cookie = joined;
        _hint = _ready ? '已检测到登录态，点下面按钮完成' : '还没有登录态，请先登录';
      });
      final List<String> names = joined
          .split(';')
          .map((String e) => e.split('=').first.trim())
          .where((String e) => e.isNotEmpty)
          .toList();
      debugPrint('QUARKWEB cookies=${names.join(',')}');
    } catch (e) {
      debugPrint('QUARKWEB read failed: $e');
    }
  }

  Future<void> _finish() async {
    // 先确认网页内的 fetch 能不能直接拿到会话（能的话就走 JS 桥，不靠 cookie 搬运）。
    try {
      final Object r = await _web.runJavaScriptReturningResult(
        "(function(){try{var x=new XMLHttpRequest();"
        "x.open('GET','https://drive-pc.quark.cn/1/clouddrive/member?pr=ucpro&fr=pc',false);"
        "x.withCredentials=true;x.send(null);"
        "return 'JSPROBE '+x.status+' '+String(x.responseText).slice(0,140);}"
        "catch(e){return 'JSPROBE err '+e;}})()",
      );
      debugPrint('QUARKWEB jsprobe=$r');
    } catch (e) {
      debugPrint('QUARKWEB jsprobe failed: $e');
    }
    // 先走一遍网盘列表页：drive 接口只有在网盘页跑过一次后才会种下会话 cookie `__puus`。
    if (_cookie.contains('__pus') && !_cookie.contains('__puus')) {
      debugPrint('QUARKWEB hop to /list for __puus');
      await _web.loadRequest(Uri.parse('https://pan.quark.cn/list'));
      await Future<void>.delayed(const Duration(seconds: 6));
      await _readCookies();
    }
    await _readCookies();
    if (!_ready) {
      if (!mounted) return;
      ExpressiveFeedback.info(context, '还没读到登录态，请先在网页里登录');
      return;
    }
    await QuarkCredential.save(_cookie);
    ExpressiveHaptics.success();
    debugPrint('QUARKWEB saved cookieLen=${_cookie.length}');
    if (!mounted) return;
    if (widget.embedded) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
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
                      '夸克网盘登录',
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
            ),
            if (_progress < 100)
              ExpressiveLinearProgress(
                value: (_progress <= 0 ? 0 : _progress / 100).toDouble(),
                height: 2,
              ),
            Expanded(child: WebViewWidget(controller: _web)),
            Container(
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
                      onPressed: () =>
                          unawaited(_ready ? _finish() : _readCookies()),
                      icon: GlyphIcon(
                        _ready ? AppGlyphs.check : AppGlyphs.refresh,
                        size: 18,
                      ),
                      label: _ready ? '完成登录' : '检测登录状态',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
