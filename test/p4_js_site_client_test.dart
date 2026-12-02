import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';
import 'package:m3_catvod/catvod/js/js_site_client.dart';
import 'package:m3_catvod/catvod/js/js_site_probe.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// P4 收口：JS 站源不只是「能跑」，还要能拿回真实列表。
/// 这些用例把「脚本 → req() 缺口 → Dart 补取 → 重放 → 解析成 Vod」整条链跑完。
///
/// Windows 主机上需要把 flutter_js 的 `windows/shared/quickjs_c_bridge.dll`
/// 加进 PATH，否则报 `error code: 126`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String spider = r'''
var rule = {
  init: function(ext) { this.ext = ext || ''; },
  searchContent: function(key) {
    if (!key) { return JSON.stringify({ list: [] }); }
    var body = req('/api/search?wd=' + encodeURIComponent(key));
    var parsed = JSON.parse(body);
    var list = [];
    for (var i = 0; i < parsed.items.length; i++) {
      list.push({
        vod_id: parsed.items[i].id,
        vod_name: parsed.items[i].title,
        vod_pic: parsed.items[i].cover
      });
    }
    return JSON.stringify({ list: list });
  },
  categoryContent: function(tid, page) {
    var body = req('/api/list?tid=' + tid + '&page=' + page);
    return body;
  },
  detailContent: function(ids) {
    return JSON.stringify({ list: [{ vod_id: ids[0], vod_name: '占位' }] });
  }
};
module.exports = rule;
''';

  late Directory temp;
  late List<String> urls;

  Future<JsSiteClient> openClient() async {
    temp = Directory.systemTemp.createTempSync('m3_js_client_');
    urls = <String>[];
    return JsSiteClient.open(
      site: const TvBoxSite(
        key: 'demo_js',
        name: '示例 JS 源',
        type: 4,
        api: 'https://stub.local/demo.js',
      ),
      cache: JsScriptCache(fetcher: _StaticFetcher(spider), cacheDir: temp),
      httpFetcher: (JsHttpRequest request) async {
        urls.add(request.url);
        if (request.url.startsWith('/api/search')) {
          return jsonEncode(<String, Object>{
            'items': <Object>[
              <String, String>{
                'id': '101',
                'title': '第一部',
                'cover': 'https://img/1.jpg',
              },
              <String, String>{'id': '102', 'title': '第二部', 'cover': ''},
            ],
          });
        }
        if (request.url.startsWith('/api/list')) {
          return jsonEncode(<String, Object>{
            'list': <Object>[
              <String, String>{'vod_id': '201', 'vod_name': '分类片'},
            ],
          });
        }
        throw StateError('unexpected ${request.url}');
      },
    );
  }

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  test('搜索：脚本 req() → Dart 补取 → 重放 → 解析成真实 Vod 列表', () async {
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    final List<dynamic> result = await client.search('贪狼');
    expect(result.length, 2);
    expect(result[0].vodId, '101');
    expect(result[0].vodName, '第一部');
    expect(result[0].vodPic, 'https://img/1.jpg');
    expect(result[1].vodName, '第二部');
    // 真的发过网络，且只发一次。
    expect(client.fetches, 1);
    expect(urls.single, contains('/api/search?wd=%E8%B4%AA%E7%8B%BC'));
  });

  test('分类：categoryContent 的参数按 tid/page 传下去', () async {
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    final List<dynamic> result = await client.category('movie', page: 3);
    expect(result.single.vodName, '分类片');
    expect(urls.single, '/api/list?tid=movie&page=3');
    expect(client.fetches, 1);
  });

  test('空检索词不发请求，也不编数据', () async {
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    expect(await client.search('   '), isEmpty);
    expect(await client.category(''), isEmpty);
    expect(client.fetches, 0);
    expect(urls, isEmpty);
  });

  test('蜘蛛返回的非列表 JSON 一律空表，不把错误当内容', () async {
    expect(parseVodList('not json at all'), isEmpty);
    expect(parseVodList('{"error":"boom"}'), isEmpty);
    expect(parseVodList('{"list":[{"vod_id":"","vod_name":"缺 id"}]}'), isEmpty);
    expect(
      parseVodList('{"data":{"list":[{"id":"7","name":"嵌套"}]}}').single.vodId,
      '7',
    );
    expect(parseVodList('[{"id":"8","title":"裸数组"}]').single.vodName, '裸数组');
  });

  group('JS 站源形态判定', () {
    test('isJsSiteApi 认 js: / js_ / .js，不认普通 CMS 地址', () {
      expect(isJsSiteApi('js:https://a.com/spider.js'), isTrue);
      expect(isJsSiteApi('js_https://a.com/spider.js'), isTrue);
      expect(isJsSiteApi('https://a.com/spider.js'), isTrue);
      expect(isJsSiteApi('https://a.com/api.php/provide/vod'), isFalse);
      expect(isJsSiteApi('csp_DouDouGuard'), isFalse);
      expect(isJsSiteApi(''), isFalse);
      expect(isJsSiteApi(null), isFalse);
    });

    test('jsScriptUrlOf 去 js: 前缀、只取分号前的地址', () {
      final TvBoxSite prefixed = TvBoxSite(
        key: 'a',
        name: 'A',
        type: 4,
        api: 'js:https://a.com/spider.js;type=1',
      );
      expect(jsScriptUrlOf(prefixed), 'https://a.com/spider.js');
      final TvBoxSite plain = TvBoxSite(
        key: 'b',
        name: 'B',
        type: 4,
        api: 'https://b.com/s.js',
      );
      expect(jsScriptUrlOf(plain), 'https://b.com/s.js');
      final TvBoxSite cms = TvBoxSite(
        key: 'c',
        name: 'C',
        type: 4,
        api: 'https://c.com/api.php/provide/vod',
      );
      expect(jsScriptUrlOf(cms), '');
    });
  });
}

class _StaticFetcher implements JsScriptFetcher {
  const _StaticFetcher(this.source);

  final String source;

  @override
  Future<String> get(String url, int timeoutSeconds) async => source;
}
