import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/config/tvbox_config.dart';
import 'package:m3_catvod/providers/catvod_providers.dart';
import 'package:m3_catvod/providers/history_providers.dart';
import 'package:m3_catvod/providers/history_scope.dart';
import 'package:m3_catvod/providers/subscription_providers.dart';

/// 假仓库：`parse` 的返回时机可控，用来验证「迟到结果不得覆盖新源」。
class _FakeRepository extends CatVodRepository {
  _FakeRepository() : super(api: null);

  final Map<String, Completer<ParsedConfig>> pending = {};
  final List<String> parsedUrls = [];
  TvBoxConfig? applied;

  @override
  Future<ParsedConfig> parse(String input) {
    parsedUrls.add(input);
    final completer = pending.putIfAbsent(input, Completer<ParsedConfig>.new);
    return completer.future;
  }

  @override
  Future<int> applyConfig(TvBoxConfig config) async {
    applied = config;
    return config.sites.length;
  }
}

TvBoxConfig _config(String tag, List<String> siteKeys) => TvBoxConfig(
  sites: [
    for (final key in siteKeys)
      TvBoxSite(key: key, name: '$tag-$key', type: 3, api: 'csp_$key'),
  ],
);

ParsedConfig _parsed(String url, TvBoxConfig config) =>
    ParsedConfig(config: config, sourceUrl: url, elapsedMs: 1);

/// 控制器里的 `_activate` 是异步的，`parse` 不在 read 的同一微任务里被调用。
/// 等到假仓库真的收到请求再断言，避免用固定 sleep 猜时序。
Future<void> _waitParse(_FakeRepository repo, String url) async {
  for (var i = 0; i < 200; i++) {
    if (repo.pending.containsKey(url)) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('parse($url) 从未被调用，已收到 ${repo.parsedUrls}');
}

void main() {
  group('sourceKeyOf', () {
    test('稳定且区分不同 URL', () {
      expect(sourceKeyOf('http://a/tv'), sourceKeyOf('http://a/tv'));
      expect(sourceKeyOf('http://a/tv'), isNot(sourceKeyOf('http://b/tv')));
      expect(sourceKeyOf('  '), '');
      expect(sourceKeyOf('http://a/tv'), startsWith('src_'));
    });
  });

  group('ActiveSourceController', () {
    late _FakeRepository repo;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      repo = _FakeRepository();
      container = ProviderContainer(
        overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
      );
      await container.read(subscriptionListProvider.notifier).load();
    });

    tearDown(() => container.dispose());

    test('启动只解析当前源，不碰其它已保存源', () async {
      await container.read(subscriptionListProvider.notifier).add('http://a/tv');
      await container
          .read(subscriptionListProvider.notifier)
          .add('http://b/tv', makeActive: false);

      // 订阅是后写入的，控制器只在首次 build 时读 activeUrl：
      // 生产路径由 subscription_view 显式 reloadCurrent()，测试里等价于 invalidate。
      container.invalidate(activeSourceProvider);
      final future = container.read(activeSourceProvider.future);
      await _waitParse(repo, 'http://a/tv');
      expect(repo.parsedUrls, ['http://a/tv']);

      repo.pending['http://a/tv']!.complete(
        _parsed('http://a/tv', _config('A', ['s1', 's2'])),
      );
      final active = await future;

      expect(active.phase, ActiveSourcePhase.ready);
      expect(active.url, 'http://a/tv');
      expect(active.siteCount, 2);
      expect(repo.applied?.sites.map((s) => s.key), ['s1', 's2']);
      expect(repo.parsedUrls, ['http://a/tv'], reason: '不得解析非当前源');
    });

    test('切换 A→B→C：A/B 的迟到结果都被丢弃', () async {
      await container.read(subscriptionListProvider.notifier).add('http://a/tv');
      container.invalidate(activeSourceProvider);
      final initial = container.read(activeSourceProvider.future);
      await _waitParse(repo, 'http://a/tv');
      repo.pending['http://a/tv']!.complete(
        _parsed('http://a/tv', _config('A', ['a1'])),
      );
      await initial;

      final switchB = container
          .read(activeSourceProvider.notifier)
          .switchTo('http://b/tv');
      await _waitParse(repo, 'http://b/tv');
      final switchC = container
          .read(activeSourceProvider.notifier)
          .switchTo('http://c/tv');
      await _waitParse(repo, 'http://c/tv');

      // C 先回来
      repo.pending['http://c/tv']!.complete(
        _parsed('http://c/tv', _config('C', ['c1', 'c2', 'c3'])),
      );
      await switchC;
      // B 后回来，必须被丢弃
      repo.pending['http://b/tv']!.complete(
        _parsed('http://b/tv', _config('B', ['b1'])),
      );
      await switchB;

      final active = container.read(activeSourceProvider).value!;
      expect(active.url, 'http://c/tv');
      expect(active.siteCount, 3);
      expect(container.read(subscriptionListProvider).activeUrl, 'http://c/tv');
    });

    test('解析失败停在 failed，不回退到其他源', () async {
      await container.read(subscriptionListProvider.notifier).add('http://a/tv');
      container.invalidate(activeSourceProvider);
      final initial = container.read(activeSourceProvider.future);
      await _waitParse(repo, 'http://a/tv');
      repo.pending['http://a/tv']!.complete(
        _parsed('http://a/tv', _config('A', ['a1'])),
      );
      await initial;

      final switchB = container
          .read(activeSourceProvider.notifier)
          .switchTo('http://b/tv');
      await _waitParse(repo, 'http://b/tv');
      repo.pending['http://b/tv']!.completeError(const FormatException('boom'));
      await switchB;

      final active = container.read(activeSourceProvider).value!;
      expect(active.phase, ActiveSourcePhase.failed);
      expect(active.config, isNull);
      expect(active.url, 'http://b/tv');
      // 失败不写坏「当前使用源」这条持久状态
      expect(container.read(subscriptionListProvider).activeUrl, 'http://a/tv');
    });
  });

  group('visibleWatchHistoryProvider', () {
    late _FakeRepository repo;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      repo = _FakeRepository();
      container = ProviderContainer(
        overrides: [catVodRepositoryProvider.overrideWithValue(repo)],
      );
      await container.read(subscriptionListProvider.notifier).load();
      await container.read(subscriptionListProvider.notifier).add('http://a/tv');
      // 订阅是后写入的，控制器只在首次 build 时读 activeUrl：
      // 生产路径由 subscription_view 显式 reloadCurrent()，测试里等价于 invalidate。
      container.invalidate(activeSourceProvider);
      final future = container.read(activeSourceProvider.future);
      await _waitParse(repo, 'http://a/tv');
      repo.pending['http://a/tv']!.complete(
        _parsed('http://a/tv', _config('A', ['siteA'])),
      );
      await future;
    });

    tearDown(() => container.dispose());

    WatchRecord record({required String sourceKey, required String siteKey}) =>
        WatchRecord(
          sourceKey: sourceKey,
          siteKey: siteKey,
          vodId: 'v1',
          vodName: '片',
          vodPic: '',
          flag: '线路',
          episodeName: '第1集',
          episodeUrl: 'http://cdn/1.m3u8',
          positionMs: 1000,
          durationMs: 10000,
          updatedAt: 1,
        );

    test('只显示当前源的记录；旧记录按 siteKey 归属', () {
      final current = sourceKeyOf('http://a/tv');
      container.read(watchHistoryProvider.notifier).state = [
        record(sourceKey: 'src_other', siteKey: 'siteA'),
        record(sourceKey: current, siteKey: 'siteA'),
        record(sourceKey: '', siteKey: 'siteA'),
        record(sourceKey: '', siteKey: 'siteNotInA'),
      ];
      final visible = container.read(visibleWatchHistoryProvider);
      expect(visible.length, 2);
      expect(visible.map((r) => r.sourceKey).toSet(), {current, ''});
    });

    test('没有可用源时不展示任何记录', () {
      final fresh = ProviderContainer(
        overrides: [
          catVodRepositoryProvider.overrideWithValue(_FakeRepository()),
        ],
      );
      addTearDown(fresh.dispose);
      expect(fresh.read(visibleWatchHistoryProvider), isEmpty);
    });
  });
}
