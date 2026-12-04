import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_worker_gateway.dart';
import 'package:m3_catvod/metadata/tmdb_worker_line.dart';

/// 映匣 Worker 服务层：把 `/v1/catalog` 与 `/v1/search`+`/v1/details` 映射成
/// 与 `TmdbClient` 同形的结果。用本地假 Worker，不打真网络。
void main() {
  late HttpServer server;
  late String base;
  final List<String> paths = <String>[];

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((HttpRequest request) async {
        paths.add(request.uri.toString());
        final HttpResponse response = request.response;
        response.headers.contentType = ContentType.json;
        final String path = request.uri.path;
        if (path == '/v1/catalog') {
          response.write(
            jsonEncode(<String, Object?>{
              'items': <Object?>[
                <String, Object?>{
                  'id': 693134,
                  'mediaType': 'movie',
                  'name': 'Dune: Part Two',
                  'year': 2024,
                  'poster': 'https://images.tmdb.org/t/p/w500/dune2.jpg',
                  'rating': 8.1,
                },
              ],
              'page': 1,
              'totalPages': 20,
            }),
          );
        } else if (path == '/v1/search') {
          response.write(
            jsonEncode(<Object?>[
              <String, Object?>{
                'mediaType': 'tv',
                'id': 1399,
                'name': 'Dune Prophecy',
                'year': 2024,
                'poster': 'https://images.tmdb.org/t/p/w500/prophecy.jpg',
              },
              <String, Object?>{
                'mediaType': 'movie',
                'id': 693134,
                'name': 'Dune',
                'year': 2024,
              },
            ]),
          );
        } else if (path == '/v1/details') {
          response.write(
            jsonEncode(<String, Object?>{
              'mediaType': 'movie',
              'id': 693134,
              'name': 'Dune',
              'originalName': 'Dune',
              'overview': 'Paul Atreides unites with the Fremen.',
              'year': 2024,
              'date': '2024-02-27',
              'rating': 8.1,
              'poster': 'https://images.tmdb.org/t/p/w500/dune.jpg',
              'stills': <Object?>[
                'https://images.tmdb.org/t/p/w780/still.jpg',
              ],
            }),
          );
        } else {
          response.statusCode = 404;
          response.write('{}');
        }
      await response.close();
      });
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  setUp(paths.clear);

  TmdbWorkerGateway gateway() =>
      TmdbWorkerGateway(line: TmdbWorkerLine(baseUrl: base, timeout: const Duration(seconds: 5)));

  test('榜单：movie 走 movies 源，结果按 TmdbFeed 返回且成功', () async {
    final TmdbFeed<TmdbCard> feed = await gateway().trending(kind: 'movie');

    expect(feed.items, hasLength(1));
    expect(feed.items.single.title, 'Dune: Part Two');
    expect(feed.ok, isTrue);
    expect(feed.message, contains('映匣 Worker'));
    expect(paths.single, contains('feed=movies'));
  });

  test('榜单：tv 走 television 源', () async {
    await gateway().trending(kind: 'tv');
    expect(paths.single, contains('feed=television'));
  });

  test('详情：同名条目里优先年份相符的那条', () async {
    final info = await gateway().resolve(title: 'Dune', year: '2024');

    expect(info, isNotNull);
    expect(info!.id, 693134);
    expect(info.title, 'Dune');
    expect(paths, hasLength(2));
    expect(paths.last, contains('/v1/details'));
  });

  test('详情：同名但年份不符时退回第一条同名', () async {
    final info = await gateway().resolve(title: 'Dune', year: '1999');
    expect(info, isNotNull);
    expect(info!.id, 693134);
  });

  test('Worker 不可达：榜单给空表且标记网络失败，详情给 null', () async {
    final TmdbWorkerGateway dead = TmdbWorkerGateway(
      line: TmdbWorkerLine(
        baseUrl: 'http://127.0.0.1:1',
        timeout: const Duration(milliseconds: 300),
      ),
    );

    final TmdbFeed<TmdbCard> feed = await dead.trending(kind: 'movie');
    expect(feed.items, isEmpty);
    expect(feed.failure, TmdbFailureKind.network);
    expect(await dead.details(kind: 'movie', id: 693134), isNull);
  });
  test('模块 id → Worker feed：六个模块一一对应，豆瓣两栏不映射', () {
    expect(tmdbWorkerFeedFor('movie_trending'), 'movies');
    expect(tmdbWorkerFeedFor('tv_today'), 'television');
    expect(tmdbWorkerFeedFor('now_playing'), 'nowPlaying');
    expect(tmdbWorkerFeedFor('on_the_air'), 'onTheAir');
    expect(tmdbWorkerFeedFor('trending_week'), 'trending');
    expect(tmdbWorkerFeedFor('anime'), 'animation');
    expect(tmdbWorkerFeedFor('douban_movie'), isNull);
    expect(tmdbWorkerFeedFor('douban_tv'), isNull);
    expect(tmdbWorkerFeedFor('unknown_module'), isNull);
  });

  test('feed()：按上游键直接取一栏', () async {
    final TmdbFeed<TmdbCard> feed = await gateway().feed('nowPlaying');
    expect(feed.items, hasLength(1));
    expect(paths.single, contains('feed=nowPlaying'));
  });
}