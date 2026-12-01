import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/subtitle/subtitle_service.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';

/// P8f：字幕获取流水线（检索 → 挑语言 → 下载 → 解析），网络全部注入。
void main() {
  final String searchHtml = File('test/fixtures/subtitlecat_search.html')
      .readAsStringSync();
  final String detailHtml = File('test/fixtures/subtitlecat_detail.html')
      .readAsStringSync();
  final List<int> srtBytes = File('test/fixtures/subtitlecat_sample.srt')
      .readAsBytesSync();

  /// 记录被请求的 URL，并按 URL 形状返回夹具。
  ({SubtitleService service, List<String> calls}) build({
    bool tooLargePage = false,
    bool detailEmpty = false,
    int? searchStatus,
    int? srtStatus,
    bool throwOnSearch = false,
  }) {
    final List<String> calls = <String>[];
    final SubtitleService service = SubtitleService(
      fetcher: (String url) async {
        calls.add(url);
        if (url.contains('index.php?search=')) {
          if (throwOnSearch) {
            throw const SocketException('boom');
          }
          if (tooLargePage) {
            return const SubtitleResponse(
              status: 200,
              body: '',
              tooLarge: true,
            );
          }
          return SubtitleResponse(
            status: searchStatus ?? 200,
            body: searchHtml,
          );
        }
        if (url.endsWith('.srt')) {
          return SubtitleResponse(
            status: srtStatus ?? 200,
            body: '',
            bytes: srtStatus == null ? srtBytes : <int>[],
          );
        }
        if (detailEmpty) {
          return const SubtitleResponse(status: 200, body: '<html></html>');
        }
        return SubtitleResponse(status: 200, body: detailHtml);
      },
    );
    return (service: service, calls: calls);
  }

  group('检索', () {
    test('真实夹具能搜到候选，语言已归一化', () async {
      final r = build();
      final List<SubtitleOffer> offers = await r.service.search('Inception');
      expect(offers, isNotEmpty);
      expect(offers.first.url, contains('.srt'));
      expect(offers.first.language, isNotEmpty);
      expect(r.calls.first, contains('index.php?search=Inception'));
    });

    test('空检索词直接抛 emptyQuery，且不发任何请求', () async {
      final r = build();
      await expectLater(
        r.service.search('   '),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.emptyQuery,
          ),
        ),
      );
      expect(r.calls, isEmpty);
    });

    test('网络异常 → network；HTTP 非 2xx → network（带状态码）', () async {
      final SubtitleService boom = build(throwOnSearch: true).service;
      await expectLater(
        boom.search('Inception'),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.network,
          ),
        ),
      );

      final SubtitleService down = build(searchStatus: 503).service;
      await expectLater(
        down.search('Inception'),
        throwsA(
          isA<SubtitleException>()
              .having(
                (SubtitleException e) => e.code,
                'code',
                SubtitleErrorCode.network,
              )
              .having(
                (SubtitleException e) => e.detail,
                'detail',
                contains('503'),
              ),
        ),
      );
    });

    test('页面超限 → tooLarge', () async {
      final SubtitleService service = build(tooLargePage: true).service;
      await expectLater(
        service.search('Inception'),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.tooLarge,
          ),
        ),
      );
    });

    test('详情页没有 .srt → noResult（不编造候选）', () async {
      final SubtitleService service = build(detailEmpty: true).service;
      await expectLater(
        service.search('Inception'),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.noResult,
          ),
        ),
      );
    });
  });

  group('下载并解析', () {
    const SubtitleOffer offer = SubtitleOffer(
      title: 'Inception (2010)',
      language: '简中',
      url: 'https://www.subtitlecat.com/subs/1821/i.srt',
    );

    test('真实 SRT 解析成字幕轨：>500 条、无降级、可定位', () async {
      final SubtitleTrack track = await build().service.load(offer);
      expect(track.cues.length, greaterThan(500));
      expect(track.language, '简中');
      expect(track.usedFallbackDecode, isFalse);
      expect(track.truncated, isFalse);
      expect(track.textAt(94), isNotEmpty);
      expect(track.sourceUrl, offer.url);
    });

    test('空直链 → noDownload，不发请求', () async {
      final r = build();
      await expectLater(
        r.service.load(
          const SubtitleOffer(title: 'x', language: '简中', url: ''),
        ),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.noDownload,
          ),
        ),
      );
      expect(r.calls, isEmpty);
    });

    test('HTTP 失败 → httpStatus；空正文 → parseFailed', () async {
      await expectLater(
        build(srtStatus: 404).service.load(offer),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.httpStatus,
          ),
        ),
      );
      // 200 但正文是空的：解析出 0 条，必须报 parseFailed 而不是给一条空轨。
      final SubtitleService empty = SubtitleService(
        fetcher: (String url) async =>
            const SubtitleResponse(status: 200, body: '', bytes: <int>[]),
      );
      await expectLater(
        empty.load(offer),
        throwsA(
          isA<SubtitleException>().having(
            (SubtitleException e) => e.code,
            'code',
            SubtitleErrorCode.parseFailed,
          ),
        ),
      );
    });

    test('超过 maxCues 会截断并标记 truncated', () async {
      final SubtitleService service = SubtitleService(
        fetcher: (String url) async =>
            SubtitleResponse(status: 200, body: '', bytes: srtBytes),
        maxCues: 5,
      );
      final SubtitleTrack track = await service.load(offer);
      expect(track.cues.length, 5);
      expect(track.truncated, isTrue);
    });
  });

  group('排序', () {
    test('同语言按下载量降序，语言优先级在前', () async {
      final SubtitleService service = SubtitleService(
        fetcher: (String url) async {
          if (url.contains('index.php?search=')) {
            return const SubtitleResponse(
              status: 200,
              body:
                  '<table>'
                  '<tr><td><a href="subs/1/a.html">Movie A</a></td>'
                  '<td>Downloads 5</td></tr>'
                  '<tr><td><a href="subs/2/b.html">Movie B</a></td>'
                  '<td>Downloads 99</td></tr>'
                  '</table>',
            );
          }
          if (url.endsWith('.srt')) {
            return SubtitleResponse(status: 200, body: '', bytes: srtBytes);
          }
          return const SubtitleResponse(
            status: 200,
            body:
                '<table><tr><td>简体</td>'
                '<td><a href="/d/zh.srt">x</a></td></tr></table>',
          );
        },
      );
      final List<SubtitleOffer> offers = await service.search('Movie');
      expect(offers.length, 2);
      expect(offers.first.downloads, 99, reason: '同语言按下载量降序');
      expect(offers.first.language, '简中');
    });
  });
}
