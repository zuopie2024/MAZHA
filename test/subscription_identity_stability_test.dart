import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/favorite_migration.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D-REPAIR-3 / A5：订阅身份的**稳定性**验收（12 条）。
///
/// 纪律：这些用例一律走真实的 [SubscriptionIdStore] + 真实
/// `SharedPreferences`（只把存储介质换成内存实现，读写路径、JSON 编码、
/// 串行闸门都是生产代码），不使用内存假对象，也不 mock store 本身。
///
/// 「进程重启」在这里的口径：新建一个 `ProviderContainer`（新 notifier、
/// 新内存状态），只从 prefs 里 `load()` 回来 —— 与真实重启的差别仅是进程号。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SubscriptionIdStore.debugIdGenerator = null;
  });

  tearDown(() {
    SubscriptionIdStore.debugIdGenerator = null;
  });

  Future<ProviderContainer> fresh() async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(subscriptionIdsProvider.notifier).load();
    await c.read(tombstonesProvider.notifier).load();
    await c.read(favoritesProvider.notifier).load();
    return c;
  }

  /// 模拟「杀进程再启动」：丢掉旧容器，只保留 prefs。
  Future<ProviderContainer> restart(ProviderContainer old) async {
    old.dispose();
    return fresh();
  }

  group('A1 身份生成', () {
    test('1. 进程重启后：同 URL 拿回原 id，新 URL 生成新 id', () async {
      ProviderContainer c = await fresh();
      final String idA = await c
          .read(subscriptionIdsProvider.notifier)
          .ensure('https://a.example.com/tv');

      c = await restart(c);
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String again = await store.ensure('https://a.example.com/tv');
      final String idB = await store.ensure('https://b.example.com/tv');

      expect(again, idA, reason: '重启后同一订阅必须还是同一个身份');
      expect(idB, isNot(idA));
      expect(store.byId(idA), isNotNull);
      // 落盘格式带 id，重启后 byId 仍可查
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(SubscriptionIdStore.storeKey), contains(idA));
    });

    test('2. 同一毫秒连续创建多个订阅：id 互不相同', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      // 同步连打，时间戳完全相同（毫秒级），旧实现就会撞车
      final List<Future<String>> jobs = <Future<String>>[
        for (int i = 0; i < 6; i++) store.ensure('https://s$i.example.com/tv'),
      ];
      final List<String> ids = await Future.wait(jobs);
      expect(ids.toSet().length, ids.length);
      expect(c.read(subscriptionIdsProvider).length, 6);
    });

    test('3. 并发 ensure：同 URL 只产生一个身份', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final List<String> ids = await Future.wait(<Future<String>>[
        for (int i = 0; i < 5; i++) store.ensure('https://same.example.com/tv'),
      ]);
      expect(ids.toSet().length, 1);
      expect(c.read(subscriptionIdsProvider).length, 1);
    });

    test('11. 碰撞检测与重试：生成器一直返回重复值时仍得到唯一 id', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String first = await store.ensure('https://x.example.com/tv');

      // 强制下一次生成与现有 id 相同（模拟碰撞）
      SubscriptionIdStore.debugIdGenerator = () => first;
      final String second = await store.ensure('https://y.example.com/tv');

      expect(second, isNot(first));
      expect(c.read(subscriptionIdsProvider).length, 2);
    });

    test('12. 旧数据升级兼容：无 retired 字段的旧记录仍可读写', () async {
      // 旧版本写入的格式：只有 id/url/firstSeen/siteKeys，id 是 sub_<ms>_<seq>
      SharedPreferences.setMockInitialValues(<String, Object>{
        SubscriptionIdStore.storeKey:
            '[{"id":"sub_mwn6c66g_1dyy","url":"https://legacy.example.com/tv",'
                '"firstSeen":1700000000000,"siteKeys":["csp_a"]}]',
      });
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);

      final SubscriptionRecord? legacy = store.byId('sub_mwn6c66g_1dyy');
      expect(legacy, isNotNull);
      expect(legacy!.active, isTrue);
      // 旧 id 继续被复用，不因升级而重新生成
      expect(
        await store.ensure('https://legacy.example.com/tv'),
        'sub_mwn6c66g_1dyy',
      );
      // 旧记录也参与候选判定
      expect(
        store.candidatesForSiteKey('csp_a').map((SubscriptionRecord r) => r.id),
        <String>['sub_mwn6c66g_1dyy'],
      );
    });
  });

  group('A2 改绑（rebind）', () {
    test('5. 改绑后 id 不变；收藏身份不变', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String id = await store.ensure('https://old.example.com/tv');
      await c
          .read(favoritesProvider.notifier)
          .toggle(
            siteKey: 'csp_a',
            vodId: '42',
            vodName: '甲',
            subscriptionId: id,
          );
      final String identityBefore = FavoritesStore.identityOf(
        siteKey: 'csp_a',
        vodId: '42',
        subscriptionId: id,
      );

      final RebindResult result = await store.rebindChecked(
        'https://old.example.com/tv',
        'https://new.example.com/tv',
      );

      expect(result.conflict, isFalse);
      expect(result.id, id);
      expect(store.byUrl('https://new.example.com/tv')?.id, id);
      expect(store.byUrl('https://old.example.com/tv'), isNull);
      // ID 没变 → 收藏身份自然没变，仍能命中
      expect(
        c
            .read(favoritesProvider.notifier)
            .contains(siteKey: 'csp_a', vodId: '42', subscriptionId: id),
        isTrue,
      );
      expect(
        FavoritesStore.identityOf(
          siteKey: 'csp_a',
          vodId: '42',
          subscriptionId: id,
        ),
        identityBefore,
      );
    });

    test('改绑生产入口：SubscriptionNotifier.replaceUrl 保持顺序/当前源/健康状态',
        () async {
      final ProviderContainer c = await fresh();
      final SubscriptionNotifier subs = c.read(
        subscriptionListProvider.notifier,
      );
      await subs.load();
      await subs.add('https://one.example.com/tv', makeActive: false);
      await subs.add('https://two.example.com/tv');
      await subs.markHealth(
        'https://two.example.com/tv',
        error: 'boom',
      );
      final String idBefore = await c
          .read(subscriptionIdsProvider.notifier)
          .ensure('https://two.example.com/tv');

      final SubscriptionReplaceResult result = await subs.replaceUrl(
        'https://two.example.com/tv',
        'https://two-new.example.com/tv',
      );

      expect(result.status, SubscriptionReplaceStatus.replaced);
      expect(result.subscriptionId, idBefore);
      expect(subs.state.urls, <String>[
        'https://one.example.com/tv',
        'https://two-new.example.com/tv',
      ]);
      expect(subs.state.activeUrl, 'https://two-new.example.com/tv');
      expect(subs.state.health['https://two-new.example.com/tv']?.ok, isFalse);
      expect(subs.state.health.containsKey('https://two.example.com/tv'), isFalse);
    });

    test('改绑冲突：新地址已属于另一条订阅时拒绝，两条都不动', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionNotifier subs = c.read(
        subscriptionListProvider.notifier,
      );
      await subs.load();
      await subs.add('https://one.example.com/tv', makeActive: false);
      await subs.add('https://two.example.com/tv');
      final SubscriptionIdStore ids = c.read(subscriptionIdsProvider.notifier);
      final String one = await ids.ensure('https://one.example.com/tv');
      final String two = await ids.ensure('https://two.example.com/tv');

      final SubscriptionReplaceResult result = await subs.replaceUrl(
        'https://two.example.com/tv',
        'https://one.example.com/tv',
      );

      expect(result.status, SubscriptionReplaceStatus.duplicateUrl);
      expect(subs.state.urls.length, 2);
      expect(ids.byUrl('https://one.example.com/tv')?.id, one);
      expect(ids.byUrl('https://two.example.com/tv')?.id, two);
    });

    test('改绑后旧地址的身份不再被占用（不会误认领旧收藏）', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore ids = c.read(subscriptionIdsProvider.notifier);
      final String id = await ids.ensure('https://old.example.com/tv');
      await ids.rebind('https://old.example.com/tv', 'https://new.example.com/tv');

      // 旧地址现在是一个「没见过的地址」：重新添加它必须拿到**新**身份
      final String freshId = await ids.ensure('https://old.example.com/tv');
      expect(freshId, isNot(id));
    });
  });

  group('A3 删除（detach）', () {
    test('7. detach 后同 URL 重新导入拿回原 id', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      const String url = 'https://same.example.com/tv';
      final String id = await store.ensure(url, siteKeys: <String>{'csp_a'});

      await store.detach(url);
      expect(store.byUrl(url), isNull, reason: '退役记录不算在用订阅');
      expect(store.byId(id)!.active, isFalse);
      expect(store.byId(id)!.siteKeys, contains('csp_a'), reason: '退役不清站点集合');

      final String again = await store.ensure(url);
      expect(again, id, reason: '同 URL 重导入 = 原订阅回来了');
      expect(store.byId(id)!.active, isTrue);
    });

    test('7b. detach 后不同 URL 不会复用退役 id', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String id = await store.ensure('https://gone.example.com/tv');
      await store.detach('https://gone.example.com/tv');

      final String other = await store.ensure('https://other.example.com/tv');
      expect(other, isNot(id));
      expect(store.byId(id)!.active, isFalse);
    });

    test('8. 删除订阅不删除收藏与墓碑（生产入口 SubscriptionNotifier.remove）',
        () async {
      final ProviderContainer c = await fresh();
      final SubscriptionNotifier subs = c.read(
        subscriptionListProvider.notifier,
      );
      await subs.load();
      await subs.add('https://keep.example.com/tv');
      final String id = await c
          .read(subscriptionIdsProvider.notifier)
          .ensure('https://keep.example.com/tv');
      await c
          .read(favoritesProvider.notifier)
          .toggle(
            siteKey: 'csp_a',
            vodId: '7',
            vodName: '乙',
            subscriptionId: id,
          );
      await c
          .read(tombstonesProvider.notifier)
          .record(
            identity: DataIdentity.favoriteScoped(
              subscriptionId: id,
              siteKey: 'csp_a',
              vodId: '8',
            ),
            dataRev: 2,
            deviceId: await c.read(tombstonesProvider.notifier).deviceId(),
          );

      await subs.remove('https://keep.example.com/tv');

      expect(subs.state.urls, isEmpty);
      expect(
        c
            .read(favoritesProvider.notifier)
            .contains(siteKey: 'csp_a', vodId: '7', subscriptionId: id),
        isTrue,
        reason: '删订阅不是删收藏',
      );
      expect(
        c.read(tombstonesProvider).any(
          (Tombstone t) => t.identity.endsWith('csp_a:8'),
        ),
        isTrue,
        reason: '墓碑必须保留，否则旧数据会把删掉的条目复活',
      );
      expect(
        c.read(subscriptionIdsProvider.notifier).byId(id)!.active,
        isFalse,
      );
    });

    test('退役订阅不参与旧收藏归属判定（不得自动认领）', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final String id = await store.ensure(
        'https://gone.example.com/tv',
        siteKeys: <String>{'csp_a'},
      );
      await store.detach('https://gone.example.com/tv');

      expect(store.candidatesForSiteKey('csp_a'), isEmpty);
      expect(
        store
            .candidatesForSiteKey('csp_a', includeRetired: true)
            .map((SubscriptionRecord r) => r.id),
        <String>[id],
      );

      // 迁移预览：旧收藏没有候选 → unmatched，保留旧身份
      final FavoriteMigrationPlan plan = FavoriteMigration.plan(
        favorites: <Favorite>[
          Favorite(
            identity: 'favorite:csp_a:9',
            siteKey: 'csp_a',
            vodId: '9',
            vodName: '丙',
            createdAt: 1,
            updatedAt: 1,
            rev: 1,
          ),
        ],
        subscriptions: store.candidatesForSiteKey('csp_a'),
      );
      expect(
        plan.rows.single.status,
        FavoriteMigrationStatus.unmatched,
      );
    });
  });

  group('A4 同 URL 不同配置', () {
    test('9. 同 URL 视为同一订阅，但 siteKeys 只做并集、不覆盖', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      const String url = 'https://same.example.com/tv';

      final String id = await store.ensure(url, siteKeys: <String>{'csp_a'});
      final String again = await store.ensure(url, siteKeys: <String>{'csp_b'});

      expect(again, id);
      // 关键：旧的 csp_a 不能被覆盖掉，否则挂在它下面的收藏会立刻变 unmatched
      expect(store.byId(id)!.siteKeys, <String>{'csp_a', 'csp_b'});
      expect(c.read(subscriptionIdsProvider).length, 1);
    });

    test('10. siteKeys 累加后，同 siteKey 多订阅 → 迁移判成歧义而不是乱并', () async {
      final ProviderContainer c = await fresh();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      await store.ensure('https://a.example.com/tv', siteKeys: <String>{'csp_x'});
      await store.ensure('https://b.example.com/tv', siteKeys: <String>{'csp_x'});
      await store.rememberSiteKeys('https://a.example.com/tv', <String>{'csp_y'});

      expect(store.candidatesForSiteKey('csp_x').length, 2);
      expect(
        store.byUrl('https://a.example.com/tv')!.siteKeys,
        <String>{'csp_x', 'csp_y'},
      );

      final FavoriteMigrationPlan plan = FavoriteMigration.plan(
        favorites: <Favorite>[
          Favorite(
            identity: 'favorite:csp_x:11',
            siteKey: 'csp_x',
            vodId: '11',
            vodName: '丁',
            createdAt: 1,
            updatedAt: 1,
            rev: 1,
          ),
        ],
        subscriptions: store.candidatesForSiteKey('csp_x'),
      );
      expect(plan.rows.single.status, FavoriteMigrationStatus.ambiguous);
      final FavoriteMigrationResult applied = FavoriteMigration.apply(
        favorites: <Favorite>[
          Favorite(
            identity: 'favorite:csp_x:11',
            siteKey: 'csp_x',
            vodId: '11',
            vodName: '丁',
            createdAt: 1,
            updatedAt: 1,
            rev: 1,
          ),
        ],
        plan: plan,
      );
      expect(applied.changed, isFalse, reason: '歧义不得自动合并');
    });
  });
}
