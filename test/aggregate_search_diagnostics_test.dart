import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// B-3：失败分类与调度结果必须**对得上账**。
///
/// 这几条用例锁的是不变式，不是文案：
/// - `AGG summary` 里的 `kinds=` 必须覆盖每一个失败来源（fail + timeout + busy
///   + network 的和 == kinds 的计数和），否则「82 条 class-missing」这类结论
///   就没了依据；
/// - `accounted == planned` 且 `ok=true`：每个参战源都有明确终态，不静默丢源；
/// - 缺类（`Didn't find class`）必须归到 `spider-class-missing`，不许漂到
///   `unknown`，也不许被当成超时。
SourceDescriptor _desc(String key) => SourceDescriptor(
  site: TvBoxSite(key: key, name: key, type: 3, api: 'csp_$key'),
  requiresLogin: false,
);

List<String> _lines() => <String>[];

void main() {
  test('缺类错误归到 spider-class-missing，账目闭合', () async {
    final List<String> logs = _lines();
    final coordinator = AggregateSearchCoordinator(
      search: (site, kw) async {
        throw PlatformException(
          code: 'error',
          message:
              'java.lang.IllegalStateException: 站点「$site」的 spider 加载失败：'
              'Didn\'t find class "com.github.catvod.spider.csp_$site" on path: '
              'DexPathList[[zip file "/data/user/0/com.m3catvod/files/catvod/fallback-spider.jar"]]',
        );
      },
      concurrency: 2,
      perSourceTimeout: const Duration(seconds: 2),
      overallBudget: const Duration(seconds: 5),
      logger: logs.add,
    );

    await coordinator
        .run(sources: <SourceDescriptor>[_desc('A'), _desc('B')], keyword: 'k', configVersion: 'test')
        .drain<void>();

    final String summary = logs.firstWhere((l) => l.startsWith('AGG summary'));
    expect(summary, contains('fail=2'));
    expect(summary, contains('spider-class-missing:2'));
    expect(summary, contains('accounted=2 ok=true'));
    // 不许出现 unknown 漂移
    expect(summary, contains('unknown=0'));
  });

  test('超时与源忙分别计数，不混进失败类', () async {
    final List<String> logs = _lines();
    final coordinator = AggregateSearchCoordinator(
      search: (site, kw) async {
        if (site == 'Slow') {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return const <Vod>[];
        }
        if (site == 'Busy') {
          throw PlatformException(
            code: 'busy',
            message: 'android.os.BusyException: 源站正在被占用',
          );
        }
        return <Vod>[Vod(vodId: '1', vodName: 'ok')];
      },
      concurrency: 3,
      perSourceTimeout: const Duration(milliseconds: 80),
      overallBudget: const Duration(seconds: 5),
      logger: logs.add,
    );

    await coordinator
        .run(
          sources: <SourceDescriptor>[_desc('Fast'), _desc('Slow'), _desc('Busy')],
          keyword: 'k', configVersion: 'test',
        )
        .drain<void>();

    final String summary = logs.firstWhere((l) => l.startsWith('AGG summary'));
    expect(summary, contains('hit=1'));
    expect(summary, contains('timeout=1'));
    expect(summary, contains('accounted=3 ok=true'));
    // kinds 里要能看到 timeout，且 busy 不被算成 fail
    expect(summary, contains('timeout:1'));
    expect(summary, contains('fail=0'));
  });

  test('计划行写明动态预算、运行时分布与低期望源数量', () async {
    final List<String> logs = _lines();
    final coordinator = AggregateSearchCoordinator(
      search: (site, kw) async => const <Vod>[],
      concurrency: 2,
      logger: logs.add,
    );

    await coordinator
        .run(sources: <SourceDescriptor>[_desc('A')], keyword: 'k', configVersion: 'test')
        .drain<void>();

    final String plan = logs.firstWhere((l) => l.startsWith('AGG plan'));
    expect(plan, contains('dyn='));
    expect(plan, contains('by_runtime=java:1'));
    expect(plan, contains('expect=known:'));
    expect(plan, contains('per_src_ms='));
  });

  test('预算到点后没出队的源记入 notpart，账目仍闭合', () async {
    final List<String> logs = _lines();
    final coordinator = AggregateSearchCoordinator(
      search: (site, kw) async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        return const <Vod>[];
      },
      concurrency: 1,
      perSourceTimeout: const Duration(seconds: 5),
      overallBudget: const Duration(milliseconds: 60),
      logger: logs.add,
    );

    await coordinator
        .run(
          sources: <SourceDescriptor>[_desc('A'), _desc('B'), _desc('C'), _desc('D')],
          keyword: 'k',
          configVersion: 'test',
        )
        .drain<void>();

    final summary = logs.firstWhere((l) => l.startsWith('AGG summary'));
    expect(summary, contains('planned=4'));
    expect(summary, contains('budget=expired'));
    // 关键不变式：4 个参战源全都有明确终态，没有被静默丢掉的
    expect(summary, contains('accounted=4 ok=true'));
    final int notpart =
        int.parse(RegExp(r'notpart=(\d+)').firstMatch(summary)!.group(1)!);
    expect(notpart, greaterThan(0));
  });

  test('重复 site.key 只算一个源，dups 写进计划行与汇总行', () async {
    final List<String> logs = _lines();
    final coordinator = AggregateSearchCoordinator(
      search: (site, kw) async => const <Vod>[],
      concurrency: 2,
      logger: logs.add,
    );

    await coordinator
        .run(
          sources: <SourceDescriptor>[_desc('A'), _desc('A'), _desc('B')],
          keyword: 'k',
          configVersion: 'test',
        )
        .drain<void>();

    final String plan = logs.firstWhere((l) => l.startsWith('AGG plan'));
    expect(plan, contains('src=2 dups=1'));
    final String summary = logs.firstWhere((l) => l.startsWith('AGG summary'));
    // 去重后账目必须闭合：2 个唯一源、2 条终态，不能出现「丢了 1 个源」
    expect(summary, contains('src=2 planned=2 dups=1'));
    expect(summary, contains('accounted=2 ok=true'));
  });
}
