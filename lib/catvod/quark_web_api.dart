import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 夸克云盘接口的「网页内转发」。
///
/// 为什么不用 Dart 直接请求：网页登录态只对 WebView 内部有效，把 cookie 搬到
/// 原生 HTTP 客户端会被判成 `require login [guest]`（实测 401 / code 31001）。
/// 所以这里保留一个常驻的 WebView（`QuarkWebHost` 挂在应用根部），所有夸克接口
/// 都在页面里用同步 XHR 发起，`withCredentials` 带上真实会话。
class QuarkWebApi {
  QuarkWebApi._();

  static final QuarkWebApi instance = QuarkWebApi._();

  WebViewController? _controller;

  bool get ready => _controller != null;

  void attach(WebViewController controller) {
    _controller = controller;
    debugPrint('QUARKWEB host attached');
  }

  void detach(WebViewController controller) {
    if (identical(_controller, controller)) {
      _controller = null;
    }
  }

  /// 在页面里发一次请求，返回 (status, body)。失败抛异常。
  Future<({int status, String body})> request(
    String url, {
    String method = 'GET',
    Map<String, dynamic>? json,
  }) async {
    final WebViewController? c = _controller;
    if (c == null) {
      throw StateError('夸克网页桥还没准备好');
    }
    final String body = json == null ? '' : jsonEncode(json);
    final String js =
        "(function(){try{"
        "var x=new XMLHttpRequest();"
        "x.open(${jsonEncode(method)},${jsonEncode(url)},false);"
        "x.withCredentials=true;"
        "x.setRequestHeader('Content-Type','application/json');"
        "x.setRequestHeader('Accept','application/json, text/plain, */*');"
        "${body.isEmpty ? '' : "x.send(${jsonEncode(body)});"}"
        "${body.isEmpty ? 'x.send(null);' : ''}"
        "return JSON.stringify({s:x.status,t:String(x.responseText)});"
        "}catch(e){return JSON.stringify({s:-1,t:String(e)});}})()";
    final Object raw = await c.runJavaScriptReturningResult(js);
    final Map<String, dynamic> m = _decode(raw);
    final int status = (m['s'] as num?)?.toInt() ?? -1;
    final String text = m['t']?.toString() ?? '';
    if (status < 0) {
      throw StateError('夸克网页桥调用失败: $text');
    }
    return (status: status, body: text);
  }

  Map<String, dynamic> _decode(Object raw) {
    String s = raw.toString();
    // Android 的 evaluateJavascript 会把字符串再套一层 JSON 引号。
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      try {
        s = jsonDecode(s) as String;
      } catch (_) {}
    }
    final dynamic j = jsonDecode(s);
    return j is Map<String, dynamic> ? j : <String, dynamic>{};
  }

  Map<String, dynamic> asMap(String body) {
    if (body.isEmpty) return <String, dynamic>{};
    try {
      final dynamic j = jsonDecode(body);
      return j is Map<String, dynamic> ? j : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  // ── 云盘操作（全部走网页桥） ───────────────────────────────────

  static const String _base = 'https://drive-pc.quark.cn/1/clouddrive';
  static const String _q = 'pr=ucpro&fr=pc';

  Future<String> shareToken(String pwdId, String passcode) async {
    final r = await request(
      '$_base/share/sharepage/token?$_q',
      method: 'POST',
      json: <String, dynamic>{
        'pwd_id': pwdId,
        'passcode': passcode,
      },
    );
    final Map<String, dynamic> m = asMap(r.body);
    final String stoken =
        ((m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{})['stoken']?.toString() ?? '';
    if (stoken.isEmpty) {
      throw StateError('取分享令牌失败: ${m['message'] ?? r.status}');
    }
    return stoken;
  }

  /// 列分享目录（递归取文件）。
  Future<List<({String fid, String name, int size})>> listShare(
    String pwdId,
    String stoken, {
    int maxDepth = 3,
    int maxFiles = 200,
  }) async {
    final List<({String fid, String name, int size})> out =
        <({String fid, String name, int size})>[];
    Future<void> walk(String fid, int depth) async {
      if (depth > maxDepth || out.length >= maxFiles) return;
      final r = await request(
        '$_base/share/sharepage/detail?pwd_id=$pwdId&stoken=${Uri.encodeQueryComponent(stoken)}'
        '&pdir_fid=$fid&_page=1&_size=200&_fetch_total=1&ver=2&$_q',
      );
      final Map<String, dynamic> m = asMap(r.body);
      final Map<String, dynamic> data =
          (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      final List<dynamic> list = (data['list'] as List<dynamic>?) ?? const <dynamic>[];
      for (final dynamic item in list) {
        if (item is! Map) continue;
        final Map<String, dynamic> f = item.cast<String, dynamic>();
        final String cfid = f['fid']?.toString() ?? '';
        final String name = f['file_name']?.toString() ?? '';
        final bool dir = (f['file_type'] as num?)?.toInt() == 0;
        final int size = (f['size'] as num?)?.toInt() ?? 0;
        if (cfid.isEmpty) continue;
        if (dir) {
          await walk(cfid, depth + 1);
        } else {
          out.add((fid: cfid, name: name, size: size));
        }
      }
    }

    await walk('0', 0);
    return out;
  }

  /// 转存到自己的盘，返回新 fid。容量不足时抛错，文案用夸克原话。
  Future<String> save(String pwdId, String stoken, String fid) async {
    final r = await request(
      '$_base/share/sharepage/save?$_q',
      method: 'POST',
      json: <String, dynamic>{
        'fid_list': <String>[fid],
        'fid_token_list': <String>[fid],
        'to_pdir_fid': '0',
        'pwd_id': pwdId,
        'stoken': stoken,
        'pdir_fid': '0',
        'scene': 'link',
      },
    );
    final Map<String, dynamic> m = asMap(r.body);
    final Map<String, dynamic> data =
        (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final String taskId = data['task_id']?.toString() ?? '';
    if (taskId.isEmpty) {
      final String msg = m['message']?.toString() ?? '';
      if (msg.isNotEmpty) throw StateError(msg);
      throw StateError('转存失败 (http ${r.status})');
    }
    return waitTask(taskId);
  }

  Future<String> waitTask(String taskId) async {
    for (int i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final r = await request('$_base/task?task_id=$taskId&retry_index=$i&$_q');
      final Map<String, dynamic> m = asMap(r.body);
      final Map<String, dynamic> data =
          (m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      final int status = (data['status'] as num?)?.toInt() ?? 0;
      if (status == 2) {
        final List<dynamic> ids =
            (data['save_as'] as Map<String, dynamic>?)?['save_as_top_fids'] as List<dynamic>? ??
                const <dynamic>[];
        return ids.isEmpty ? '' : ids.first.toString();
      }
      if (status == 3) {
        throw StateError(m['message']?.toString() ?? '转存任务失败');
      }
    }
    throw StateError('转存任务超时');
  }

  Future<String> downloadUrl(String fid) async {
    final r = await request(
      '$_base/file/download?$_q',
      method: 'POST',
      json: <String, dynamic>{
        'fids': <String>[fid],
      },
    );
    final Map<String, dynamic> m = asMap(r.body);
    final List<dynamic> list =
        ((m['data'] as Map<String, dynamic>?) ?? <String, dynamic>{})['list'] as List<dynamic>? ??
            const <dynamic>[];
    if (list.isEmpty) {
      throw StateError(m['message']?.toString() ?? '取播放地址失败');
    }
    return (list.first as Map<String, dynamic>)['download_url']?.toString() ?? '';
  }
}
