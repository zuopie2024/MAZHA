import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/config/subscription_crawl.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 简易解析器：只做 JSON → TvBoxConfig，不做相对路径解析（那一层由仓库负责）。
TvBoxConfig? simpleParse(String text, String baseUrl) {
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) {
    return null;
  }
  try {
    final decoded = jsonDecode(text.substring(start, end + 1));
    if (decoded is! Map) {
      return null;
    }
    return TvBoxConfig.fromJson(decoded.cast<String, dynamic>());
  } on Object {
    return null;
  }
}

String configJson(List<Map<String, Object?>> sites, {String? spider, List<Map<String, String>>? parses}) =>
    jsonEncode({
      if (spider != null) 'spider': spider,
      'sites': sites,
      if (parses != null) 'parses': parses,
    });

Map<String, Object?> site(String key, {String? api}) => {
  'key': key,
  'name': key,
  'type': 1,
  if (api != null) 'api': api,
  'searchable': 1,
};

SubscriptionCrawler crawlerOf(Map<String, String> pages, {int maxDepth = 2, int maxNodes = 12}) {
  return SubscriptionCrawler(
    fetch: (url) async {
      final body = pages[url];
      if (body == null) {
        throw StateError('404 $url');
      }
      return body;
    },
    parse: simpleParse,
    maxDepth: maxDepth,
    maxNodes: maxNodes,
  );
}

void main() {
  test('单份配置直接解析，站点与来源都记下来', () async {
    final result = await crawlerOf({
      'http://a.test/tv.json': configJson([site('a1'), site('a2')]),
    }).crawl('http://a.test/tv.json');

    expect(result.config.sites.map((s) => s.key), ['a1', 'a2']);
    expect(result.siteSources['a1'], 'http://a.test/tv.json');
    expect(result.nodes.single.format, SubscriptionFormat.tvboxJson);
    expect(result.nodes.single.depth, 0);
  });

  test('配置里的 urls 会被递归发现并合并，子配置站点带自己的来源', () async {
    final result = await crawlerOf({
      'http://a.test/tv.json': jsonEncode({
        'sites': [site('root')],
        'urls': ['http://b.test/tv.json'],
      }),
      'http://b.test/tv.json': configJson([site('b1')]),
    }).crawl('http://a.test/tv.json');

    expect(result.config.sites.map((s) => s.key), ['root', 'b1']);
    expect(result.siteSources['b1'], 'http://b.test/tv.json');
    expect(result.nodes.map((n) => n.depth), [0, 1]);
    expect(result.nodes.first.children, ['http://b.test/tv.json']);
  });

  test('maxDepth=0 时不展开子配置', () async {
    final result = await crawlerOf(
      {
        'http://a.test/tv.json': jsonEncode({
          'sites': [site('root')],
          'urls': ['http://b.test/tv.json'],
        }),
        'http://b.test/tv.json': configJson([site('b1')]),
      },
      maxDepth: 0,
    ).crawl('http://a.test/tv.json');

    expect(result.config.sites.map((s) => s.key), ['root']);
    expect(result.nodes.length, 1);
  });

  test('环形引用只抓一次（A→B→A）', () async {
    final result = await crawlerOf({
      'http://a.test/tv.json': jsonEncode({
        'sites': [site('a1')],
        'urls': ['http://b.test/tv.json'],
      }),
      'http://b.test/tv.json': jsonEncode({
        'sites': [site('b1')],
        'urls': ['http://a.test/tv.json'],
      }),
    }).crawl('http://a.test/tv.json');

    expect(result.nodes.length, 2);
    expect(result.config.sites.map((s) => s.key), ['a1', 'b1']);
  });

  test('重复子地址只抓一次', () async {
    var calls = 0;
    final crawler = SubscriptionCrawler(
      fetch: (url) async {
        calls++;
        if (url.endsWith('tv.json')) {
          return jsonEncode({
            'sites': [site('a1')],
            'urls': ['http://b.test/tv.json', 'http://b.test/tv.json'],
          });
        }
        return configJson([site('b1')]);
      },
      parse: simpleParse,
    );

    final result = await crawler.crawl('http://a.test/tv.json');
    expect(calls, 2);
    expect(result.nodes.length, 2);
  });

  test('配置被 base64 藏在网页正文里也能认出来', () async {
    final config = configJson([site('hid')]);
    final body = '<html><body>abc '
        '${base64Encode(utf8.encode(config))}'
        ' tail</body></html>';

    final result = await crawlerOf({'http://a.test/page': body})
        .crawl('http://a.test/page');

    expect(result.config.sites.map((s) => s.key), ['hid']);
    expect(result.nodes.single.format, SubscriptionFormat.base64Json);
  });

  test('导航页只抽像配置的链接，图片与网盘页丢掉', () async {
    final body = '''
      <a href="http://a.test/img/logo.png">logo</a>
      <a href="https://pan.quark.cn/s/abc">quark</a>
      <a href="http://b.test/tvbox.json">配置</a>
    ''';

    final result = await crawlerOf({
      'http://a.test/page': body,
      'http://b.test/tvbox.json': configJson([site('b1')]),
    }).crawl('http://a.test/page');

    expect(result.config.sites.map((s) => s.key), ['b1']);
    expect(result.nodes.first.format, SubscriptionFormat.htmlLinks);
    expect(result.nodes.first.children, ['http://b.test/tvbox.json']);
  });

  test('子配置抓取失败只记在该节点，其它分支照常合并', () async {
    final result = await crawlerOf({
      'http://a.test/tv.json': jsonEncode({
        'sites': [site('root')],
        'urls': ['http://dead.test/tv.json', 'http://b.test/tv.json'],
      }),
      'http://b.test/tv.json': configJson([site('b1')]),
    }).crawl('http://a.test/tv.json');

    expect(result.config.sites.map((s) => s.key), ['root', 'b1']);
    expect(result.failures.length, 1);
    expect(result.failures.single.url, 'http://dead.test/tv.json');
    expect(result.failures.single.error, contains('404'));
  });

  test('maxNodes 限制总抓取数', () async {
    final pages = <String, String>{
      'http://a.test/tv.json': jsonEncode({
        'sites': [site('root')],
        'urls': [
          for (var i = 0; i < 5; i++) 'http://c$i.test/tv.json',
        ],
      }),
      for (var i = 0; i < 5; i++)
        'http://c$i.test/tv.json': configJson([site('c$i')]),
    };

    final result = await crawlerOf(pages, maxNodes: 3).crawl('http://a.test/tv.json');
    expect(result.nodes.length, 3);
  });

  test('spider / js / 解析器地址全部进依赖表，带 md5 与 | 分隔也能拆', () async {
    final result = await crawlerOf({
      'http://a.test/tv.json': jsonEncode({
        'spider': 'http://a.test/x.jar|http://a.test/y.jar;md5;abc',
        'sites': [
          site('js1', api: 'js:http://a.test/drpy3.min.js'),
        ],
        'parses': [
          {'name': 'p', 'type': '1', 'url': 'http://a.test/parse'},
        ],
      }),
    }).crawl('http://a.test/tv.json');

    expect(result.dependencies, [
      'http://a.test/x.jar',
      'http://a.test/y.jar',
      'http://a.test/drpy3.min.js',
      'http://a.test/parse',
    ]);
  });

  test('sites[].ext 里的 http(s) 地址也进依赖表（列表/附加 js）', () async {
    final result = await crawlerOf({
      'http://a.test/tv.json': jsonEncode({
        'sites': [
          <String, Object?>{
            'key': 'douban',
            'name': '豆瓣',
            'type': 3,
            'api': 'csp_Douban',
            'searchable': 1,
            'ext': 'https://a.test/douban.txt',
          },
          <String, Object?>{
            'key': 'mixed',
            'name': '混合',
            'type': 3,
            'api': 'csp_Mixed',
            'searchable': 1,
            'ext': '{"json":"https://a.test/list.json","js":"https://a.test/extra.js"}',
          },
          <String, Object?>{
            'key': 'plain',
            'name': '纯文本 ext',
            'type': 3,
            'api': 'csp_Plain',
            'searchable': 1,
            'ext': 'cookie=abcd;token=efgh',
          },
        ],
      }),
    }).crawl('http://a.test/tv.json');

    expect(result.dependencies, contains('https://a.test/douban.txt'));
    expect(result.dependencies, contains('https://a.test/list.json'));
    expect(result.dependencies, contains('https://a.test/extra.js'));
    expect(
      result.dependencies.any((d) => d.contains('cookie=')),
      isFalse,
      reason: '非 http(s) 的 ext 内容不是依赖',
    );
    expect(
      result.dependencies.toSet().length,
      result.dependencies.length,
      reason: '依赖表必须去重',
    );
  });

  test('能解析 JSON 但没有 sites 也不带 urls 时给出明确错误', () async {
    final result = await crawlerOf({'http://a.test/tv.json': '{"foo":1}'})
        .crawl('http://a.test/tv.json');

    expect(result.isValid, isFalse);
    expect(result.failures.single.format, SubscriptionFormat.jsonNoSites);
    expect(result.failures.single.error, contains('没有 sites'));
  });

  test('相对地址按父配置解析成绝对地址', () async {
    final result = await crawlerOf({
      'http://a.test/dir/tv.json': jsonEncode({
        'sites': [site('root')],
        'urls': ['./child.json'],
      }),
      'http://a.test/dir/child.json': configJson([site('child')]),
    }).crawl('http://a.test/dir/tv.json');

    expect(result.config.sites.map((s) => s.key), ['root', 'child']);
    expect(result.nodes[1].url, 'http://a.test/dir/child.json');
  });
}
