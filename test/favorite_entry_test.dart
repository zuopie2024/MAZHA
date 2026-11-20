import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/data/data_identity.dart';
import 'package:m3_catvod/data/favorite_scope.dart';
import 'package:m3_catvod/data/favorites.dart';
import 'package:m3_catvod/data/subscription_ids.dart';
import 'package:m3_catvod/data/tombstones.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// D 阶段批次 A：收藏真实业务入口的身份解析规则。
///
/// 详情页按钮本身不拼身份串，全部交给 [resolveFavoriteScope] + `FavoritesStore`；
/// 所以这里验证的是**按钮实际会走的路径**，不是另写一套逻辑。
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

  Future<SubscriptionRecord> record(
    SubscriptionIdStore store,
    String url,
    Set<String> siteKeys,
  ) async {
    final String id = await store.ensure(url);
    await store.rememberSiteKeys(url, siteKeys);
    return store.byId(id)!;
  }

  group('作用域判定', () {
    test('唯一订阅认领该站点 → 绑定到该订阅', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final SubscriptionRecord r = await record(
        store,
        'https://a.example.com/tv',
        <String>{'csp_a'},
      );

      final FavoriteScope scope = resolveFavoriteScope(
        siteKey: 'csp_a',
        records: c.read(subscriptionIdsProvider),
      );

      expect(scope.scoped, isTrue);
      expect(scope.subscriptionId, r.id);
      expect(scope.origin, 'https://a.example.com/tv');
      expect(scope.reason, 'unique-subscription');
    });

    test('多条订阅都认领 → 用当前源地址打破平局', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      await record(store, 'https://a.example.com/tv', <String>{'csp_a'});
      final SubscriptionRecord b = await record(
        store,
        'https://b.example.com/tv',
        <String>{'csp_a'},
      );

      final FavoriteScope scope = resolveFavoriteScope(
        siteKey: 'csp_a',
        records: c.read(subscriptionIdsProvider),
        activeUrl: 'https://b.example.com/tv/',
      );

      expect(scope.subscriptionId, b.id);
      expect(scope.reason, 'active-subscription');
    });

    test('多条订阅都认领且没有当前源 → 不猜，退回无作用域', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      await record(store, 'https://a.example.com/tv', <String>{'csp_a'});
      await record(store, 'https://b.example.com/tv', <String>{'csp_a'});

      final FavoriteScope scope = resolveFavoriteScope(
        siteKey: 'csp_a',
        records: c.read(subscriptionIdsProvider),
      );

      expect(scope.scoped, isFalse);
      expect(scope.subscriptionId, isEmpty);
      expect(scope.reason, 'ambiguous-subscription');
    });

    test('没有订阅认领（单文件站源/直连）→ 无作用域', () async {
      final ProviderContainer c = await container();
      final FavoriteScope scope = resolveFavoriteScope(
        siteKey: 'js_solo',
        records: c.read(subscriptionIdsProvider),
      );
      expect(scope.scoped, isFalse);
      expect(scope.reason, 'no-subscription');
    });

    test('已删除（退役）的订阅不参与认领', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      await record(store, 'https://a.example.com/tv', <String>{'csp_a'});
      await store.detach('https://a.example.com/tv');

      final FavoriteScope scope = resolveFavoriteScope(
        siteKey: 'csp_a',
        records: c.read(subscriptionIdsProvider),
      );
      expect(scope.scoped, isFalse);
      expect(scope.reason, 'no-subscription');
    });

    test('来源标签只取主机名', () {
      expect(favoriteOriginLabel('https://a.example.com/tv'), 'a.example.com');
      expect(favoriteOriginLabel(''), isNull);
    });
  });

  group('收藏落库', () {
    test('带作用域收藏 → 身份是 favorite:<sub>:<site>:<vod> 且重启后仍在', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final SubscriptionRecord r = await record(
        store,
        'https://a.example.com/tv',
        <String>{'csp_a'},
      );
      final FavoriteScope scope = resolveFavoriteScope(
        siteKey: 'csp_a',
        records: c.read(subscriptionIdsProvider),
      );

      final FavoriteToggle result = await c
          .read(favoritesProvider.notifier)
          .toggle(
            siteKey: 'csp_a',
            vodId: '42',
            vodName: '示例片',
            sourceKey: scope.subscriptionId,
            origin: scope.origin,
            subscriptionId: scope.subscriptionId,
          );

      expect(result, FavoriteToggle.added);
      final Favorite saved = c.read(favoritesProvider).single;
      expect(
        saved.identity,
        'favorite:${r.id}:csp_a:42',
      );
      expect(saved.subscriptionId, r.id);
      expect(saved.sourceKey, r.id);

      // 重启：新容器只 load()，数据必须还在
      final ProviderContainer restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      await restarted.read(favoritesProvider.notifier).load();
      expect(restarted.read(favoritesProvider).single.identity, saved.identity);
    });

    test('跨订阅同 siteKey 同 vodId → 两条独立收藏，删一条不影响另一条', () async {
      final ProviderContainer c = await container();
      final SubscriptionIdStore store = c.read(subscriptionIdsProvider.notifier);
      final SubscriptionRecord a = await record(
        store,
        'https://a.example.com/tv',
        <String>{'csp_a'},
      );
      final SubscriptionRecord b = await record(
        store,
        'https://b.example.com/tv',
        <String>{'csp_a'},
      );
      final FavoritesStore favorites = c.read(favoritesProvider.notifier);

      for (final SubscriptionRecord r in <SubscriptionRecord>[a, b]) {
        await favorites.toggle(
          siteKey: 'csp_a',
          vodId: '42',
          vodName: '示例片',
          subscriptionId: r.id,
          origin: r.url,
        );
      }
      expect(c.read(favoritesProvider).length, 2);

      await favorites.remove(
        FavoritesStore.identityOf(
          siteKey: 'csp_a',
          vodId: '42',
          subscriptionId: a.id,
        ),
      );

      final List<Favorite> left = c.read(favoritesProvider);
      expect(left.length, 1);
      expect(left.single.subscriptionId, b.id);
      // 墓碑跟着作用域身份走，不会误伤另一条
      final List<Tombstone> stones = c.read(tombstonesProvider);
      expect(stones.length, 1);
      expect(
        stones.single.identity,
        FavoritesStore.identityOf(
          siteKey: 'csp_a',
          vodId: '42',
          subscriptionId: a.id,
        ),
      );
    });

    test('无作用域收藏退回旧身份（兼容历史数据）', () async {
      final ProviderContainer c = await container();
      await c.read(favoritesProvider.notifier).toggle(
        siteKey: 'js_solo',
        vodId: '7',
        vodName: '直连片',
      );
      expect(
        c.read(favoritesProvider).single.identity,
        DataIdentity.favorite(siteKey: 'js_solo', vodId: '7').value,
      );
    });

    test('取消收藏写墓碑，重启后不会被旧数据复活', () async {
      final ProviderContainer c = await container();
      final FavoritesStore favorites = c.read(favoritesProvider.notifier);
      await favorites.toggle(
        siteKey: 'csp_a',
        vodId: '42',
        vodName: '示例片',
        subscriptionId: 'sub_x',
      );
      final String identity = FavoritesStore.identityOf(
        siteKey: 'csp_a',
        vodId: '42',
        subscriptionId: 'sub_x',
      );
      await favorites.remove(identity);
      expect(c.read(favoritesProvider), isEmpty);

      final ProviderContainer restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      await restarted.read(tombstonesProvider.notifier).load();
      await restarted.read(favoritesProvider.notifier).load();
      await restarted.read(favoritesProvider.notifier).applyTombstones();
      expect(restarted.read(favoritesProvider), isEmpty);
      expect(restarted.read(tombstonesProvider).single.identity, identity);
    });
  });
}
