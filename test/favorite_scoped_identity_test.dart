import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/backup_package.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/favorite_migration.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D-REPAIR-1 / P0：收藏身份必须落在**订阅作用域**内。
///
/// 覆盖任务书点名的 12 个场景。所有断言只走数据层，不依赖 UI。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<ProviderContainer> container() async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(subscriptionIdsProvider.notifier).load();
    await c.read(tombstonesProvider.notifier).load();
    await c.read(favoritesProvider.notifier).load();
    return c;
  }

  group('订阅 id 稳定性', () {
    test('场景4：同一订阅重复导入只生成一个 id', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      const String url = 'https://cdn.example.com/box.json';

      final String first = await store.ensure(url);
      final String second = await store.ensure(url);
      final String third = await store.ensure('https://cdn.example.com/box.json/');

      expect(first, isNotEmpty);
      expect(second, first);
      // 末尾斜杠归一化后是同一个订阅
      expect(third, first);
      expect(c.read(subscriptionIdsProvider).length, 1);
    });

    test('场景3：同一订阅 URL 变化后 id 不变', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String id = await store.ensure('https://old.example.com/tv');

      final String moved = await store.rebind(
        'https://old.example.com/tv',
        'https://new.example.com/tv',
      );

      expect(moved, id);
      expect(store.byUrl('https://new.example.com/tv')?.id, id);
      expect(store.byUrl('https://old.example.com/tv'), isNull);
    });

    test('场景5：两个订阅 URL 相同 → 是同一个订阅（同 id），配置差异不改变身份', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String a = await store.ensure(
        'https://same.example.com/tv',
        siteKeys: <String>{'csp_A'},
      );
      final String b = await store.ensure(
        'https://same.example.com/tv',
        siteKeys: <String>{'csp_A', 'csp_B'},
      );

      expect(a, b);
      // 站点集合会被更新（后一次解析结果覆盖），但 id 不变
      expect(store.byId(a)?.siteKeys, <String>{'csp_A', 'csp_B'});
    });
  });

  group('跨订阅身份不碰撞', () {
    test('场景1：两个订阅相同 siteKey、相同 vodId → 两个身份', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore ids = c.read(subscriptionIdsProvider.notifier);
      final String subA = await ids.ensure(
        'https://a.example.com/tv',
        siteKeys: <String>{'csp_same'},
      );
      final String subB = await ids.ensure(
        'https://b.example.com/tv',
        siteKeys: <String>{'csp_same'},
      );
      expect(subA, isNot(subB));

      final FavoritesStore favorites = c.read(favoritesProvider.notifier);
      await favorites.toggle(
        siteKey: 'csp_same',
        vodId: '42',
        vodName: '同名片',
        subscriptionId: subA,
      );
      await favorites.toggle(
        siteKey: 'csp_same',
        vodId: '42',
        vodName: '同名片',
        subscriptionId: subB,
      );

      expect(c.read(favoritesProvider).length, 2);
      final Set<String> identities = c
          .read(favoritesProvider)
          .map((Favorite f) => f.identity)
          .toSet();
      expect(identities.length, 2);
      expect(identities.every((String i) => i.startsWith('favorite:sub_')), isTrue);
      // 旧的、会在两个订阅间碰撞的身份不再出现
      expect(identities.contains('favorite:csp_same:42'), isFalse);
    });

    test('场景2：两个订阅相同 siteKey、不同 vodId → 两个身份', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore ids = c.read(subscriptionIdsProvider.notifier);
      final String subA = await ids.ensure(
        'https://a.example.com/tv',
        siteKeys: <String>{'csp_same'},
      );
      final FavoritesStore favorites = c.read(favoritesProvider.notifier);

      await favorites.toggle(
        siteKey: 'csp_same',
        vodId: '1',
        vodName: '甲',
        subscriptionId: subA,
      );
      await favorites.toggle(
        siteKey: 'csp_same',
        vodId: '2',
        vodName: '乙',
        subscriptionId: subA,
      );

      expect(c.read(favoritesProvider).length, 2);
      expect(favorites.contains(siteKey: 'csp_same', vodId: '1', subscriptionId: subA), isTrue);
      expect(favorites.contains(siteKey: 'csp_same', vodId: '2', subscriptionId: subA), isTrue);
    });

    test('取消收藏写的墓碑与新身份一致（否则旧数据会复活）', () async {
      final ProviderContainer c = await container();
      final String sub = await c
          .read(subscriptionIdsProvider.notifier)
          .ensure('https://a.example.com/tv', siteKeys: <String>{'csp_A'});
      final FavoritesStore favorites = c.read(favoritesProvider.notifier);

      await favorites.toggle(
        siteKey: 'csp_A',
        vodId: '42',
        vodName: '甲',
        subscriptionId: sub,
      );
      final String identity = c.read(favoritesProvider).single.identity;
      await favorites.toggle(
        siteKey: 'csp_A',
        vodId: '42',
        vodName: '甲',
        subscriptionId: sub,
      );

      expect(c.read(favoritesProvider), isEmpty);
      final List<String> tombstoned = c
          .read(tombstonesProvider)
          .map((Tombstone t) => t.identity)
          .toList();
      expect(tombstoned, <String>[identity]);
      // 旧格式墓碑没有出现（它是错的：对不上作用域身份）
      expect(tombstoned.contains('favorite:csp_A:42'), isFalse);
    });
  });

  group('旧收藏迁移', () {
    Favorite legacy(String identity, {String siteKey = 'csp_A', String vodId = '42'}) =>
        Favorite(
          identity: identity,
          siteKey: siteKey,
          vodId: vodId,
          vodName: '同名片',
          createdAt: 1,
          updatedAt: 1,
          rev: 1,
        );

    test('场景6：唯一匹配订阅 → migrate，且只改身份与版本', () async {
      final SubscriptionIdStore ids = SubscriptionIdStore();
      final String sub = await (() async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ProviderContainer c = ProviderContainer();
        addTearDown(c.dispose);
        await c.read(subscriptionIdsProvider.notifier).load();
        return c.read(subscriptionIdsProvider.notifier).ensure(
          'https://a.example.com/tv',
          siteKeys: <String>{'csp_A'},
        );
      })();
      final List<SubscriptionRecord> records = <SubscriptionRecord>[
        SubscriptionRecord(
          id: sub,
          url: 'https://a.example.com/tv',
          firstSeen: 1,
          siteKeys: <String>{'csp_A'},
        ),
      ];

      final FavoriteMigrationPlan plan = FavoriteMigration.plan(
        favorites: <Favorite>[legacy('favorite:csp_A:42')],
        subscriptions: records,
      );
      expect(plan.count(FavoriteMigrationStatus.migrate), 1);

      final FavoriteMigrationResult result = FavoriteMigration.apply(
        favorites: <Favorite>[legacy('favorite:csp_A:42')],
        plan: plan,
      );
      expect(result.changed, isTrue);
      final Favorite migrated = result.favorites.single;
      expect(migrated.identity, 'favorite:$sub:csp_A:42');
      expect(migrated.subscriptionId, sub);
      expect(migrated.rev, 2);
      expect(migrated.vodName, '同名片');
      expect(migrated.siteKey, 'csp_A');
      expect(migrated.vodId, '42');
      expect(ids, isNotNull);
    });

    test('场景7：同一 siteKey 命中多个订阅 → ambiguous，apply 不改', () {
      final List<SubscriptionRecord> records = <SubscriptionRecord>[
        const SubscriptionRecord(
          id: 'sub_a',
          url: 'https://a.example.com/tv',
          firstSeen: 1,
          siteKeys: <String>{'csp_A'},
        ),
        const SubscriptionRecord(
          id: 'sub_b',
          url: 'https://b.example.com/tv',
          firstSeen: 2,
          siteKeys: <String>{'csp_A'},
        ),
      ];
      final List<Favorite> input = <Favorite>[legacy('favorite:csp_A:42')];
      final FavoriteMigrationPlan plan = FavoriteMigration.plan(
        favorites: input,
        subscriptions: records,
      );

      expect(plan.count(FavoriteMigrationStatus.ambiguous), 1);
      final FavoriteMigrationResult result = FavoriteMigration.apply(
        favorites: input,
        plan: plan,
      );
      expect(result.changed, isFalse);
      expect(result.favorites.single.identity, 'favorite:csp_A:42');
    });

    test('场景8：一个订阅都不命中 → unmatched，保留旧身份与记录', () {
      final List<Favorite> input = <Favorite>[
        legacy('favorite:csp_MISSING:9', siteKey: 'csp_MISSING', vodId: '9'),
      ];
      final FavoriteMigrationPlan plan = FavoriteMigration.plan(
        favorites: input,
        subscriptions: const <SubscriptionRecord>[
          SubscriptionRecord(
            id: 'sub_a',
            url: 'https://a.example.com/tv',
            firstSeen: 1,
            siteKeys: <String>{'csp_A'},
          ),
        ],
      );
      expect(plan.count(FavoriteMigrationStatus.unmatched), 1);
      final FavoriteMigrationResult result = FavoriteMigration.apply(
        favorites: input,
        plan: plan,
      );
      expect(result.changed, isFalse);
      expect(result.favorites.length, 1);
      expect(result.favorites.single.identity, 'favorite:csp_MISSING:9');
    });

    test('场景9：迁移重复执行幂等（第二次 changed=false）', () {
      const List<SubscriptionRecord> records = <SubscriptionRecord>[
        SubscriptionRecord(
          id: 'sub_a',
          url: 'https://a.example.com/tv',
          firstSeen: 1,
          siteKeys: <String>{'csp_A'},
        ),
      ];
      final List<Favorite> input = <Favorite>[legacy('favorite:csp_A:42')];

      final FavoriteMigrationPlan first = FavoriteMigration.plan(
        favorites: input,
        subscriptions: records,
      );
      final FavoriteMigrationResult once = FavoriteMigration.apply(
        favorites: input,
        plan: first,
      );
      final FavoriteMigrationPlan second = FavoriteMigration.plan(
        favorites: once.favorites,
        subscriptions: records,
      );
      final FavoriteMigrationResult twice = FavoriteMigration.apply(
        favorites: once.favorites,
        plan: second,
      );

      expect(second.count(FavoriteMigrationStatus.alreadyScoped), 1);
      expect(twice.changed, isFalse);
      expect(twice.favorites.single.identity, once.favorites.single.identity);
      expect(twice.favorites.single.rev, once.favorites.single.rev);
      expect(twice.favorites.length, 1);
    });

    test('场景10：旧墓碑跟随身份迁移，且能被新身份挡住复活', () {
      const String oldIdentity = 'favorite:csp_A:42';
      const String newIdentity = 'favorite:sub_a:csp_A:42';
      final List<Tombstone> current = <Tombstone>[
        const Tombstone(
          identity: oldIdentity,
          kind: DataKind.favorite,
          deletedAt: 100,
          deviceId: 'dev-1',
          rev: 5,
          confirmedBy: <String>{'dev-1'},
        ),
      ];

      final List<Tombstone> rekeyed = FavoriteMigration.rekeyTombstones(
        current,
        <String, String>{oldIdentity: newIdentity},
      );

      expect(rekeyed.length, 1);
      expect(rekeyed.single.identity, newIdentity);
      expect(rekeyed.single.rev, 5);
      expect(rekeyed.single.confirmedBy, <String>{'dev-1'});

      // 旧身份墓碑不再存在 → 不会误伤；新身份墓碑挡住旧数据复活
      final Set<String> tombstoned =
          BackupMerge.tombstoneIdentities(rekeyed);
      expect(tombstoned.contains(oldIdentity), isFalse);
      expect(tombstoned.contains(newIdentity), isTrue);
    });

    test('目标身份已存在时不合并，保留两条（collision）', () {
      const List<SubscriptionRecord> records = <SubscriptionRecord>[
        SubscriptionRecord(
          id: 'sub_a',
          url: 'https://a.example.com/tv',
          firstSeen: 1,
          siteKeys: <String>{'csp_A'},
        ),
      ];
      final List<Favorite> input = <Favorite>[
        legacy('favorite:csp_A:42'),
        Favorite(
          identity: 'favorite:sub_a:csp_A:42',
          siteKey: 'csp_A',
          vodId: '42',
          vodName: '同名片',
          subscriptionId: 'sub_a',
          createdAt: 2,
          updatedAt: 2,
          rev: 3,
        ),
      ];

      final FavoriteMigrationPlan plan = FavoriteMigration.plan(
        favorites: input,
        subscriptions: records,
      );
      expect(plan.count(FavoriteMigrationStatus.collision), 1);
      final FavoriteMigrationResult result = FavoriteMigration.apply(
        favorites: input,
        plan: plan,
      );
      expect(result.changed, isFalse);
      expect(result.favorites.length, 2);
    });
  });

  group('备份与同步的跨订阅合并', () {
    Map<String, Object?> favoriteJson(String identity, String subId, String origin) =>
        <String, Object?>{
          'identity': identity,
          'siteKey': 'csp_same',
          'vodId': '42',
          'vodName': '同名片',
          'vodPic': '',
          'sourceKey': 'src_x',
          'origin': origin,
          'subscriptionId': subId,
          'createdAt': 1,
          'updatedAt': 1,
          'rev': 2,
        };

    test('场景11：BackupMerge 不把跨订阅同名记录当成同一条', () {
      final Map<String, Object?> a = favoriteJson(
        'favorite:sub_a:csp_same:42',
        'sub_a',
        'https://a.example.com/tv',
      );
      final Map<String, Object?> b = favoriteJson(
        'favorite:sub_b:csp_same:42',
        'sub_b',
        'https://b.example.com/tv',
      );

      final List<Map<String, Object?>> merged = BackupMerge.merge(
        <Map<String, Object?>>[a],
        <Map<String, Object?>>[b],
        const <String>{},
      );

      expect(merged.length, 2);
      expect(
        merged.map((Map<String, Object?> m) => m['identity']).toSet(),
        <String>{'favorite:sub_a:csp_same:42', 'favorite:sub_b:csp_same:42'},
      );
    });

    test('场景12：WebDAV 侧同 siteKey 的两条记录合并后仍是两条', () {
      // SyncEngine 合并走的就是 BackupMerge.merge + BackupSnapshot；
      // 这里直接覆盖同一入口（远端与本地各一条，siteKey/vodId 相同、订阅不同）。
      final Map<String, Object?> local = favoriteJson(
        'favorite:sub_a:csp_same:42',
        'sub_a',
        'https://a.example.com/tv',
      );
      final Map<String, Object?> remote = favoriteJson(
        'favorite:sub_b:csp_same:42',
        'sub_b',
        'https://b.example.com/tv',
      );
      final BackupSnapshot localSnapshot = BackupSnapshot(
        favorites: <Map<String, Object?>>[local],
      );
      final BackupSnapshot remoteSnapshot = BackupSnapshot(
        favorites: <Map<String, Object?>>[remote],
      );

      final List<Map<String, Object?>> merged = BackupMerge.merge(
        localSnapshot.favorites,
        remoteSnapshot.favorites,
        BackupMerge.tombstoneIdentities(const <Tombstone>[]),
      );
      expect(merged.length, 2);
      // 同 rev 但内容不同（origin/subscriptionId 不同）→ 记冲突而不是静默覆盖
      final BackupPreview preview = BackupMerge.preview(
        current: localSnapshot,
        incoming: remoteSnapshot,
        tombstonedIdentities: const <String>{},
      );
      expect(preview.added, 1);
      expect(preview.skipped, 0);
    });

    test('同身份、同 rev 但来源不同 → 记冲突，不覆盖', () {
      final Map<String, Object?> a = favoriteJson(
        'favorite:sub_a:csp_same:42',
        'sub_a',
        'https://a.example.com/tv',
      );
      final Map<String, Object?> b = favoriteJson(
        'favorite:sub_a:csp_same:42',
        'sub_a',
        'https://mirror.example.com/tv',
      );
      final BackupPreview preview = BackupMerge.preview(
        current: BackupSnapshot(favorites: <Map<String, Object?>>[a]),
        incoming: BackupSnapshot(favorites: <Map<String, Object?>>[b]),
        tombstonedIdentities: const <String>{},
      );
      expect(preview.conflicts, 1);
      final List<Map<String, Object?>> merged = BackupMerge.merge(
        <Map<String, Object?>>[a],
        <Map<String, Object?>>[b],
        const <String>{},
      );
      expect(merged.single['origin'], 'https://a.example.com/tv');
    });
  });
}
