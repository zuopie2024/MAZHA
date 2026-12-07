import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:m3_catvod/catvod/aliyun_web_login.dart';
import 'package:m3_catvod/data/pan_qr_provider.dart';
import 'package:m3_catvod/data/pan_qr_wiring.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_drawer.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';
import 'package:m3_catvod/ui/icons/app_glyphs.dart';

/// 阿里云盘「扫码登录」入口：与夸克同一个抽屉容器，只是内容换成官方二维码。
Future<bool?> showAliyunQrLoginDrawer(BuildContext context) {
  final AppStrings s = AppStrings.of(context);
  return showPanQrLoginDrawer(
    context,
    title: s.id('pan.aliyun'),
    subtitle: s.id('pan.qrScanHint'),
    glyph: AppGlyphs.cloudSync,
    content: (BuildContext _) => const AliyunQrLoginDrawer(),
  );
}

/// 抽屉里的阿里云盘扫码内容。
///
/// 官方 WebView 只是**后台授权引擎**，从创建的第一帧起就以 1×1 不可见挂载，
/// 任何时刻都不会出现在界面上（不整页、不裁切、不用截图）：
///   1. 页面加载后，用只读 JS 把官方二维码节点的图像数据取出来
///      （`<img>` 取 `src`，`<canvas>` 取 `toDataURL`）；
///   2. 取到后由 MAZHA 的二维码舞台**原生绘制**；
///   3. 取不到就在原生舞台给明确错误与刷新，绝不把官方网页当兜底展示。
class AliyunQrLoginDrawer extends StatefulWidget {
  const AliyunQrLoginDrawer({super.key});

  @override
  State<AliyunQrLoginDrawer> createState() => _AliyunQrLoginDrawerState();
}

class _AliyunQrLoginDrawerState extends State<AliyunQrLoginDrawer> {
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  /// 与夸克同一个扫码接口：阿里这条是 `webAssistedQr` + `webView`，
  /// 授权仍由官方页面事件驱动，Provider 只做能力声明与凭据判定。
  PanQrProvider? _provider;
  PanQrChallenge? _challenge;
  bool _requested = false;

  /// 只读取官方二维码节点的图像数据：`<img>` 取 src，`<canvas>` 取 dataURL。
  /// 不写 DOM、不改样式、不触碰授权逻辑。
  static const String _extractJs = '''
(function(){
  try {
    var sels = ['#qrcode img','.qrcode img','img[src*="qrcode"]','#qrcode','canvas','.qrcode'];
    for (var i = 0; i < sels.length; i++) {
      var el = document.querySelector(sels[i]);
      if (!el) continue;
      if (el.tagName === 'IMG') {
        var src = el.currentSrc || el.src || '';
        if (src) return src;
      }
      if (el.tagName === 'CANVAS') {
        try { return el.toDataURL('image/png'); } catch (e) {}
      }
      var img = el.querySelector && el.querySelector('img');
      if (img && (img.currentSrc || img.src)) return img.currentSrc || img.src;
      var cv = el.querySelector && el.querySelector('canvas');
      if (cv) { try { return cv.toDataURL('image/png'); } catch (e) {} }
    }
  } catch (e) {}
  return '';
})()
''';

  late final WebViewController _web;
  AliyunWebLoginPhase _phase = AliyunWebLoginPhase.loading;
  bool _authorized = false;

  /// 原生绘制的二维码：字节（dataURL）或网络地址（官方图片 URL）。
  Uint8List? _qrBytes;
  String? _qrUrl;

  /// 后台页面取不到二维码数据：在原生舞台给明确错误，不展示官方网页顶替。
  bool _extractFailed = false;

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
          onPageFinished: (String url) {
            unawaited(_inspect(url));
            unawaited(_extract(attempt: 0));
          },
        ),
      )
      ..loadRequest(Uri.parse(AliyunWebLoginProbe.loginUrl()));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _provider ??= ProviderScope.containerOf(
      context,
      listen: false,
    ).read(aliyunQrProviderProvider);
    if (_requested) return;
    _requested = true;
    unawaited(_requestChallenge());
  }

  /// 只拿「这次授权会话」的凭据判定句柄；二维码仍由官方页面渲染。
  Future<void> _requestChallenge() async {
    try {
      final PanQrChallenge challenge = await _provider!.request();
      if (!mounted) return;
      _challenge = challenge;
    } on Object catch (e) {
      debugPrint('ALIYUNQR provider.request failed: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    final PanQrChallenge? challenge = _challenge;
    final PanQrProvider? provider = _provider;
    if (provider != null && challenge != null) {
      unawaited(provider.cancel(challenge));
    }
    // 关抽屉即让后台页停止轮询；控制器随 State 一起释放。
    try {
      unawaited(_web.loadRequest(Uri.parse('about:blank')));
    } on Object {
      // 控制器已释放时忽略。
    }
    super.dispose();
  }

  AppStrings get _s => AppStrings.of(context);

  Future<void> _reload() async {
    setState(() {
      _phase = AliyunWebLoginPhase.loading;
      _authorized = false;
      _qrBytes = null;
      _qrUrl = null;
      _extractFailed = false;
    });
    await _web.loadRequest(Uri.parse(AliyunWebLoginProbe.loginUrl()));
  }

  /// 代码生成后页面上才有二维码节点，取不到就隔一会儿重试几次。
  Future<void> _extract({required int attempt}) async {
    if (!mounted || _qrBytes != null || _qrUrl != null) return;
    String value = '';
    try {
      value = _unwrapJsString(await _web.runJavaScriptReturningResult(_extractJs));
    } on Object {
      value = '';
    }
    if (!mounted) return;
    if (value.startsWith('data:image')) {
      final int comma = value.indexOf(',');
      if (comma > 0) {
        try {
          final Uint8List bytes = base64Decode(value.substring(comma + 1));
          debugPrint('ALIYUNQR qr from canvas bytes=${bytes.length}');
          setState(() {
            _qrBytes = bytes;
            _extractFailed = false;
          });
          return;
        } on Object {
          // 落到下面的重试
        }
      }
    } else if (value.startsWith('http://') || value.startsWith('https://')) {
      debugPrint('ALIYUNQR qr from img url host=${Uri.parse(value).host}');
      setState(() {
        _qrUrl = value;
        _extractFailed = false;
      });
      return;
    }
    if (attempt >= 6) {
      debugPrint('ALIYUNQR qr extract failed after ${attempt + 1} tries');
      setState(() => _extractFailed = true);
      return;
    }
    await Future<void>.delayed(Duration(milliseconds: 700 + attempt * 300));
    await _extract(attempt: attempt + 1);
  }

  String _unwrapJsString(Object? raw) {
    if (raw == null) return '';
    final String text = raw.toString();
    if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) {
      try {
        return jsonDecode(text) as String;
      } on Object {
        return text.substring(1, text.length - 1);
      }
    }
    return text;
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
    bool authorized = AliyunWebLoginProbe.looksAuthorized(raw);
    // 官方页面可能已经把 refresh_token 交给 Provider 保存过（上一次授权），
    // 这时即使本次 Cookie 还没写全，也应当认「已登录」。只读本地，不发网络。
    final PanQrChallenge? challenge = _challenge;
    final PanQrProvider? provider = _provider;
    if (!authorized && provider != null && challenge != null) {
      try {
        final PanQrUpdate update = await provider.poll(challenge);
        authorized = update.state == PanQrState.authorized;
      } on Object {
        // 读不到就维持 Cookie 判定，不把异常说成未登录以外的结论。
      }
    }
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
    final double window = math.min(MediaQuery.sizeOf(context).width - 120, 260);
    return Stack(
      children: <Widget>[
        PanQrLoginBody(
          status: _statusText(),
          error: _errorText(),
          finished: _authorized,
          refreshLabel: s.id('pan.qrReload'),
          onRefresh: () => unawaited(_reload()),
          qrSize: window,
          qr: _qrBytes,
          // 只允许"原生 Image"这一种替代绘制；没有码时保持原生加载态。
          qrChild: _qrUrl == null
              ? null
              : Image.network(
                  _qrUrl!,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.none,
                  errorBuilder: (BuildContext c, Object e, StackTrace? st) =>
                      const SizedBox.shrink(),
                ),
          dense: true,
        ),
        // 官方页面从第一帧起就在这个 1×1 的不可见槽里跑，永不进入可见布局。
        Positioned(
          left: 0,
          top: 0,
          width: 1,
          height: 1,
          child: IgnorePointer(
            child: Opacity(
              opacity: 0,
              child: WebViewWidget(controller: _web),
            ),
          ),
        ),
      ],
    );
  }

  String _errorText() {
    if (_authorized) return _s.id('pan.qrNoCredential');
    if (_extractFailed) return _s.id('pan.qrExtractFailed');
    return '';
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
