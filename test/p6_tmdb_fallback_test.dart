import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';

/// P6 最后一条 NOT TESTED：**自定义凭据 401 时，`_fallback` 会不会换凭据重打**。
///
/// 真机上要碰上「自己的密钥失效、内置反代还能用」这个组合很难凑，但这条逻辑
/// 是纯客户端的：`lib/metadata/tmdb_client.dart:152-168` 的 `_fallback`
/// 会用同一 `baseUrl`、另一套凭据再发一次。
///
/// 用可切「只认某一把 key」的 TMDB 替身（`/ctl/auth?ok_key=…`，其余 401）来量：
/// 1. 只有失效凭据 → 401 归类为鉴权失败，只打 1 次，不空转；
/// 2. 配了兜底凭据 → 第一次 401、第二次用兜底 key 拿到 200，**两次都落在同一台主机上**；
/// 3. `usingBuiltin: true` 的实例不再兜底（避免无限套娃）。
void main() {
  const String base = 'http://127.0.0.1:8899';
  const String api = '$base/3';

  late bool up;

  Future<String> ctl(String query, {bool readBody = false}) async {
    final HttpClient client = HttpClient();
    final HttpClientRequest request = await client.getUrl(
      Uri.parse('$base/ctl$query'),
    );
    final HttpClientResponse response = await request.close();
    String body = '';
    if (readBody) {
      body = await response.transform(const SystemEncoding().decoder).join();
    } else {
      await response.drain<void>();
    }
    client.close(force: true);
    return body;
  }

  Future<Map<String, int>> stats() async {
    final String body = await ctl('/stats', readBody: true);
    final Map<String, int> hits = <String, int>{};
    for (final String line in body.split('\n')) {
      final List<String> parts = line.split('\t');
      if (parts.length == 2) {
        hits[parts[0]] = int.tryParse(parts[1]) ?? 0;
      }
    }
    return hits;
  }

  int hitsOf(Map<String, int> hits, String path) => hits[path] ?? 0;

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
    }
  });

  test('只有失效凭据：401 归成鉴权失败，且只打一次', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await ctl('/auth?ok_key=good');
    await ctl('/reset');
    final TmdbFeed<dynamic> feed = await TmdbClient(
      apiKey: 'bad',
      baseUrl: api,
    ).discover(kind: 'movie', query: const <String, Object?>{});
    final Map<String, int> hits = await stats();

    expect(feed.failure, TmdbFailureKind.auth);
    expect(hitsOf(hits, '/3/discover/movie'), 1);
    await ctl('/auth?ok_key=');
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('配了兜底凭据：第一次 401，第二次换 key 拿到 200（同一主机）', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await ctl('/auth?ok_key=good');
    await ctl('/reset');
    final TmdbClient probe = TmdbClient(
      apiKey: 'bad',
      fallbackApiKey: 'good',
      baseUrl: api,
    );
    // ignore: avoid_print
    print(
      'P6D authMode=${probe.authMode} '
      'keyLen=${probe.apiKey.length} fallbackKeyLen=${probe.fallbackApiKey.length}',
    );
    final TmdbFeed<dynamic> feed = await probe.discover(
      kind: 'movie',
      query: const <String, Object?>{},
    );
    final Map<String, int> hits = await stats();

    expect(feed.failure, TmdbFailureKind.ok);
    expect(feed.items.length, 1);
    // 两条请求都打到同一路径：一次 401、一次 200。
    expect(hitsOf(hits, '/3/discover/movie'), 2);
    // `_fallback` 复用 `baseUrl`，所以不是"换了个服务器"，而是"换了把钥匙"。
    expect(hits.keys.where((String k) => k.startsWith('/3/discover/')).length, 1);
    await ctl('/auth?ok_key=');
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('usingBuiltin 的实例不再兜底（不套娃）', () async {
    if (!up) {
      markTestSkipped('slow_tmdb fixture is not running on $base');
      return;
    }
    await ctl('/auth?ok_key=good');
    await ctl('/reset');
    final TmdbFeed<dynamic> feed = await TmdbClient(
      apiKey: 'bad',
      fallbackApiKey: 'good',
      usingBuiltin: true,
      baseUrl: api,
    ).discover(kind: 'movie', query: const <String, Object?>{});
    final Map<String, int> hits = await stats();

    expect(feed.failure, TmdbFailureKind.auth);
    expect(hitsOf(hits, '/3/discover/movie'), 1);
    await ctl('/auth?ok_key=');
  }, timeout: const Timeout(Duration(seconds: 40)));
}
