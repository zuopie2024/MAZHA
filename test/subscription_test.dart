import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/config/subscription.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('订阅健康状态落盘', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('markHealth 写入失败原因，删除订阅时一并清掉', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = SubscriptionStore(prefs);
      await store.add('https://a/tvbox.json');
      await store.markHealth('https://a/tvbox.json', error: 'Failed host lookup');

      final health = store.health['https://a/tvbox.json'];
      expect(health, isNotNull);
      expect(health!.ok, isFalse);
      expect(health.error, contains('Failed host lookup'));

      await store.markHealth('https://a/tvbox.json');
      expect(store.health['https://a/tvbox.json']!.ok, isTrue);

      await store.remove('https://a/tvbox.json');
      expect(store.health, isEmpty);
    });
  });

  group('壳模式：不内置任何源', () {
    test('订阅工具里只有抽取规则，没有内置地址', () {
      expect(subscriptionLinkPattern.pattern, contains('https?://'));
      expect(kSubscriptionLinkBlocklist, isNotEmpty);
      expect(looksLikeConfigUrl('https://a.com/tvbox.json'), isTrue);
      expect(looksLikeConfigUrl('随便一段话'), isFalse);
      expect(looksLikeConfigUrl('{ "sites": [] }'), isTrue);
    });

    test('空白输入直接报错，不去联网', () async {
      final repository = CatVodRepository(dio: Dio());
      await expectLater(
        repository.parse('   '),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('输入解析（不联网的分支）', () {
    final repository = CatVodRepository(dio: Dio());

    test('直接粘 TVBox 配置 JSON 能解析出站点', () async {
      const json = '''
{
  // 订阅里常见的前置注释
  "spider": "./spider.jar;md5;abc",
  "sites": [
    {"key": "csp_AList", "name": "AList", "type": 3, "api": "csp_AList"},
    {"key": "js_a", "name": "JS源", "type": 3, "api": "https://x/a.js"}
  ]
}
''';
      final parsed = await repository.parse(json);
      expect(parsed.config.sites.length, 2);
      expect(parsed.config.sites.first.isSpiderSite, isTrue);
      expect(parsed.config.spider, contains('spider.jar'));
    });

    test('网页抽链接：丢图片/备案，保持顺序去重', () {
      const html = '''
<a href="https://a.com/tvbox.json">源1</a>
<a href="https://a.com/tvbox.json">源1 重复</a>
<a href="https://b.com/x.png">图</a>
<a href="https://beian.miit.gov.cn/x">备案</a>
''';
      final links = repository.extractLinks(html);
      expect(links, ['https://a.com/tvbox.json']);
    });

    test('spider 相对路径按配置地址解析', () {
      expect(
        repository.resolveSpider(
          './fty.jar;md5;3d1616',
          'https://x.com/box/m.json',
        ),
        'https://x.com/box/fty.jar;md5;3d1616',
        reason: 'md5 段必须原样交给内核，否则 jar 校验形同虚设',
      );
      expect(
        repository.resolveSpider(
          'https://cdn/a.jar',
          'https://x.com/box/m.json',
        ),
        'https://cdn/a.jar',
      );
      expect(
        repository.resolveSpider('a.jar|b.jar', 'https://x.com/dir/m.json'),
        'https://x.com/dir/a.jar',
      );
      expect(
        repository.resolveSpider(
          'https://cdn/a.jar;md5;ABC123;foo;bar',
          'https://x.com/dir/m.json',
        ),
        'https://cdn/a.jar;md5;ABC123',
        reason: 'md5 后面的附加字段丢弃',
      );
    });

    test('JSON 提取：能容忍前后多余文字', () {
      expect(extractFirstJsonText('说明文字 {"sites":[]} 结尾'), isNotNull);
      expect(extractFirstJsonText('没有 JSON'), isNull);
    });
  });

  group('TVBox 配置模型', () {
    test('sites/parses/lives 解析 + 合并去重', () {
      final config = TvBoxConfig.fromJson({
        'sites': [
          {'key': 'csp_AList', 'name': 'AList', 'type': 3, 'api': 'csp_AList'},
          {'key': 'js_a', 'name': 'JS源', 'type': 3, 'api': 'https://x/a.js'},
        ],
        'parses': [
          {'name': '解析一', 'type': 1, 'url': 'https://jx/1'},
        ],
        'lives': [
          {'name': '央视', 'url': 'https://live/cctv'},
        ],
      });
      expect(config.isValid, isTrue);
      expect(config.sites.length, 2);
      expect(config.parses.single.name, '解析一');

      final merged = config.merge(
        TvBoxConfig.fromJson({
          'sites': [
            {'key': 'csp_AList', 'name': '重复', 'type': 3, 'api': 'csp_AList'},
            {
              'key': 'other',
              'name': '新源',
              'type': 0,
              'api': 'https://x/api.php',
            },
          ],
        }),
      );
      expect(merged.sites.length, 3, reason: '同 key 只保留先到的');
      expect(merged.sites.first.name, 'AList');
    });

    test('多订阅合并：按顺序合并、冲突先到者胜、spider 取先到的非空', () {
      final a = TvBoxConfig.fromJson({
        'spider': 'https://cdn/a.jar;md5;aaa',
        'sites': [
          {'key': 'Dm84', 'name': '巴士', 'type': 3, 'api': 'csp_Dm84Guard'},
        ],
      });
      final b = TvBoxConfig.fromJson({
        'spider': 'https://cdn/b.jar',
        'sites': [
          {'key': 'Dm84', 'name': '巴士(重复)', 'type': 3, 'api': 'csp_Dm84Guard'},
          {'key': '玩偶', 'name': '玩偶哥哥', 'type': 3, 'api': 'csp_WoGGGuard'},
        ],
      });
      final merged = a.merge(b);
      expect(merged.sites.map((site) => site.key), ['Dm84', '玩偶']);
      expect(merged.sites.first.name, '巴士');
      expect(merged.spider, 'https://cdn/a.jar;md5;aaa');
    });
  });

  group('播放地址拆分（与原版 TVBox 口径一致）', () {
    test(r'$$$ 分线路、# 分集、$ 分名与地址', () {
      final vod = Vod.fromJson({
        'vod_id': '1',
        'vod_name': '示例',
        'vod_play_from': r'线路一$$$线路二',
        'vod_play_url': r'第1集$a1#第2集$a2$$$正片$x1#花絮$x2#',
      });
      final groups = vod.episodeGroups;
      expect(groups.length, 2);
      expect(groups.first.flag, '线路一');
      expect(groups.first.episodes.first.name, '第1集');
      expect(groups.first.episodes.first.url, 'a1');
      expect(groups[1].episodes.length, 2, reason: '结尾空段要丢掉');
    });

    test('playerContent 直连与解析线路', () {
      final direct = PlayerContent.fromJson({
        'parse': 0,
        'url': 'https://a/b.m3u8',
        'header': {'Referer': 'https://a'},
      });
      expect(direct.isDirect, isTrue);
      expect(direct.header['Referer'], 'https://a');

      final parsed = PlayerContent.fromJson({
        'parse': 1,
        'playUrl': 'https://jx/?u=x',
      });
      expect(parsed.isDirect, isFalse);
      expect(parsed.playUrl, isNotEmpty);
    });
  });
}
