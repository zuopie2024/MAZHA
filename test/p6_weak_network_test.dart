import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_match.dart';

/// P6 一直挂着的那条 NOT TESTED：「弱网 / 超时」。
///
/// 真机档需要可复现的弱网条件，一直没拿到；但**网络客户端这一层**可以量化：
/// `C:\pt\slow_tmdb\slow_tmdb.py` 是个「想快就快、想慢就慢」的 TMDB 替身，
/// 延迟用 `GET /ctl?ms=N` 现设，每条路径的命中次数用 `GET /ctl/stats` 对账。
///
/// 这里量四件事，全部是真 socket、真 Dio、真 `TmdbClient`：
/// 1. 正常上游：`discover()` 走通且远快于 8 s 的 `receiveTimeout`；
/// 2. 慢但没超时（2.5 s）：**不误判**成失败；
/// 3. 挂死（12 s）：在 8 s 处被切，结果归类 `NETWORK`（不是抛异常），且这条路径不重试；
/// 4. 缓存边界：同一次检索的第二遍**不再打 search 接口**，但 detail 仍会重取
///    （`_searchCache` 只包 `_search`，见 `tmdb_client.dart:356`）——这条是"说明边界"，不是"证明有缓存"。
///
/// 夹具没起时整组 skip，不把「环境缺失」伪装成通过或失败。
void main() {
  const String base = 'http://127.0.0.1:8899';
  const String api = '$base/3';

  late bool up;

  Future<void> ctl(String query) async {
    final HttpClient client = HttpClient();
    final HttpClientRequest request = await client.getUrl(
      Uri.parse('$base/ctl$query'),
    );
    final HttpClientResponse response = await request.close();
    await response.drain<void>();
    client.close(force: true);
  }

  Future<Map<String, int>> stats() async {
    final HttpClient client = HttpClient();
    final HttpClientRequest request = await client.getUrl(
      Uri.parse('$base/ctl/stats'),
    );
    final HttpClientResponse response = await request.close();
    final String body = await response
        .transform(const SystemEncoding().decoder)
        .join();
    client.close(force: true);
    final Map<String, int> hits = <String, int>{};
    for (final String line in body.split('\n')) {
      final List<String> parts = line.split('\t');
      if (parts.length == 2) {
        hits[parts[0]] = int.tryParse(parts[1]) ?? 0;
      }
    }
    return hits;
  }

  Future<void> reset() async {
    await ctl('/reset');
  }

  int hitsOf(Map<String, int> hits, String prefix) => hits.entries
      .where((MapEntry<String, int> e) => e.key.startsWith(prefix))
      .fold<int>(0, (int sum, MapEntry<String, int> e) => sum + e.value);

  TmdbClient client() => TmdbClient(apiKey: 'fixture', baseUrl: api);

  setUpAll(() async {
    try {
      final HttpClient client = HttpClient()
        ..connectionTimeout = const Duration(milliseconds: 400);
      final HttpClientRequest request = await client.getUrl(
        Uri.parse('$base/ctl/stats'),
      );
      final HttpClientResponse response = await request.close();
      await response.drain<void>();
      client.close(force: true);
      up = response.statusCode == 200;
    } on Object {
      up = false;
    }
    if (up) {
      await ctl('?ms=0');
      // 夹具的「只认某把 key」是全局状态，p6_tmdb_fallback_test 会设成 good；
      // 这里先清零，否则本文件的请求全部 401，测的就不是弱网了。
      await ctl('/auth?ok_key=');
    }
  });

  test('正常上游：discover 走通且远快于 8s 超时', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await ctl('?ms=0');
    final Stopwatch watch = Stopwatch()..start();
    final TmdbFeed<dynamic> feed = await client().discover(
      kind: 'movie',
      query: const <String, Object?>{},
    );
    watch.stop();
    expect(feed.failure, TmdbFailureKind.ok);
    expect(feed.items.length, 1);
    expect(watch.elapsedMilliseconds, lessThan(2000));
    // ignore: avoid_print
    print(
      'P6A normal_upstream elapsed=${watch.elapsedMilliseconds}ms '
      'items=${feed.items.length} failure=${feed.failure?.name}',
    );
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('慢但没超时（2.5s）：不误判成失败', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await ctl('?ms=2500');
    final Stopwatch watch = Stopwatch()..start();
    final TmdbFeed<dynamic> feed = await client().discover(
      kind: 'movie',
      query: const <String, Object?>{},
    );
    watch.stop();
    await ctl('?ms=0');
    expect(feed.failure, TmdbFailureKind.ok);
    // ignore: avoid_print
    print(
      'P6B slow_2500 elapsed=${watch.elapsedMilliseconds}ms '
      'failure=${feed.failure?.name}',
    );
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(2400));
    expect(watch.elapsedMilliseconds, lessThan(7000));
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('挂死（12s）：8s 处判 NETWORK（返回结果，不抛异常），且这条路径不重试', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await reset();
    await ctl('?ms=12000');
    final Stopwatch watch = Stopwatch()..start();
    final TmdbFeed<dynamic> feed = await client().discover(
      kind: 'movie',
      query: const <String, Object?>{'with_genres': '28'},
    );
    watch.stop();
    final Map<String, int> hits = await stats();

    expect(feed.failure, TmdbFailureKind.network);
    expect(feed.message, contains('超时'));
    // 12 s 的响应在 8 s 被切断，所以既不会等到 12 s，也不会提前放弃。
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(7500));
    expect(watch.elapsedMilliseconds, lessThan(11000));
    // `discover()` 不经 retryTmdb：夹具侧应只看到 1 次请求。
    // ignore: avoid_print
    print(
      'P6C hang_12000 elapsed=${watch.elapsedMilliseconds}ms '
      'failure=${feed.failure?.name} message=${feed.message} '
      'fixtureHits=${hitsOf(hits, '/3/discover/movie')}',
    );
    expect(hitsOf(hits, '/3/discover/movie'), 1);

    // 收尾：让夹具把那条 12 s 的请求睡完再继续，避免串到下一个用例。
    await ctl('?ms=0');
    await Future<void>.delayed(const Duration(seconds: 5));
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('缓存边界：第二遍不再打 search，但 detail 仍会重取', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await ctl('?ms=0');
    final TmdbClient tmdb = client();
    const TmdbQuery query = TmdbQuery(title: 'The Matrix', year: '1999');

    await reset();
    await tmdb.resolve(query); // 预热：search/multi + movie/603
    final Map<String, int> warm = await stats();
    expect(hitsOf(warm, '/3/search/multi'), 1);
    expect(hitsOf(warm, '/3/movie/'), 1);

    await reset();
    await ctl('?ms=3000');
    await tmdb.resolve(query); // 第二遍：search 应命中缓存，detail 仍要打
    final Map<String, int> again = await stats();

    // 命中的部分：一次 search 都没发。
    expect(hitsOf(again, '/3/search/multi'), 0);
    // 没命中的部分（如实记录）：detail 每次 resolve 都会重新取。
    expect(hitsOf(again, '/3/movie/'), 1);

    // 控制臂：换一个片名就真的要打 search（证明上一条不是「什么都没做」）。
    await reset();
    await tmdb.resolve(const TmdbQuery(title: 'A Totally Different Title'));
    final Map<String, int> other = await stats();
    expect(hitsOf(other, '/3/search/multi'), 1);

    await ctl('?ms=0');
  }, timeout: const Timeout(Duration(seconds: 120)));
}
