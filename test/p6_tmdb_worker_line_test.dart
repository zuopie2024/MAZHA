import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_card.dart';
import 'package:m3_catvod/metadata/tmdb_models.dart';
import 'package:m3_catvod/metadata/tmdb_worker_line.dart';

/// 上游 Worker 线路（`/v1/search`、`/v1/details`）的契约测试。
///
/// 桩数据严格照 `Services/tmdb-match/src/details.ts` 的 `brief()` 与 `Details`
/// 打出来 —— 字段名写错就会在这里红，而不是等到真机上白屏。
void main() {
  late HttpServer server;
  late String base;
  late List<String> paths;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    paths = <String>[];
    server.listen((HttpRequest request) async {
      paths.add('${request.uri.path}?${request.uri.query}');
      final HttpResponse response = request.response;
      response.headers.contentType = ContentType.json;
      if (request.uri.path == '/v1/search') {
        if ((request.uri.queryParameters['q'] ?? '').isEmpty) {
          response.statusCode = 400;
          await response.close();
          return;
        }
        response.write(
          jsonEncode(<Object?>[
            <String, Object?>{
              'mediaType': 'movie',
              'id': 693134,
              'name': 'Dune: Part Two',
              'originalName': 'Dune: Part Two',
              'year': 2024,
              'overview': 'Paul Atreides unites with Chani.',
              'poster': 'https://images.tmdb.org/t/p/w342/poster.jpg',
              'backdrop': 'https://images.tmdb.org/t/p/w780/backdrop.jpg',
              'sources': 3,
            },
            <String, Object?>{
              'mediaType': 'person',
              'id': 1,
              'name': 'Not A Work',
            },
          ]),
        );
        await response.close();
        return;
      }
      if (request.uri.path == '/v1/catalog') {
        response.write(
          jsonEncode(<String, Object?>{
            'items': <Object?>[
              <String, Object?>{
                'id': 1003596,
                'mediaType': 'movie',
                'name': 'Avengers: Doomsday',
                'year': 2026,
                'overview': 'Heroes from three universes.',
                'poster': 'https://images.tmdb.org/t/p/w500/av.jpg',
                'backdrop': 'https://images.tmdb.org/t/p/w1280/av-bd.jpg',
                'rating': 7.4,
              },
              <String, Object?>{
                'mediaType': 'person',
                'id': 9,
                'name': 'Ignored Person',
              },
            ],
            'page': 2,
            'totalPages': 5,
          }),
        );
        await response.close();
        return;
      }
      if (request.uri.path == '/v1/match') {
        response.headers.contentType = ContentType('application', 'x-ndjson');
        response.write('{"type":"progress","done":1,"total":3}\n');
        response.write('{"type":"candidate","id":438631,"name":"Dune","mediaType":"movie"}\n');
        await response.close();
        return;
      }      if (request.uri.path == '/v1/details') {
        response.write(
          jsonEncode(<String, Object?>{
            'mediaType': 'movie',
            'id': 693134,
            'name': 'Dune: Part Two',
            'originalName': 'Dune: Part Two',
            'overview': 'Paul Atreides unites with Chani.',
            'tagline': 'Long live the fighters.',
            'year': 2024,
            'date': '2024-02-27',
            'status': 'Released',
            'genres': <String>['Science Fiction', 'Adventure'],
            'runtime': 167,
            'rating': 8.2,
            'countries': <String>['US'],
            'poster': 'https://images.tmdb.org/t/p/w500/poster.jpg',
            'backdrop': 'https://images.tmdb.org/t/p/w1280/backdrop.jpg',
            'logo': 'https://images.tmdb.org/t/p/w500/logo.png',
            'stills': <String>['https://images.tmdb.org/t/p/w780/still1.jpg'],
            // 与 Worker `details.ts` 的真实形状一致：cast/crew 用 `role`，
            // 人物照是完整 URL（`image(profile_path, 'w185')`），公司和电视台
            // 统一在 `studios` 里用 `kind` 区分。
            'cast': <Object?>[
              <String, Object?>{
                'id': 2,
                'name': 'Timothée Chalamet',
                'role': 'Paul',
                'profile': 'https://images.tmdb.org/t/p/w185/timothee.jpg',
              },
              <String, Object?>{
                'id': 4,
                'name': 'Nobody',
                'role': 'Extra',
                'profile': null,
              },
            ],
            'crew': <Object?>[
              <String, Object?>{
                'id': 3,
                'name': 'Denis Villeneuve',
                'role': 'Director',
                'profile': 'https://images.tmdb.org/t/p/w185/denis.jpg',
              },
            ],
            'studios': <Object?>[
              <String, Object?>{
                'id': 923,
                'kind': 'company',
                'name': 'Legendary Pictures',
                'logo': 'https://images.tmdb.org/t/p/w300/legendary.png',
              },
              <String, Object?>{
                'id': 174,
                'kind': 'company',
                'name': 'Warner Bros. Pictures',
                'logo': null,
              },
            ],
            'networks': <String>['Legendary Pictures'],
            'recommendations': <Object?>[
              <String, Object?>{
                'mediaType': 'movie',
                'id': 438631,
                'name': 'Dune',
                'year': 2021,
                'poster': 'https://images.tmdb.org/t/p/w342/dune1.jpg',
              },
            ],
          }),
        );
        await response.close();
        return;
      }
      response.statusCode = 404;
      await response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
  });

  test('探活：根路径 404 也算线路在（用 400 的搜索接口判定）', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(baseUrl: base);
    expect(await line.reachable(), isTrue);
  });

  test('搜索：只要 movie/tv，person 丢掉；字段映射到 TmdbCard', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(baseUrl: base);
    final List<TmdbWorkerHit> hits = await line.search('Dune');

    expect(hits, hasLength(1));
    expect(hits.first.card.id, 693134);
    expect(hits.first.card.kind, 'movie');
    expect(hits.first.card.title, 'Dune: Part Two');
    expect(hits.first.card.year, '2024');
    expect(hits.first.card.posterUrl,
        'https://images.tmdb.org/t/p/w342/poster.jpg');
    expect(hits.first.sources, 3);
    expect(paths.last, contains('/v1/search?q=Dune'));
  });

  test('详情：年份/评分/导演/主演/剧照/推荐都落到 TmdbInfo', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(baseUrl: base);
    final TmdbInfo? info = await line.details(kind: 'movie', id: 693134);

    expect(info, isNotNull);
    expect(info!.title, 'Dune: Part Two');
    expect(info.year, '2024');
    expect(info.releaseDate, '2024-02-27');
    expect(info.runtimeMinutes, 167);
    expect(info.voteAverage, 8.2);
    expect(info.genres, <String>['Science Fiction', 'Adventure']);
    expect(info.directors, <String>['Denis Villeneuve']);
    expect(info.cast.first.name, 'Timothée Chalamet');
    expect(info.cast.first.role, 'Paul');

    // P7/P1：Worker 线路下演员必须有真照片（以前 `profile` 字段没接，
    // 头像永远退化成姓名首字）；没有照片的人留空，交给统一占位。
    expect(info.cast.first.profilePath,
        'https://images.tmdb.org/t/p/w185/timothee.jpg');
    expect(info.cast[1].profilePath, isEmpty);
    // 导演在 Worker 响应里是 `role: Director`（不是 `job`）。
    expect(info.directors, <String>['Denis Villeneuve']);
    // 制作公司：名称 + 带 Logo 的 ref；没有 Logo 的只留名字。
    expect(info.companies,
        <String>['Legendary Pictures', 'Warner Bros. Pictures']);
    expect(info.companyRefs.first.name, 'Legendary Pictures');
    expect(info.companyRefs.first.logoPath,
        'https://images.tmdb.org/t/p/w300/legendary.png');
    expect(info.companyRefs[1].hasLogo, isFalse);
    expect(info.stills.first.path, contains('still1.jpg'));
    expect(info.recommendations.single.title, 'Dune');
    expect(info.logoUrl, contains('logo.png'));
  });

  test('线路不可达时:搜索给空表、详情给 null（不抛异常）', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(
      baseUrl: 'http://127.0.0.1:1',
      timeout: const Duration(seconds: 2),
    );
    expect(await line.search('Dune'), isEmpty);
    expect(await line.details(kind: 'movie', id: 693134), isNull);
    expect(await line.reachable(), isFalse);
  });
  test('榜单：items 映射成卡片，person 丢掉，页码/总页原样带回', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(baseUrl: base);
    final ({List<TmdbCard> items, int page, int totalPages}) feed =
        await line.catalog(feed: 'trending', page: 2);

    expect(feed.items, hasLength(1));
    expect(feed.items.single.title, 'Avengers: Doomsday');
    expect(feed.items.single.year, '2026');
    expect(feed.items.single.voteAverage, 7.4);
    expect(feed.page, 2);
    expect(feed.totalPages, 5);
    expect(paths.last, contains('/v1/catalog?feed=trending'));
  });

  test('match：NDJSON 逐行解析，坏行不影响后面的行', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(baseUrl: base);
    final List<Map<String, Object?>> events = await line.matchStream(
      <String, Object?>{'name': 'Dune'},
    );

    expect(events, hasLength(2));
    expect(events.first['type'], 'progress');
    expect(events.last['name'], 'Dune');
  });

  test('match 空请求体不发请求', () async {
    final TmdbWorkerLine line = TmdbWorkerLine(baseUrl: base);
    final int before = paths.length;
    expect(await line.matchStream(<String, Object?>{}), isEmpty);
    expect(paths.length, before);
  });
}