import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_retry.dart';

/// P6：TMDB 网络层的重试与短期缓存。
void main() {
  group('retryTmdb', () {
    test('首次成功不重试', () async {
      int calls = 0;
      final String value = await retryTmdb(() async {
        calls++;
        return 'ok';
      }, base: Duration.zero);
      expect(value, 'ok');
      expect(calls, 1);
    });

    test('连续失败后成功：按次数重试并最终返回值', () async {
      int calls = 0;
      final String value = await retryTmdb(() async {
        calls++;
        if (calls < 3) {
          throw StateError('net');
        }
        return 'recovered';
      }, base: Duration.zero, maxJitterMs: 0);
      expect(value, 'recovered');
      expect(calls, 3);
    });

    test('全部失败：抛出最后一次错误，且调用次数等于 attempts', () async {
      int calls = 0;
      await expectLater(
        retryTmdb<int>(() async {
          calls++;
          throw StateError('boom $calls');
        }, attempts: 3, base: Duration.zero, maxJitterMs: 0),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'boom 3',
          ),
        ),
      );
      expect(calls, 3);
    });

    test('retryIf 返回 false 时立即放弃（401 不该重试）', () async {
      int calls = 0;
      await expectLater(
        retryTmdb<int>(() async {
          calls++;
          throw const FormatException('auth');
        }, attempts: 5, base: Duration.zero, retryIf: (Object _) => false),
        throwsFormatException,
      );
      expect(calls, 1);
    });

    test('onRetry 报出每次等待，退避按 2 的幂增长', () async {
      final List<Duration> waits = <Duration>[];
      await expectLater(
        retryTmdb<int>(() async {
          throw StateError('x');
        },
            attempts: 3,
            base: const Duration(milliseconds: 10),
            maxJitterMs: 0,
            onRetry: (int attempt, Object _, Duration wait) => waits.add(wait)),
        throwsStateError,
      );
      expect(waits.map((Duration d) => d.inMilliseconds).toList(), <int>[10, 20]);
    });
  });

  group('TmdbTtlCache', () {
    test('未过期命中、过期失效', () {
      DateTime now = DateTime(2026, 12, 1, 12);
      final TmdbTtlCache<String, int> cache = TmdbTtlCache<String, int>(
        ttl: const Duration(minutes: 10),
        clock: () => now,
      );
      cache.write('a', 1);
      expect(cache.read('a'), 1);
      now = now.add(const Duration(minutes: 9));
      expect(cache.read('a'), 1);
      now = now.add(const Duration(minutes: 2));
      expect(cache.read('a'), isNull);
    });

    test('容量上限按 LRU 淘汰最久未用', () {
      final TmdbTtlCache<String, int> cache = TmdbTtlCache<String, int>(
        ttl: const Duration(minutes: 10),
        maxEntries: 2,
      );
      cache.write('a', 1);
      cache.write('b', 2);
      expect(cache.read('a'), 1); // a 变成最近使用
      cache.write('c', 3); // 淘汰 b
      expect(cache.read('a'), 1);
      expect(cache.read('b'), isNull);
      expect(cache.read('c'), 3);
    });

    test('memoize 并发只打一次网络', () async {
      final TmdbTtlCache<String, int> cache = TmdbTtlCache<String, int>(
        ttl: const Duration(minutes: 10),
      );
      int loads = 0;
      Future<int> load() async {
        loads++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return 42;
      }

      final List<int> results = await Future.wait(<Future<int>>[
        cache.memoize('k', load),
        cache.memoize('k', load),
        cache.memoize('k', load),
      ]);
      expect(results, <int>[42, 42, 42]);
      expect(loads, 1);
      expect(cache.length, 1);
    });

    test('clear 清空且长度归零', () {
      final TmdbTtlCache<String, int> cache = TmdbTtlCache<String, int>(
        ttl: const Duration(minutes: 1),
      )..write('a', 1);
      expect(cache.length, 1);
      cache.clear();
      expect(cache.length, 0);
      expect(cache.read('a'), isNull);
    });
  });

  test('随机源可注入：等待时间落在预期区间', () async {
    final List<int> waits = <int>[];
    final math.Random seeded = math.Random(7);
    await expectLater(
      retryTmdb<int>(() async {
        throw StateError('x');
      },
          attempts: 2,
          base: const Duration(milliseconds: 100),
          maxJitterMs: 50,
          random: seeded,
          onRetry: (int _, Object __, Duration wait) => waits.add(wait.inMilliseconds)),
      throwsStateError,
    );
    expect(waits.single, inInclusiveRange(100, 150));
  });
}
