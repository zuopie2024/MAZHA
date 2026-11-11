import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';

/// SOURCE-P3-1：聚合搜索覆盖全部可搜索站源。
///
/// 这里只验"范围与策略"，不验真实网络：
/// 1) 配置里 `searchable=1` 的源全部进入聚合（不再被首批白名单/静态隔离收窄）；
/// 2) `searchable=0` 的源不进入（由配置排除，而不是我们猜的）；
/// 3) 协调器默认预算与 Java 侧调度器对齐（并发 6、单源 20s、整体 45s）；
/// 4) 进度口径：未完成时状态行带「已完成 x/y」。
TvBoxSite site(String key, {int searchable = 1, String? ext}) => TvBoxSite(
  key: key,
  name: '源$key',
  type: 3,
  api: 'csp_${key}Guard',
  ext: ext,
  searchable: searchable,
);

void main() {
  test('聚合范围 = 配置里全部 searchable 站源（31/48 场景）', () async {
    final sites = <TvBoxSite>[
      for (var i = 0; i < 31; i++) site('S$i'),
      for (var i = 0; i < 17; i++) site('N$i', searchable: 0),
    ];
    final container = ProviderContainer(
      overrides: [
        subscriptionProvider.overrideWith(
          (ref) async => TvBoxConfig(sites: sites),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(subscriptionProvider.future);

    final sources = container.read(aggregateSourcesProvider);
    expect(sources.length, 31);
    expect(sources.map((d) => d.key).toSet(), {
      for (var i = 0; i < 31; i++) 'S$i',
    });
    // P3-1：不再有静态质量隔离，未测试过的源也真实参与。
    expect(sources.every((d) => !d.isolated), isTrue);
    expect(sources.any((d) => d.key == 'N0'), isFalse);
  });

  test('历史质量隔离名单里的源照常参与（新6V / AiDj）', () async {
    final container = ProviderContainer(
      overrides: [
        subscriptionProvider.overrideWith(
          (ref) async => TvBoxConfig(
            sites: [
              site('新6V'),
              site('AiDj'),
              site('视界'),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(subscriptionProvider.future);

    final keys = container.read(aggregateSourcesProvider).map((d) => d.key);
    expect(keys, containsAll(<String>['新6V', 'AiDj', '视界']));
  });

  test('网盘类源仍标 requiresLogin（空结果归"需授权"而不是"无结果"）', () async {
    final container = ProviderContainer(
      overrides: [
        subscriptionProvider.overrideWith(
          (ref) async => TvBoxConfig(
            sites: [
              site('玩偶', ext: 'Cloud-drive'),
              site('视界'),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(subscriptionProvider.future);

    final sources = container.read(aggregateSourcesProvider);
    final play = sources.firstWhere((d) => d.key == '玩偶');
    expect(play.requiresLogin, isTrue);
    expect(sources.firstWhere((d) => d.key == '视界').requiresLogin, isFalse);
  });

  test('协调器默认预算与 Java 调度器对齐（6 并发 / 20s 单源 / 45s 整体）', () {
    final coordinator = AggregateSearchCoordinator(
      search: (siteKey, keyword) async => const <Vod>[],
      logger: (_) {},
    );
    expect(coordinator.concurrency, 6);
    expect(coordinator.perSourceTimeout, const Duration(seconds: 20));
    expect(coordinator.overallBudget, const Duration(seconds: 45));
  });

  test('未完成时会话状态行带「已完成 x/y」', () {
    const session = SearchSession(
      sessionId: 1,
      keyword: '测试',
      configVersion: 'v1',
      sources: [
        SourceSearchState(
          sourceKey: 'A',
          sourceName: '源A',
          status: SourceSearchStatus.hasResults,
          resultCount: 3,
        ),
        SourceSearchState(
          sourceKey: 'B',
          sourceName: '源B',
          status: SourceSearchStatus.searching,
        ),
        SourceSearchState(
          sourceKey: 'C',
          sourceName: '源C',
          status: SourceSearchStatus.timeout,
        ),
      ],
      hits: [],
      done: false,
      elapsedMs: 1200,
    );

    expect(session.settledCount, 2);
    expect(session.statusSummary, contains('已完成 2/3'));
    expect(session.statusSummary, contains('1 源有结果'));
    expect(session.statusSummary, contains('1 超时'));
  });
}
