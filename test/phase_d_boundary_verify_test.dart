import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/watch_migration.dart';

/// D-VERIFY-1：只做**证据**，不改业务代码。
///
/// 这份测试的目的不是「让迁移成功率变高」，而是把边界固定下来：
///   1. 订阅身份 = 归一化 URL；内容身份 = siteKey + vodId。二者不是一回事。
///   2. 同一 siteKey 出现在两条订阅里时，内容身份会**撞车** —— 这里如实断言撞车，
///      而不是假装能区分。
///   3. A4-MIGRATION 只按 siteKey 判定，歧义绝不自动写。
void main() {
  group('① 订阅身份：归一化后才是身份', () {
    test('大小写 / 尾斜杠 / fragment 不同的同一个 URL = 同一个身份', () {
      final DataIdentity a = DataIdentity.subscription('HTTP://TV.Example.COM/tv/');
      final DataIdentity b = DataIdentity.subscription('http://tv.example.com/tv#top');
      final DataIdentity c = DataIdentity.subscription('http://tv.example.com/tv');
      expect(a.value, b.value);
      expect(b.value, c.value);
      // 实际形态是 `subscription:sub:<归一化 URL 的 sha256 前 12 位>`，
      // 不是把 URL 原文塞进身份串（原文只在 BackupPackage 的 subscriptionUrls 里）。
      expect(a.value, startsWith('subscription:sub:'));
      expect(a.value, 'subscription:sub:${fingerprintUrl('http://tv.example.com/tv')}');
    });

    test('不同 URL = 不同订阅身份（换地址就是新条目）', () {
      final DataIdentity a = DataIdentity.subscription('http://a.example.com/tv');
      final DataIdentity b = DataIdentity.subscription('http://b.example.com/tv');
      expect(a.value, isNot(b.value));
    });

    test('内容身份与订阅身份无关：换 URL 不影响 siteKey:vodId', () {
      final DataIdentity content = DataIdentity.watch(siteKey: 'csp_A', vodId: '42');
      expect(content.value, 'watch:csp_A:42');
      expect(content.isContent, isTrue);
      expect(DataIdentity.subscription('http://a/tv').isContent, isFalse);
    });
  });

  group('② 内容身份撞车（已知边界，如实断言）', () {
    test('两条订阅提供同一 siteKey 时，收藏身份完全相同 —— 结构上无法区分来源', () {
      final DataIdentity fromA = DataIdentity.favorite(siteKey: 'csp_A', vodId: '42');
      final DataIdentity fromB = DataIdentity.favorite(siteKey: 'csp_A', vodId: '42');
      expect(fromA.value, fromB.value,
          reason: '同 siteKey + 同 vodId → 同一身份；来源差异只能靠 origin 文本记录，不能靠身份区分');
    });

    test('不同 siteKey（即使片名相同）= 不同身份，不会被合并', () {
      final DataIdentity a = DataIdentity.favorite(siteKey: 'csp_A', vodId: '42');
      final DataIdentity b = DataIdentity.favorite(siteKey: 'csp_B', vodId: '42');
      expect(a.value, isNot(b.value));
    });
  });

  group('③ A4-MIGRATION 边界', () {
    final SubscriptionShape shapeA = SubscriptionShape(
      url: 'http://a.example.com/tv',
      siteKeys: <String>{'csp_A', 'js_b'},
    );
    final SubscriptionShape shapeB = SubscriptionShape(
      url: 'http://b.example.com/tv',
      siteKeys: <String>{'csp_A2'},
    );
    // 与 shapeA 共享 csp_A 的第二条订阅：用来制造真实的歧义。
    final SubscriptionShape shapeDup = SubscriptionShape(
      url: 'http://c.example.com/tv',
      siteKeys: <String>{'csp_A'},
    );

    test('相同 siteKey、不同内容：按 siteKey 迁移，不看片名', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        <String, Object?>{
          'key': 'k1',
          'vodName': '同名电影',
          'siteKey': 'csp_A',
          'origin': '',
          'rev': 1,
        },
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[shapeA, shapeB],
        currentRev: 1,
      );
      expect(plan.rows.single.status, MigrationStatus.fill);
      expect(plan.rows.single.toOrigin, 'http://a.example.com/tv');
    });

    test('同一 siteKey 出现在两条订阅 = ambiguous，一条都不写', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        <String, Object?>{'key': 'k1', 'siteKey': 'csp_A', 'origin': '', 'rev': 1},
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[shapeA, shapeDup],
        currentRev: 1,
      );
      expect(plan.rows.single.status, MigrationStatus.ambiguous);
      final (List<Map<String, Object?>> applied, bool changed) =
          WatchMigration.apply(records, plan);
      expect(changed, isFalse, reason: '歧义不得自动写入');
      expect(applied.single['origin'], '');
      expect(applied.single['rev'], 1);
    });

    test('无 origin 的旧记录 + 唯一命中 = fill', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        <String, Object?>{'key': 'k1', 'siteKey': 'js_b'},
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[shapeA],
        currentRev: 1,
      );
      expect(plan.rows.single.status, MigrationStatus.fill);
      final (List<Map<String, Object?>> applied, bool changed) =
          WatchMigration.apply(records, plan);
      expect(changed, isTrue);
      expect(applied.single['origin'], 'http://a.example.com/tv');
    });

    test('无 siteKey 的记录不会被片名兜底', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        <String, Object?>{'key': 'k1', 'vodName': '同名电影', 'origin': ''},
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[shapeA],
        currentRev: 1,
      );
      expect(plan.rows.single.status, MigrationStatus.unmatched);
    });

    test('迁移前后对照表：数量 / key / 片名 / origin / originPrev / rev', () {
      final List<Map<String, Object?>> before = <Map<String, Object?>>[
        <String, Object?>{
          'key': 'k1',
          'vodName': '甲',
          'siteKey': 'csp_A',
          'origin': '',
          'rev': 1,
        },
        <String, Object?>{
          'key': 'k2',
          'vodName': '乙',
          'siteKey': 'csp_A2',
          'origin': 'http://old.example.com/tv',
          'rev': 3,
        },
        <String, Object?>{
          'key': 'k3',
          'vodName': '丙',
          'siteKey': 'csp_A',
          'origin': '',
          'rev': 1,
        },
      ];
      final MigrationPlan plan = WatchMigration.plan(
        records: before,
        subscriptions: <SubscriptionShape>[shapeA, shapeB, shapeDup],
        currentRev: 1,
      );
      final (List<Map<String, Object?>> after, bool changed) =
          WatchMigration.apply(before, plan);
      expect(changed, isTrue);
      expect(after.length, before.length, reason: '不得删记录');

      final StringBuffer table = StringBuffer()
        ..writeln('idx | key | vodName | status | origin(before -> after) | originPrev | rev(before -> after)');
      for (int i = 0; i < before.length; i++) {
        final Map<String, Object?> b = before[i];
        final Map<String, Object?> a = after[i];
        table.writeln(
          '$i | ${a['key']} | ${a['vodName']} | ${plan.rows[i].status.name} | '
          '${b['origin']} -> ${a['origin']} | ${a['originPrev'] ?? '-'} | '
          '${b['rev']} -> ${a['rev']}',
        );
      }
      // ignore: avoid_print
      print(table.toString());

      // key 与片名不得被改写
      for (int i = 0; i < before.length; i++) {
        expect(after[i]['key'], before[i]['key']);
        expect(after[i]['vodName'], before[i]['vodName']);
      }
      // ambiguous 的那条保持原样
      expect(plan.rows[2].status, MigrationStatus.ambiguous);
      expect(after[2]['origin'], '');
      expect(after[2]['rev'], 1);
    });

    test('重复执行幂等：第二次不再改动', () {
      final List<Map<String, Object?>> records = <Map<String, Object?>>[
        <String, Object?>{'key': 'k1', 'siteKey': 'csp_A', 'origin': '', 'rev': 1},
      ];
      final MigrationPlan first = WatchMigration.plan(
        records: records,
        subscriptions: <SubscriptionShape>[shapeA],
        currentRev: 1,
      );
      final (List<Map<String, Object?>> once, bool changed1) =
          WatchMigration.apply(records, first);
      expect(changed1, isTrue);
      final MigrationPlan second = WatchMigration.plan(
        records: once,
        subscriptions: <SubscriptionShape>[shapeA],
        currentRev: 2,
      );
      expect(second.rows.single.status, MigrationStatus.alreadyOk);
      final (List<Map<String, Object?>> twice, bool changed2) =
          WatchMigration.apply(once, second);
      expect(changed2, isFalse);
      expect(twice.single['rev'], once.single['rev']);
    });
  });
}
