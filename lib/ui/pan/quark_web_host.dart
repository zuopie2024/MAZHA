import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:m3_catvod/catvod/quark_web_api.dart';

/// 常驻的夸克网页内核：挂在应用根部、1×1 不可见。
///
/// 它加载 `pan.quark.cn`，登录态在这个 WebView 的 cookie store 里（与登录页共享），
/// 云盘接口都由 [QuarkWebApi] 在这个页面里发，才能带上真正的会话。
class QuarkWebHost extends StatefulWidget {
  const QuarkWebHost({super.key});

  @override
  State<QuarkWebHost> createState() => _QuarkWebHostState();
}

class _QuarkWebHostState extends State<QuarkWebHost> {
  WebViewController? _web;

  @override
  void initState() {
    super.initState();
    // 没有平台实现时（单元测试 / 不支持的平台）不建 WebView：
    // 否则 `WebViewPlatform.instance` 的断言会把整个应用外壳的构建拖崩，
    // 而这里本来只是一个不可见的常驻内核。
    if (WebViewPlatform.instance == null) {
      return;
    }
    final WebViewController controller = WebViewController();
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) =>
              QuarkWebApi.instance.attach(controller),
        ),
      )
      ..loadRequest(Uri.parse('https://pan.quark.cn/'));
    _web = controller;
    QuarkWebApi.instance.attach(controller);
  }

  @override
  void dispose() {
    final WebViewController? web = _web;
    if (web != null) {
      QuarkWebApi.instance.detach(web);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final WebViewController? web = _web;
    if (web == null) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      width: 1,
      height: 1,
      child: WebViewWidget(controller: web),
    );
  }
}
