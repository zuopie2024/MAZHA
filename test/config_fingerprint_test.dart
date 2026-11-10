import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/config_fingerprint.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// SOURCE-P2-06-1：配置指纹的字段覆盖与规范化。
///
/// 这组测试要证明两件事：
/// 1. **配置真的变了，指纹一定变**（ext / type / api / searchable / quickSearch /
///    filterable / playerType / spider / hosts / parses）；
/// 2. **配置没变，指纹不能无故变**（字段书写顺序、Map 键顺序、站点顺序、
///    JSON 序列化顺序、显示名）。
void main() {
  TvBoxSite site(
    String key, {
    String? name,
    int type = 3,
    String? api,
    String? ext,
    int searchable = 1,
    int quickSearch = 0,
    int filterable = 0,
    int playerType = 0,
  }) {
    return TvBoxSite(
      key: key,
      name: name ?? key,
      type: type,
      api: api ?? 'csp_${key}Guard',
      ext: ext,
      searchable: searchable,
      quickSearch: quickSearch,
      filterable: filterable,
      playerType: playerType,
    );
  }

  TvBoxConfig config(
    List<TvBoxSite> sites, {
    String? spider,
    List<String> hosts = const [],
    List<TvBoxParse> parses = const [],
    List<TvBoxLive> lives = const [],
  }) {
    return TvBoxConfig(
      spider: spider,
      sites: sites,
      hosts: hosts,
      parses: parses,
      lives: lives,
    );
  }

  group('字段变化必须改变指纹', () {
    test('ext 改变 → 变化', () {
      final a = config([site('玩偶', ext: 'https://a.example/share')]);
      final b = config([site('玩偶', ext: 'https://b.example/share')]);
      expect(a.configVersion, isNot(b.configVersion));
    });

    test('type 改变 → 变化', () {
      final a = config([site('视界', type: 3)]);
      final b = config([site('视界', type: 4)]);
      expect(a.configVersion, isNot(b.configVersion));
    });

    test('api 改变 → 变化', () {
      final a = config([site('光影', api: 'csp_App99Guard')]);
      final b = config([site('光影', api: 'csp_AppgzGuard')]);
      expect(a.configVersion, isNot(b.configVersion));
    });

    test('searchable 改变 → 变化', () {
      final a = config([site('奶酪', searchable: 1)]);
      final b = config([site('奶酪', searchable: 0)]);
      expect(a.configVersion, isNot(b.configVersion));
    });

    test('quickSearch / filterable / playerType 改变 → 变化', () {
      final base = config([site('海绵')]);
      final quick = config([site('海绵', quickSearch: 1)]);
      final filter = config([site('海绵', filterable: 1)]);
      final player = config([site('海绵', playerType: 1)]);
      final versions = {
        base.configVersion,
        quick.configVersion,
        filter.configVersion,
        player.configVersion,
      };
      expect(versions.length, 4, reason: '每个行为字段都要独立进指纹');
    });

    test('共用段 spider / hosts / parses 改变 → 变化', () {
      final base = config([site('玩偶')], spider: 'https://x/a.jar');
      expect(base.configVersion,
          isNot(config([site('玩偶')], spider: 'https://x/b.jar').configVersion));
      expect(base.configVersion,
          isNot(config([site('玩偶')], spider: 'https://x/a.jar', hosts: ['a->b'])
              .configVersion));
      expect(
          base.configVersion,
          isNot(config([site('玩偶')], spider: 'https://x/a.jar', parses: [
            const TvBoxParse(name: 'p', type: 1, url: 'https://p.example'),
          ]).configVersion));
    });

    test('parses 顺序改变 → 变化（解析器按顺序尝试）', () {
      const p1 = TvBoxParse(name: 'p1', type: 1, url: 'https://p1');
      const p2 = TvBoxParse(name: 'p2', type: 1, url: 'https://p2');
      final a = config([site('玩偶')], parses: [p1, p2]);
      final b = config([site('玩偶')], parses: [p2, p1]);
      expect(a.configVersion, isNot(b.configVersion));
    });
  });

  group('无关或等价的变化不得改变指纹', () {
    test('显示名改变 → 不变（内核按 key 找站，name 只用于展示）', () {
      final a = config([site('AiDj', name: 'AiDj')]);
      final b = config([site('AiDj', name: '❤️AI剧┃弹幕')]);
      expect(a.configVersion, b.configVersion);
    });

    test('ext 是 JSON 且键顺序不同 → 不变', () {
      final a = config([site('UC', ext: '{"json":"https://a","name":"uc"}')]);
      final b = config([site('UC', ext: '{"name":"uc","json":"https://a"}')]);
      expect(a.configVersion, b.configVersion);
    });

    test('嵌套 ext 的键顺序不同 → 不变', () {
      final a = config([
        site('YpanSo', ext: '{"json":"https://a","opt":{"x":1,"y":2}}'),
      ]);
      final b = config([
        site('YpanSo', ext: '{"opt":{"y":2,"x":1},"json":"https://a"}'),
      ]);
      expect(a.configVersion, b.configVersion);
    });

    test('站点书写顺序不同 → 不变（按 key 排序后入哈希）', () {
      final a = config([site('玩偶'), site('视界'), site('光影')]);
      final b = config([site('光影'), site('玩偶'), site('视界')]);
      expect(a.configVersion, b.configVersion);
    });

    test('hosts 顺序不同 → 不变', () {
      final a = config([site('玩偶')], hosts: ['a->b', 'c->d']);
      final b = config([site('玩偶')], hosts: ['c->d', 'a->b']);
      expect(a.configVersion, b.configVersion);
    });

    test('lives 变化 → 不变（直播不影响点播搜索与回源）', () {
      final a = config([site('玩偶')]);
      final b = config([site('玩偶')], lives: [
        const TvBoxLive(name: 'live', url: 'https://l'),
      ]);
      expect(a.configVersion, b.configVersion);
    });

    test('同一配置重复计算 → 稳定', () {
      final c = config([site('玩偶', ext: '{"a":1}'), site('视界')]);
      final first = c.configVersion;
      for (var i = 0; i < 5; i++) {
        expect(config([site('玩偶', ext: '{"a":1}'), site('视界')]).configVersion,
            first);
      }
      expect(c.configVersion, first);
    });
  });

  group('双分量：内容变化 vs 启用集合变化', () {
    final all = [site('玩偶'), site('视界'), site('seed')];

    test('停用 seed → version 变化，且变化类型是 enabled', () {
      final full = fingerprintOf(config(all));
      final disabled = fingerprintOf(config(all), disabledSites: {'seed'});
      expect(disabled.version, isNot(full.version));
      expect(disabled.changeKindFrom(full), 'enabled');
      expect(disabled.hasDisabled, isTrue);
      expect(disabled.enabledCount, 2);
      expect(disabled.siteCount, 3);
    });

    test('停用集合与「订阅里本来就没有 seed」不是同一个版本', () {
      final disabled = fingerprintOf(config(all), disabledSites: {'seed'});
      final absent = fingerprintOf(config([site('玩偶'), site('视界')]));
      // 启用段一致（同样的两个站 + 同样的共用段）……
      expect(disabled.enabled, absent.enabled);
      // ……但内容段不同（48 站 vs 47 站不能被当成同一份配置）。
      expect(disabled.content, isNot(absent.content));
      expect(disabled.version, isNot(absent.version));
    });

    test('内容字段变化 → content 段变化', () {
      final before = fingerprintOf(config([site('玩偶', ext: 'a')]));
      final after = fingerprintOf(config([site('玩偶', ext: 'b')]));
      expect(after.content, isNot(before.content));
      expect(after.changeKindFrom(before), isNot('enabled'));
    });

    test('完全相同 → none，且 version 退化为单个摘要', () {
      final a = fingerprintOf(config(all));
      final b = fingerprintOf(config(all));
      expect(b.changeKindFrom(a), 'none');
      expect(a.hasDisabled, isFalse);
      expect(a.version, 'fp2:${a.content}');
      expect(a.version.split('.').length, 1);
      expect(a.version, isNot('${a.content}.${a.enabled}'));
    });

    test('算法版本前缀：v2 串带 fp2:、分量 32 位十六进制，v1 串永不相等', () {
      final a = fingerprintOf(config(all));
      expect(a.version, startsWith('fp2:'));
      expect(a.content.length, 32);
      expect(a.enabled.length, 32);
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(a.content), isTrue);

      final withDisabled = fingerprintOf(config(all), disabledSites: {'seed'});
      expect(withDisabled.version, startsWith('fp2:'));
      expect(withDisabled.version.contains('.'), isTrue);

      // SOURCE-P2-06-1 真实产物（FNV-1a 32、无前缀）必须被判为不同版本。
      const v1 = '3f2d72b0.c22a73a8';
      expect(a.version == v1, isFalse);
      expect(withDisabled.version == v1, isFalse);
    });
  });

  group('秘密不进日志', () {
    test('describe() 只有摘要与计数，不出现 ext 里的 token', () {
      const secret = 'quark_token_SUPER_SECRET_123';
      final fingerprint = fingerprintOf(
        config([
          site('玩偶', ext: '{"token":"$secret","json":"https://a"}'),
        ]),
      );
      final line = fingerprint.describe();
      expect(line.contains(secret), isFalse);
      expect(line.contains('玩偶'), isFalse);
      expect(line, contains('sites=1'));
      expect(line, contains('ver='));
    });
  });

  group('契约：stale 判定与来源身份不被指纹破坏', () {
    test('版本不同 → stale；相同或为空 → 不算 stale', () {
      final hit = AggregateHit(
        site: site('玩偶', ext: 'a'),
        vod: const Vod(vodId: '/voddetail/134272.html', vodName: '救下蛟龙'),
        configVersion: 'aa.bb',
      );
      expect(isHitStale(hit, 'aa.bb'), isFalse);
      expect(isHitStale(hit, 'cc.dd'), isTrue);
      expect(isHitStale(hit, ''), isFalse, reason: '空版本不判 stale（兼容旧结果）');
    });

    test('玩偶路径式 vodId 原样保留，跨源同 vodId 不冲突', () {
      final wogg = AggregateHit(
        site: site('玩偶'),
        vod: const Vod(vodId: '/voddetail/134272.html', vodName: 'x'),
      );
      final other = AggregateHit(
        site: site('视界'),
        vod: const Vod(vodId: '134272', vodName: 'x'),
      );
      expect(wogg.vodId, '/voddetail/134272.html');
      expect(wogg.identity, isNot(other.identity));
      expect(wogg.identity, '玩偶|/voddetail/134272.html');
    });
  });
}
