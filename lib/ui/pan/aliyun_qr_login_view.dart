import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/catvod/aliyun_web_login.dart';
import 'package:m3_catvod/l10n/app_strings.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_drawer.dart';
import 'package:m3_catvod/ui/pan/pan_qr_login_shell.dart';

/// 阿里云盘「扫码登录」入口：与夸克同一个抽屉容器，只是内容换成官方二维码。
Future<bool?> showAliyunQrLoginDrawer(BuildContext context) {
  final AppStrings s = AppStrings.of(context);
  return showPanQrLoginDrawer(
    context,
    title: s.id('pan.aliyun'),
    subtitle: s.id('pan.qrScanHint'),
    icon: Icons.cloud_outlined,
    content: (BuildContext _) => const AliyunQrLoginDrawer(),
  );
}

/// 抽屉里的阿里云盘扫码内容。
///
/// 二维码来源始终是**官方登录页自己生成的那一张**：
///   1. 页面加载后，用只读 JS 把官方二维码节点的图像数据取出来
///      （`<img>` 取 `src`，`<canvas>` 取 `toDataURL`）；
///   2. 取到后由 MAZHA 的二维码舞台**原生绘制**，页面本身缩到 1×1 继续跑它的
///      轮询与 Cookie 会话（不截屏、不缩放整页、不伪造）；
///   3. 只有取不到图像数据时才退回"官方页裁切"这一兼容方案，并在界面上说明。
class AliyunQrLoginDrawer extends StatefulWidget {
  const AliyunQrLoginDrawer({super.key});

  @override
  State<AliyunQrLoginDrawer> createState() => _AliyunQrLoginDrawerState();
}

class _AliyunQrLoginDrawerState extends State<AliyunQrLoginDrawer> {
  static const MethodChannel _cookies = MethodChannel('m3catvod/cookies');

  /// 官方页排版用的逻辑画布（仅在退回裁切方案时使用）。
  static const double _canvas = 560;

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
  int _progress = 0;
  AliyunWebLoginPhase _phase = AliyunWebLoginPhase.loading;
  bool _authorized = false;

  /// 原生绘制的二维码：字节（dataURL）或网络地址（官方图片 URL）。
  Uint8List? _qrBytes;
  String? _qrUrl;

  /// 取图像数据失败时的兼容回落（裁切官方页）。
  bool _fallbackCrop = false;
  Offset _crop = const Offset(-143, -62);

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
          onPageFinished: (String url) {
            unawaited(_inspect(url));
            unawaited(_extract(attempt: 0));
          },
        ),
      )
      ..loadRequest(Uri.parse(AliyunWebLoginProbe.loginUrl()));
  }

  AppStrings get _s => AppStrings.of(context);

  Future<void> _reload() async {
    setState(() {
      _phase = AliyunWebLoginPhase.loading;
      _authorized = false;
      _qrBytes = null;
      _qrUrl = null;
      _fallbackCrop = false;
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
            _fallbackCrop = false;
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
        _fallbackCrop = false;
      });
      return;
    }
    if (attempt >= 6) {
      debugPrint('ALIYUNQR qr extract failed after ${attempt + 1} tries');
      setState(() => _fallbackCrop = true);
      unawaited(_measureForCrop(attempt: 0));
      return;
    }
    await Future<void>.delayed(Duration(milliseconds: 700 + attempt * 300));
    await _extract(attempt: attempt + 1);
  }

  /// 兼容方案：量出官方二维码元素中心，用于裁切官方页。
  Future<void> _measureForCrop({required int attempt}) async {
    if (!mounted) return;
    const String js = '''
(function(){try{
  var sels=['#qrcode img','.qrcode img','img[src*="qrcode"]','.qrcode','canvas'];
  for(var i=0;i<sels.length;i++){var e=document.querySelector(sels[i]);if(!e)continue;
    var r=e.getBoundingClientRect();
    if(r&&r.width>60&&r.height>60){return JSON.stringify({x:r.left+r.width/2,y:r.top+r.height/2});}}
}catch(e){}
return '';})()
''';
    String value = '';
    try {
      value = _unwrapJsString(await _web.runJavaScriptReturningResult(js));
    } on Object {
      value = '';
    }
    if (!mounted) return;
    if (value.startsWith('{')) {
      final Map<String, dynamic> json = jsonDecode(value) as Map<String, dynamic>;
      final double cx = (json['x'] as num?)?.toDouble() ?? 0;
      final double cy = (json['y'] as num?)?.toDouble() ?? 0;
      if (cx > 0 && cy > 0) {
        setState(() => _crop = Offset(130 - cx, 130 - cy));
        return;
      }
    }
    if (attempt < 5) {
      await Future<void>.delayed(Duration(milliseconds: 700 + attempt * 300));
      await _measureForCrop(attempt: attempt + 1);
    }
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
    final double window = math.min(MediaQuery.sizeOf(context).width - 120, 260);
    return Stack(
      children: <Widget>[
        PanQrLoginBody(
          status: _statusText(),
          error: _authorized
              ? s.id('pan.qrNoCredential')
              : (_fallbackCrop ? s.id('pan.qrManualHint') : ''),
          finished: _authorized,
          refreshLabel: s.id('pan.qrReload'),
          onRefresh: () => unawaited(_reload()),
          qrSize: window,
          qr: _qrBytes,
          qrChild: _qrBytes != null
              ? null
              : (_qrUrl != null
                  ? Image.network(
                      _qrUrl!,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.none,
                      errorBuilder: (BuildContext c, Object e, StackTrace? st) =>
                          _rawViewport(window),
                    )
                  : _rawViewport(window)),
          dense: true,
        ),
        // 官方页面继续在后台跑轮询与 Cookie；拿到二维码后缩到 1×1 不可见。
        if (_qrBytes != null || _qrUrl != null)
          Positioned(
            left: 0,
            bottom: 0,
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

  /// 兼容方案的显示部分：把官方页裁进码区（仅在取不到图像数据时出现）。
  Widget _rawViewport(double window) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Transform.translate(
            offset: _crop,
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
