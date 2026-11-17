import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/config/config_fingerprint.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// 顶级 `headers` / `doh` / `rules` / `ads` 必须被保留（P7 订阅生态兼容性）。
///
/// 背景：真实外部订阅 `http://tvbox.xn--4kq62z5rby2qupq9ub.top/` 的顶级
/// 字段里有 `headers`（播放请求头）、`doh`（5 个 DoH 解析器）、`rules`
/// （嗅探/点击脚本）、`ads`（广告规则）。旧 `TvBoxConfig` 只认
/// spider/wallpaper/logo/sites/parses/lives/hosts，这四段被静默丢弃。
void main() {
  Map<String, dynamic> sample() => <String, dynamic>{
    'spider': 'https://cdn.example.com/spider.jar;md5;abc',
    'headers': <String, dynamic>{
      'host': 'hls.example.com',
      'header': <String, dynamic>{'User-Agent': 'demo/1.1'},
    },
    'doh': <dynamic>['https://dns.alidns.com/dns-query', 'https://doh.pub/dns-query'],
    'rules': <dynamic>['proxy://do=live&type=txt&ext=https://a.example.com/live.txt'],
    'ads': <dynamic>['mimg.0c1q0l.cn', 'www.googletagmanager.com'],
    'sites': <dynamic>[
      <String, dynamic>{
        'key': 'demo',
        'name': 'Demo',
        'type': 3,
        'api': 'csp_Demo',
        'searchable': 1,
      },
    ],
  };

  test('fromJson 保留顶级 headers/doh/rules/ads', () {
    final config = TvBoxConfig.fromJson(sample());

    expect(config.headers, isNotNull);
    expect(config.headers!['host'], 'hls.example.com');
    expect(
      (config.headers!['header'] as Map)['User-Agent'],
      'demo/1.1',
    );
    expect(config.doh, hasLength(2));
    expect(config.doh.first, 'https://dns.alidns.com/dns-query');
    expect(config.rules.single, contains('proxy://do=live'));
    expect(config.ads, <String>['mimg.0c1q0l.cn', 'www.googletagmanager.com']);
  });

  test('缺失字段给空表/空 headers，不抛异常', () {
    final config = TvBoxConfig.fromJson(<String, dynamic>{
      'sites': <dynamic>[
        <String, dynamic>{'key': 'k', 'name': 'n', 'type': 3, 'api': 'csp_X'},
      ],
    });

    expect(config.headers, isNull);
    expect(config.doh, isEmpty);
    expect(config.rules, isEmpty);
    expect(config.ads, isEmpty);
  });

  test('非数组/非对象形态被安全忽略', () {
    final config = TvBoxConfig.fromJson(<String, dynamic>{
      'headers': 'not-a-map',
      'doh': 'not-a-list',
      'rules': 42,
      'ads': <dynamic>[null, '', '  ', 'keep.me'],
      'sites': <dynamic>[
        <String, dynamic>{'key': 'k', 'name': 'n', 'type': 3, 'api': 'csp_X'},
      ],
    });

    expect(config.headers, isNull);
    expect(config.doh, isEmpty);
    expect(config.rules, isEmpty);
    expect(config.ads, <String>['keep.me']);
  });

  test('merge 保留先到 headers，doh/rules/ads 去重并集', () {
    final a = TvBoxConfig.fromJson(sample());
    final b = TvBoxConfig.fromJson(<String, dynamic>{
      'headers': <String, dynamic>{'host': 'other.example.com'},
      'doh': <dynamic>['https://doh.pub/dns-query', 'https://dns.google/dns-query'],
      'rules': <dynamic>['proxy://do=live&type=txt&ext=https://a.example.com/live.txt'],
      'ads': <dynamic>['new.ad.host'],
      'sites': <dynamic>[
        <String, dynamic>{'key': 'other', 'name': 'Other', 'type': 3, 'api': 'csp_Y'},
      ],
    });

    final merged = a.merge(b);

    expect(merged.headers!['host'], 'hls.example.com');
    expect(merged.doh, hasLength(3));
    expect(merged.rules, hasLength(1), reason: '同一条 rule 不应重复');
    expect(merged.ads, containsAll(<String>['mimg.0c1q0l.cn', 'new.ad.host']));
    expect(merged.sites, hasLength(2));
  });

  test('withSites / replacedSpider 不丢顶级字段', () {
    final config = TvBoxConfig.fromJson(sample());
    final renamed = config.withSites(<TvBoxSite>[...config.sites]);
    final respidered = config.replacedSpider('https://cdn.example.com/other.jar');

    for (final next in <TvBoxConfig>[renamed, respidered]) {
      expect(next.headers, isNotNull);
      expect(next.doh, hasLength(2));
      expect(next.rules, hasLength(1));
      expect(next.ads, hasLength(2));
    }
    expect(respidered.spider, contains('other.jar'));
  });

  test('顶级 headers/doh/rules/ads 参与配置指纹', () {
    final base = TvBoxConfig.fromJson(sample());
    final changedHeaders = TvBoxConfig(
      spider: base.spider,
      sites: base.sites,
      doh: base.doh,
      rules: base.rules,
      ads: base.ads,
      headers: <String, dynamic>{
        'host': 'hls.example.com',
        'header': <String, dynamic>{'User-Agent': 'changed/2.0'},
      },
    );
    final changedDoh = TvBoxConfig(
      spider: base.spider,
      sites: base.sites,
      rules: base.rules,
      ads: base.ads,
      headers: base.headers,
      doh: const <String>['https://dns.alidns.com/dns-query'],
    );

    expect(changedHeaders.configVersion, isNot(base.configVersion));
    expect(changedDoh.configVersion, isNot(base.configVersion));
    // 同样的 headers 只是键顺序不同，不应造成版本抖动。
    final sameHeaders = TvBoxConfig(
      spider: base.spider,
      sites: base.sites,
      doh: base.doh,
      rules: base.rules,
      ads: base.ads,
      headers: jsonDecode(
        '{"header":{"User-Agent":"demo/1.1"},"host":"hls.example.com"}',
      ) as Map<String, dynamic>,
    );
    expect(sameHeaders.configVersion, base.configVersion);
  });

  test('api 直接填 js 地址也算内核脚本源（drpy2/drpy3 写法）', () {
    TvBoxSite s(String? api) =>
        TvBoxSite(key: 'k', name: 'n', type: 3, api: api);

    expect(s('csp_DemoGuard').isSpiderSite, isTrue);
    expect(s('js_https://a.test/x.js').isSpiderSite, isTrue);
    expect(s('https://a.test/drpy2.min.js').isSpiderSite, isTrue);
    expect(s('https://a.test/drpy2.min.js?v=1').isSpiderSite, isTrue);
    // MacCMS JSON 接口不是脚本源
    expect(s('https://a.test/api.php/provide/vod/').isSpiderSite, isFalse);
    expect(s('https://a.test/api').isSpiderSite, isFalse);
    expect(s(null).isSpiderSite, isFalse);
  });
}
