import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/aggregate_search_coordinator.dart';
import 'package:m3_catvod/catvod/aggregate_models.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// B 阶段：取消是否真的下传到底层。
///
/// 这里不验证 Java 线程是否退出（那是真机日志的事），只验证**协调器这一层**：
/// taskId 会交给带句柄的搜索函数、超时/换会话/预算到点会调用 cancelSearch、
/// 取消是幂等的、旧会话迟到结果不会污染新会话。
void main() {
  SourceDescriptor source(String key) => SourceDescriptor(
    site: TvBoxSite(
      key: key,
      name: key,
      type: 3,
      api: 'csp_${key}Guard',
      searchable: 1,
    ),
    requiresLogin: false,
  );

  Vod vod(String name) => Vod(vodId: name, vodName: name);

  test('正常结束不触发取消，taskId 交给带句柄的搜索函数', () async {
    final handled = <String>[];
    final cancelled = <String>[];
    final coordinator = AggregateSearchCoordinator(
      search: (k, w) async => [vod('$k-$w')],
      searchTask: (k, w, taskId) async {
        handled.add(taskId);
        return [vod('$k-$w')];
      },
      cancelSearch: (taskId, reason) async {
        cancelled.add('$taskId:$reason');
        return true;
      },
      perSourceTimeout: const Duration(milliseconds: 200),
      overallBudget: const Duration(seconds: 2),
    );

    final session = await coordinator
        .run(
          keyword: 'kw',
          configVersion: 'test',
          sources: [source('a')],
        )
        .last;

    expect(handled, hasLength(1));
    expect(handled.single, contains('a'));
    expect(cancelled, isEmpty);
    expect(session.hits, hasLength(1));
  });

  test('单源超时后取消一次，reason=dart-timeout', () async {
    final cancelled = <String>[];
    final coordinator = AggregateSearchCoordinator(
      search: (k, w) => Completer<List<Vod>>().future,
      searchTask: (k, w, taskId) => Completer<List<Vod>>().future,
      cancelSearch: (taskId, reason) async {
        cancelled.add('$reason');
        return true;
      },
      perSourceTimeout: const Duration(milliseconds: 120),
      overallBudget: const Duration(seconds: 2),
    );

    final session = await coordinator
        .run(
          keyword: 'kw',
          configVersion: 'test',
          sources: [source('slow')],
        )
        .last;

    expect(cancelled, ['dart-timeout']);
    expect(
      session.sources.single.status,
      SourceSearchStatus.timeout,
    );
  });

  test('新关键词作废旧会话：旧任务被取消，且只取消一次', () async {
    final cancelled = <String>[];
    final coordinator = AggregateSearchCoordinator(
      search: (k, w) => Completer<List<Vod>>().future,
      searchTask: (k, w, taskId) => Completer<List<Vod>>().future,
      cancelSearch: (taskId, reason) async {
        cancelled.add('$taskId:$reason');
        return true;
      },
      perSourceTimeout: const Duration(seconds: 5),
      overallBudget: const Duration(seconds: 10),
    );

    final first = coordinator.run(
      keyword: 'one',
      configVersion: 'test',
      sources: [source('a')],
    );
    final firstDone = first.last;
    // 让第一轮真正进入 running 状态，拿到 taskId 再切词。
    await Future<void>.delayed(const Duration(milliseconds: 80));

    final second = await coordinator
        .run(
          keyword: 'two',
          configVersion: 'test',
          sources: [source('b')],
        )
        .last;
    await firstDone;

    expect(
      cancelled.where((c) => c.startsWith('s1-')),
      hasLength(1),
      reason: '旧会话的 a 源只应该被取消一次',
    );
    expect(cancelled.first, endsWith('superseded'));
    expect(
      second.sources.single.sourceKey,
      'b',
      reason: '新会话不应混入旧源',
    );
  });

  test('重复 cancel 幂等：不会抛异常，也不会重复取消同一任务', () async {
    final cancelled = <String>[];
    final coordinator = AggregateSearchCoordinator(
      search: (k, w) => Completer<List<Vod>>().future,
      searchTask: (k, w, taskId) => Completer<List<Vod>>().future,
      cancelSearch: (taskId, reason) async {
        cancelled.add(taskId);
        return true;
      },
      perSourceTimeout: const Duration(seconds: 5),
      overallBudget: const Duration(seconds: 10),
    );

    final stream = coordinator.run(
      keyword: 'kw',
      configVersion: 'test',
      sources: [source('a')],
    );
    final done = stream.last;
    await Future<void>.delayed(const Duration(milliseconds: 80));

    coordinator.cancel();
    coordinator.cancel();
    await done;

    expect(cancelled, hasLength(1));
  });

  test('预算到点取消剩余任务', () async {
    final cancelled = <String>[];
    final coordinator = AggregateSearchCoordinator(
      search: (k, w) => Completer<List<Vod>>().future,
      searchTask: (k, w, taskId) => Completer<List<Vod>>().future,
      cancelSearch: (taskId, reason) async {
        cancelled.add(reason);
        return true;
      },
      perSourceTimeout: const Duration(seconds: 5),
      overallBudget: const Duration(milliseconds: 200),
    );

    final session = await coordinator
        .run(
          keyword: 'kw',
          configVersion: 'test',
          sources: [source('a'), source('b')],
        )
        .last;

    expect(session.done, isTrue);
    expect(cancelled, contains('budget-expired'));
  });
}
