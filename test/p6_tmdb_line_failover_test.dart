import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_endpoint.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_line_failover.dart';

/// P6「不依赖 VPN 的备用线路」：
/// 1) 纯状态机：阈值、冷却、恢复、候选筛选；
/// 2) 真 socket：主线路连不上时，请求自动落到备用线路。
void main() {
  group('线路轮换状态机', () {
    const String a = 'https://a.example/3';
    const String b = 'https://b.example/3';

    test('初始用主线路；失败到阈值才换，不会一次抖动就切', () {
      final TmdbLineFailover failover = TmdbLineFailover(lines: <String>[a, b]);
      expect(failover.current, a);
      failover.reportFailure(a);
      expect(failover.current, a, reason: '一次失败还不到阈值');
      failover.reportFailure(a);
      expect(failover.current, b);
      expect(failover.isCoolingDown(a), isTrue);
    });

    test('冷却到期自动回到主线路（恢复），失败计数清零', () {
      DateTime now = DateTime.utc(2026, 12, 4, 9);
      final TmdbLineFailover failover = TmdbLineFailover(
        lines: <String>[a, b],
        cooldown: const Duration(minutes: 5),
        clock: () => now,
      );
      failover.reportFailure(a);
      failover.reportFailure(a);
      expect(failover.current, b);
      now = now.add(const Duration(minutes: 4));
      expect(failover.current, b);
      now = now.add(const Duration(minutes: 1, seconds: 1));
      expect(failover.current, a);
      expect(failover.failuresOf(a), 0);
    });

    test('备用线路成功后立刻清空它的失败计数', () {
      final TmdbLineFailover failover = TmdbLineFailover(lines: <String>[a, b]);
      failover.reportFailure(b);
      expect(failover.failuresOf(b), 1);
      failover.reportSuccess(b);
      expect(failover.failuresOf(b), 0);
    });

    test('全部线路都在冷却时仍回到主线路，不会彻底不出网', () {
      final TmdbLineFailover failover = TmdbLineFailover(lines: <String>[a, b]);
      failover.markDown(a);
      failover.markDown(b);
      expect(failover.current, a);
      expect(failover.usableExcept(a), isEmpty);
    });

    test('候选去重，并且排除当前线路', () {
      final TmdbLineFailover failover = TmdbLineFailover(
        lines: <String>[a, ' $a ', b, ''],
      );
      expect(failover.lines, <String>[a, b]);
      expect(failover.usableExcept(a), <String>[b]);
    });
  });

  group('拦截器真的换线路', () {
    late HttpServer server;
    late String liveBase;

    setUpAll(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      liveBase = 'http://127.0.0.1:${server.port}/3';
      server.listen((HttpRequest request) async {
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode(<String, Object?>{
            'results': <Object?>[
              <String, Object?>{
                'id': 4242,
                'title': 'Line Two Works',
                'poster_path': '/line2.png',
                'media_type': 'movie',
              },
            ],
          }),
        );
        await request.response.close();
      });
    });

    tearDownAll(() async {
      await server.close(force: true);
    });

    test('主线路连不上时自动用备用线路拿到数据', () async {
      // 127.0.0.1:1 在 Windows/Linux 上都是「立刻拒绝」，比等超时快得多。
      const String deadBase = 'http://127.0.0.1:1/3';
      final TmdbLineFailover failover = TmdbLineFailover(
        lines: <String>[deadBase, liveBase],
      );
      final TmdbClient client = TmdbClient(
        apiKey: 'fixture',
        baseUrl: deadBase,
        apiAlternates: <String>[liveBase],
        lineFailover: failover,
        timeout: const Duration(seconds: 3),
      );

      final TmdbFeed cards = await client.trendingFeed(kind: 'movie');

      expect(cards.failure, TmdbFailureKind.ok);
      expect(cards.items, hasLength(1));
      expect(cards.items.first.title, 'Line Two Works');
      expect(failover.failuresOf(deadBase), greaterThanOrEqualTo(1));
      expect(failover.isCoolingDown(deadBase), isFalse,
          reason: '只失败一次不该进冷却，单次抖动不该永久换线');
    });

    test('没有可用备用线路时把原始错误交回上层', () async {
      const String deadBase = 'http://127.0.0.1:1/3';
      final TmdbClient client = TmdbClient(
        apiKey: 'fixture',
        baseUrl: deadBase,
        timeout: const Duration(seconds: 3),
      );

      final TmdbFeed cards = await client.trendingFeed(kind: 'movie');

      expect(cards.failure, TmdbFailureKind.network);
      expect(cards.items, isEmpty);
    });
  });

  group('备用候选来自其它档位', () {
    test('直连档：候选是内置反代与自定义根域', () {
      final List<String> alternates = tmdbApiAlternatesFor(
        mode: TmdbConnectionMode.direct,
        customRoot: 'https://mirror.example.org',
      );
      expect(alternates, <String>[
        'https://t.coolmarket.eu.org/3',
        'https://mirror.example.org/3',
      ]);
    });

    test('内置反代档且没填自定义根域：候选只有直连', () {
      final List<String> alternates = tmdbApiAlternatesFor(
        mode: TmdbConnectionMode.builtinProxy,
        customRoot: '',
      );
      expect(alternates, <String>['https://api.themoviedb.org/3']);
    });

    test('自定义档：候选是直连与内置反代，不重复列自己', () {
      final List<String> alternates = tmdbApiAlternatesFor(
        mode: TmdbConnectionMode.custom,
        customRoot: 'https://mirror.example.org',
      );
      expect(alternates, <String>[
        'https://api.themoviedb.org/3',
        'https://t.coolmarket.eu.org/3',
      ]);
    });
  });
}
