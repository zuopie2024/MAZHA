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
  late final WebViewController _web;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/131.0.0.0 Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) => QuarkWebApi.instance.attach(_web),
        ),
      )
      ..loadRequest(Uri.parse('https://pan.quark.cn/'));
    QuarkWebApi.instance.attach(_web);
  }

  @override
  void dispose() {
    QuarkWebApi.instance.detach(_web);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 1,
      height: 1,
      child: WebViewWidget(controller: _web),
    );
  }
}
