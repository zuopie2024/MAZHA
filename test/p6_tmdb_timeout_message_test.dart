import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';

/// 真机弱网实测（`docs/yxi/UPSTREAM_P6_WEAK_NETWORK.md` §9）抓到的缺陷：
///
/// 把 TMDB 基址指向一个「收了请求但永不给响应」的服务，8 秒后
/// `.timeout(timeout)` 抛的是 dart:async 的 `TimeoutException`——它**不是**
/// `DioException`，于是 `trendingFeed()` / `module()` 的 generic catch 把
/// `TimeoutException after 0:00:08.000000: Future not completed` 原样贴到界面，
/// 显示成「TMDB 请求异常 · TimeoutException …」。
///
/// 这条用例钉住两件事：
/// 1. 失败分类必须归到 `network`（不是 `unknown`）；
/// 2. 文案必须是给人看的那句，**不许**出现 `TimeoutException` 之类的原始异常串。
void main() {
  const String friendly = '连接 TMDB 超时，请稍后重试';

  /// 收下连接、读掉请求、永不回包。
  Future<HttpServer> hangServer() async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    server.listen((HttpRequest request) {
      // 刻意不 response.close()：客户端只能靠自己的 timeout 结束等待。
      request.response.done.ignore();
    });
    return server;
  }

  TmdbClient clientOf(HttpServer server) => TmdbClient(
    apiKey: 'fixture',
    baseUrl: 'http://127.0.0.1:${server.port}/3',
    timeout: const Duration(milliseconds: 400),
  );

  test('trendingFeed：超时归 network，界面文案不含原始异常', () async {
    final HttpServer server = await hangServer();
    addTearDown(() => server.close(force: true));

    final TmdbFeed<TmdbCard> feed = await clientOf(server).trendingFeed(
      kind: 'movie',
    );

    expect(feed.items, isEmpty);
    expect(feed.failure, TmdbFailureKind.network);
    expect(feed.message, friendly);
    expect(feed.message.contains('TimeoutException'), isFalse);
    expect(feed.message.contains('Future not completed'), isFalse);
  });

  test('module：同一条超时也走同一句人话', () async {
    final HttpServer server = await hangServer();
    addTearDown(() => server.close(force: true));

    final TmdbFeed<TmdbCard> feed = await clientOf(server).module(
      TmdbModule.nowPlaying,
    );

    expect(feed.failure, TmdbFailureKind.network);
    expect(feed.message, friendly);
  });
}
