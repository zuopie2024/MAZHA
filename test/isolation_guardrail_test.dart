import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';

/// SOURCE-P2-05-R4 护栏 A：质量隔离名单必须绑定 `site.key`，且缺失要留痕。
///
/// 覆盖任务书要求的 5 个场景 + 去重（不刷屏）：
/// 1) 两个隔离 key 都存在；
/// 2) 隔离 key 缺失 → MISSING 日志含缺失 key；
/// 3) 显示名变化但 key 不变 → 仍视为存在；
/// 4) 显示名重复但 key 不同 → 只有 key 命中的那个被隔离；
/// 5) 配置里新增站源 → 名单不变、不误伤新源；
/// 6) 同一配置重复加载只记一次，配置变了再记一次。
void main() {
  setUp(resetIsolationAuditForTest);

  TvBoxSite site(String key, String name, {int searchable = 1}) => TvBoxSite(
    key: key,
    name: name,
    type: 3,
    api: 'csp_${key}Guard',
    searchable: searchable,
  );

  test('1. 两个隔离 key 都存在 → 无缺失且记 ok', () {
    final logs = <String>[];
    final line = auditIsolationKeys(
      configVersion: 'v1',
      siteKeys: ['玩偶', '新6V', 'AiDj', '视界'],
      sink: logs.add,
    );

    expect(missingIsolatedKeys(['新6V', 'AiDj']), isEmpty);
    expect(line, contains('$kIsolationAuditTag ok ver=v1'));
    expect(line, isNot(contains('MISSING')));
    expect(logs, hasLength(1));
  });

  test('2. 隔离 key 缺失 → MISSING 且带缺失 key 名', () {
    final logs = <String>[];
    final line = auditIsolationKeys(
      configVersion: 'v2',
      siteKeys: ['玩偶', '新6V', '视界'],
      sink: logs.add,
    );

    expect(missingIsolatedKeys(['玩偶', '新6V', '视界']), ['AiDj']);
    expect(line, contains('MISSING'));
    expect(line, contains('missing=AiDj'));
    expect(logs.single, line);
  });

  test('3. 显示名变化但 key 不变 → 仍视为存在（不按名称匹配）', () {
    // 上游把「🎧有声┃小说」改成别的展示名，key 仍是 新6V
    final line = auditIsolationKeys(
      configVersion: 'v3',
      siteKeys: ['新6V', 'AiDj'],
      sink: (_) {},
    );

    expect(line, contains('ok'));
    // 反向证明：拿显示名当 key 一定会"缺失"
    expect(missingIsolatedKeys(['❤️AI剧┃弹幕']), containsAll(['新6V', 'AiDj']));
  });

  test('4. 显示名重复但 key 不同 → 只有 key 命中者被隔离', () {
    const duplicatedName = '❤️AI剧┃弹幕';
    final sites = [
      site('AiDj', duplicatedName),
      site('AiDj2', duplicatedName), // 同名不同 key，不是隔离对象
    ];

    expect(missingIsolatedKeys(sites.map((s) => s.key)), ['新6V']);

    final isolated = [
      for (final s in sites)
        if (kAggregateQualityIsolated.containsKey(s.key)) s.key,
    ];
    expect(isolated, ['AiDj']);
    expect(kAggregateQualityIsolated.containsKey('AiDj2'), isFalse);
  });

  test('5. 配置里新增站源 → 名单不变、新源不被隔离', () {
    final before = missingIsolatedKeys(['新6V', 'AiDj']);
    final after = missingIsolatedKeys(['新6V', 'AiDj', 'brand_new_site']);

    expect(before, after);
    expect(kAggregateQualityIsolated.containsKey('brand_new_site'), isFalse);
    expect(kAggregateQualityIsolated.length, 2);
  });

  test('6. 同一配置重复加载只记一次，配置换了才再记', () {
    final logs = <String>[];
    final first = auditIsolationKeys(
      configVersion: 'v4',
      siteKeys: ['新6V', 'AiDj'],
      sink: logs.add,
    );
    final repeat = auditIsolationKeys(
      configVersion: 'v4',
      siteKeys: ['新6V', 'AiDj'],
      sink: logs.add,
    );
    final changed = auditIsolationKeys(
      configVersion: 'v5',
      siteKeys: ['新6V', 'AiDj'],
      sink: logs.add,
    );

    expect(first, isNotNull);
    expect(repeat, isNull, reason: '同一配置不应重复刷屏');
    expect(changed, contains('ver=v5'));
    expect(logs, hasLength(2));
  });
}
