import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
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
  homeContent: function(filter) {
    return req('/api/home');
  },
  searchContent: function(key) {
    if (!key) { return JSON.stringify({ list: [] }); }
    var body = req('/api/search?wd=' + encodeURIComponent(key));    var parsed = JSON.parse(body);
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
    var body = req('/api/detail?id=' + ids[0]);
    var one = JSON.parse(body);
    return JSON.stringify({ list: [{
      vod_id: one.id,
      vod_name: one.name,
      vod_play_from: 'm3u8$$$直链',
      vod_play_url: '第1集$http://video.local/1.m3u8'
    }] });
  },
  playerContent: function(flag, id) {
    return req('/api/play?flag=' + flag + '&id=' + id);
  }
};
module.exports = rule;
''';

  late Directory temp;
  late List<String> urls;

  Future<JsSiteClient> openClient({String? script}) async {
    temp = Directory.systemTemp.createTempSync('m3_js_client_');
    urls = <String>[];
    return JsSiteClient.open(
      site: const TvBoxSite(
        key: 'demo_js',
        name: '示例 JS 源',
        type: 4,
        api: 'https://stub.local/demo.js',
      ),
      cache: JsScriptCache(
        fetcher: _StaticFetcher(script ?? spider),
        cacheDir: temp,
      ),
      // 这些用例只验编排与解析，蜘蛛不用 cheerio/CryptoJS：不装宿主库，
      // 否则每个用例都要把 560 KB 宿主脚本塞进 QuickJS，全量跑会超时。
      loadHostLibs: false,
      httpFetcher: (JsHttpRequest request) async {
        urls.add(request.url);
        if (request.url.startsWith('/api/home')) {
          return jsonEncode(<String, Object>{
            'class': <Object>[
              <String, String>{'type_id': 'movie', 'type_name': '电影'},
            ],
            'list': <Object>[
              <String, String>{'vod_id': '301', 'vod_name': '首页片'},
            ],
          });
        }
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
        if (request.url.startsWith('/api/detail')) {
          return jsonEncode(<String, Object>{'id': '101', 'name': '第一部'});
        }
        if (request.url.startsWith('/api/play')) {
          return jsonEncode(<String, Object>{
            'parse': 0,
            'url': 'http://video.local/1.m3u8',
            'header': <String, String>{'Referer': 'https://site.local/'},
          });
        }
        throw StateError('unexpected ${request.url}');
      },
    );
  }

  tearDown(() {
    if (!temp.existsSync()) {
      return;
    }
    try {
      temp.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows 上引擎句柄还没释放时删不掉，留给系统临时目录自己清理。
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

  test('详情：detailContent 带回 play_from / play_url，线路与选集不丢', () async {
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    final dynamic vod = await client.detail('101');
    expect(vod, isNotNull);
    expect(vod.vodId, '101');
    expect(vod.vodName, '第一部');
    expect(vod.vodPlayFrom, 'm3u8\$\$\$直链');
    expect(vod.vodPlayUrl, '第1集\$http://video.local/1.m3u8');
    expect(urls.single, '/api/detail?id=101');
    expect(client.fetches, 1);
  });

  test('播放：playerContent 的 parse / url / header 原样带回', () async {
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    final JsPlayUrl? play = await client.play('m3u8', '101');
    expect(play, isNotNull);
    expect(play!.parse, 0);
    expect(play.url, 'http://video.local/1.m3u8');
    expect(play.header['Referer'], 'https://site.local/');
    expect(urls.single, '/api/play?flag=m3u8&id=101');
    expect(client.fetches, 1);
  });

  test('详情/播放的空 id 不发请求', () async {
    final JsSiteClient client = await openClient();
    addTearDown(client.dispose);

    expect(await client.detail('  '), isNull);
    expect(await client.play('m3u8', ''), isNull);
    expect(client.fetches, 0);
    expect(urls, isEmpty);
  });

  test('playerContent 解析口径：裸地址/字符串 parse/缺 url', () {
    expect(parsePlayerContent('http://a/b.m3u8')!.url, 'http://a/b.m3u8');
    expect(parsePlayerContent('http://a/b.m3u8')!.isDirect, isTrue);
    expect(
      parsePlayerContent('{"parse":"1","url":"http://a/c.m3u8"}')!.parse,
      1,
    );
    expect(parsePlayerContent('{"parse":0}'), isNull);
    expect(parsePlayerContent('not json'), isNull);
    expect(parsePlayerContent('  '), isNull);
  });

  test('parseVodDetail 口径：缺 id/name 返回 null，裸对象可解', () {
    expect(parseVodDetail('{"vod_id":"","vod_name":"X"}'), isNull);
    expect(parseVodDetail('{"vod_id":"9"}'), isNull);
    expect(parseVodDetail('{"vod_id":"9","vod_name":"X"}')!.vodId, '9');
    expect(parseVodDetail('not json'), isNull);
  });

  group('JS 站源首页', () {
    test('homeContent 带回真实分类与推荐位', () async {
      final JsSiteClient client = await openClient();
      addTearDown(client.dispose);

      final HomeContent home = await client.home();
      expect(home.categories.single.typeName, '电影');
      expect(home.list.single.vodName, '首页片');
      expect(urls.single, '/api/home');
      expect(client.fetches, 1);
    });

    test('只写了 homeVod 的脚本也能拿到首页，不要求 homeContent', () async {
      const String onlyHomeVod = r'''
var rule = {
  init: function(ext) {},
  homeVod: function() {
    return JSON.stringify({ list: [{ vod_id: '401', vod_name: '备用首页' }] });
  }
};
module.exports = rule;
''';
      final JsSiteClient client = await openClient(script: onlyHomeVod);
      addTearDown(client.dispose);

      final HomeContent home = await client.home();
      expect(home.list.single.vodName, '备用首页');
      // 脚本自己就是答案，没有走网络。
      expect(client.fetches, 0);
    });

    test('三种首页动作都没有时返回空首页，不抛也不编分类', () async {
      const String bare = r'''
var rule = { init: function(ext) {} };
module.exports = rule;
''';
      final JsSiteClient client = await openClient(script: bare);
      addTearDown(client.dispose);

      final HomeContent home = await client.home();
      expect(home.categories, isEmpty);
      expect(home.list, isEmpty);
    });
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
