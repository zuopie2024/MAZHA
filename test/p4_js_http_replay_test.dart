import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';

/// P4 收口：进程内 QuickJS 没有同步网络，`req()` 用「记录缺口 → Dart 取回 →
/// 重放」补上。这些断言跑在**真实 QuickJS** 上，验的是重放机制本身。
///
/// Windows 主机上跑需要把 flutter_js 的 `windows/shared/quickjs_c_bridge.dll`
/// 加进 PATH，否则报 `error code: 126`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String spider = r'''
var rule = {
  init: function(ext) { this.ext = ext || ''; },
  homeContent: function() {
    var list = req('/home/list');
    return JSON.stringify({ raw: String(list).trim(), len: String(list).length });
  },
  detailContent: function(ids) {
    var one = req({ url: '/detail/' + ids[0], method: 'POST', body: 'id=' + ids[0] });
    return JSON.stringify({ body: String(one).trim() });
  },
  searchContent: function(key) {
    var page = req('/search?wd=' + key);
    var again = req('/search?wd=' + key);
    return JSON.stringify({ hits: String(page).trim(), same: page === again });
  },
  foreverContent: function() {
    // 每轮都换一个 URL：永远是新的缺口，用来验证轮次上限。
    var n = (typeof this.n === 'number') ? this.n : 0;
    this.n = n + 1;
    return JSON.stringify({ v: String(req('/never/' + this.n)).trim() });
  },
  // 海阔系写法：`http()/request()` 返回响应对象，正文在 .content 上。
  httpContent: function() {
    var res = http('/home/list');
    return JSON.stringify({ content: String(res.content).trim(), status: res.status });
  },
  requestContent: function() {
    var res = request('/home/list');
    return JSON.stringify({ content: String(res.content).trim() });
  }
};
module.exports = rule;
''';

  late Directory temp;
  late JsSpiderEngine engine;
  late List<JsHttpRequest> calls;

  Future<JsSpiderEngine> openEngine() async {
    temp = Directory.systemTemp.createTempSync('m3_js_http_');
    final JsScriptCache cache = JsScriptCache(
      fetcher: _StaticFetcher(spider),
      cacheDir: temp,
    );
    final JsSpiderEngine created = JsSpiderEngine();
    await created.open(cache, 'https://stub.local/spider.js', ext: 'demo');
    return created;
  }

  setUp(() async {
    calls = <JsHttpRequest>[];
    engine = await openEngine();
  });

  tearDown(() {
    engine.dispose();
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  Future<String> fakeFetch(JsHttpRequest request) async {
    calls.add(request);
    if (request.url == '/home/list') {
      return '["a","b"]';
    }
    if (request.url.startsWith('/detail/')) {
      return '{"id":"${request.url.split('/').last}","body":"${request.body}"}';
    }
    if (request.url.startsWith('/search')) {
      return 'hits-for-${request.url}';
    }
    if (request.url.startsWith('/never/')) {
      return 'ok-${request.url}';
    }
    throw StateError('unexpected url ${request.url}');
  }

  test('缺响应时先记录缺口，取回后重放拿到真实结果', () async {
    final String out = await engine.invokeWithHttp(
      'homeContent',
      const <Object?>[],
      fetcher: fakeFetch,
    );
    expect(calls.length, 1);
    expect(calls.single.method, 'GET');
    expect(calls.single.url, '/home/list');
    expect(calls.single.body, '');
    final Map<String, dynamic> home = jsonDecode(out) as Map<String, dynamic>;
    expect(home['raw'], '["a","b"]');
    expect(home['len'], 9);
  });

  test('POST + body 会被原样带进请求，缓存键按方法与 body 区分', () async {
    final String out = await engine.invokeWithHttp(
      'detailContent',
      const <Object?>[
        <Object?>['42'],
      ],
      fetcher: fakeFetch,
    );
    expect(calls.length, 1);
    expect(calls.single.method, 'POST');
    expect(calls.single.url, '/detail/42');
    expect(calls.single.body, 'id=42');
    final Map<String, dynamic> detail = jsonDecode(out) as Map<String, dynamic>;
    expect(detail['body'], '{"id":"42","body":"id=42"}');
  });

  test('同一次执行里重复取同一个 URL 只发一次请求（第二轮回放命中缓存）', () async {
    final String out = await engine.invokeWithHttp(
      'searchContent',
      const <Object?>['贪狼'],
      fetcher: fakeFetch,
    );
    expect(calls.length, 1);
    expect(calls.single.url, '/search?wd=贪狼');
    final Map<String, dynamic> search = jsonDecode(out) as Map<String, dynamic>;
    expect(search['same'], true);
    expect(search['hits'], 'hits-for-/search?wd=贪狼');
  });

  test('取回失败如实冒泡，不返回假数据', () async {
    await expectLater(
      engine.invokeWithHttp(
        'homeContent',
        const <Object?>[],
        fetcher: (JsHttpRequest request) async {
          throw const SocketException('connection refused');
        },
      ),
      throwsA(isA<SocketException>()),
    );
  });

  test('蜘蛛每轮都要新 URL 时，按轮次上限报错而不是死循环', () async {
    await expectLater(
      engine.invokeWithHttp(
        'foreverContent',
        const <Object?>[],
        fetcher: fakeFetch,
        maxRounds: 3,
      ),
      throwsA(
        isA<JsSpiderException>().having(
          (JsSpiderException e) => e.message,
          'message',
          contains('网络重放 3 轮'),
        ),
      ),
    );
    expect(calls.length, 3);
  });

  test('seedHttp 预置的响应不触发取回', () async {
    engine.seedHttp('GET /home/list', '["seeded"]');
    final String out = engine.invoke('homeContent', const <Object?>[]);
    expect(calls, isEmpty);
    expect(out, contains('seeded'));
  });

  test('海阔写法 http() 也走同一条重放，返回对象带 content 与 status', () async {
    final String out = await engine.invokeWithHttp(
      'httpContent',
      const <Object?>[],
      fetcher: fakeFetch,
    );
    expect(calls.length, 1);
    expect(calls.single.url, '/home/list');
    final Map<String, dynamic> parsed = jsonDecode(out) as Map<String, dynamic>;
    expect(parsed['content'], '["a","b"]');
    expect(parsed['status'], 200);
  });

  test('request() 是 http() 的别名，同样能拿到正文', () async {
    final String out = await engine.invokeWithHttp(
      'requestContent',
      const <Object?>[],
      fetcher: fakeFetch,
    );
    expect(calls.length, 1);
    expect(jsonDecode(out), <String, dynamic>{'content': '["a","b"]'});
  });
}

class _StaticFetcher implements JsScriptFetcher {
  const _StaticFetcher(this.source);

  final String source;

  @override
  Future<String> get(String url, int timeoutSeconds) async => source;
}
