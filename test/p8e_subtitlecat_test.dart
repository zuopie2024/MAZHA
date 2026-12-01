import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';
import 'package:m3_catvod/catvod/subtitle/subtitlecat.dart';

/// P8e：SubtitleCat 解析（离线 HTML 夹具，不联网）。
void main() {
  group('搜索页', () {
    const String html = '''
<table>
  <tr>
    <td><a href="subs/12345/Animal.Friends.2026.html">Animal Friends 2026</a></td>
    <td>Size 24.5 KB</td>
    <td>Downloads 812</td>
    <td>Languages 3</td>
  </tr>
  <tr>
    <td><a href='/subs/22222/Other.html'>Other Thing</a></td>
  </tr>
  <tr>
    <td><a href="subs/12345/Animal.Friends.2026.html">重复条目</a></td>
  </tr>
  <tr>
    <td><a href="download/999.srt">不该当成详情页</a></td>
  </tr>
</table>
''';

    test('只收 subs/*.html，按 URL 去重，相对路径补全', () {
      final List<CatRow> rows = parseCatSearch(html);
      expect(rows.length, 2);
      expect(
        rows.first.url,
        'https://www.subtitlecat.com/subs/12345/Animal.Friends.2026.html',
      );
      expect(rows.first.name, 'Animal Friends 2026');
      expect(rows[1].url, 'https://www.subtitlecat.com/subs/22222/Other.html');
    });

    test('同行元数据：Size / Downloads / Languages', () {
      final CatRow first = parseCatSearch(html).first;
      expect(first.size, '24.5 KB');
      expect(first.downloads, 812);
      expect(first.languages, 3);
    });

    test('没有元数据的行给默认值，不猜', () {
      final CatRow second = parseCatSearch(html)[1];
      expect(second.size, '');
      expect(second.downloads, 0);
      expect(second.languages, 0);
    });

    test('空 HTML 返回空表', () {
      expect(parseCatSearch(''), isEmpty);
    });
  });

  group('详情页', () {
    const String html = '''
<table>
  <tr><td>简体</td><td><a href="https://www.subtitlecat.com/download/1.srt">下载</a></td></tr>
  <tr><td>English</td><td><a href="/download/2.srt">download</a></td></tr>
  <tr><td>繁體</td><td><a href="download/3.srt">下載</a></td></tr>
</table>
''';

    test('只认 .srt 直链，语言取同行的第一个 td', () {
      final List<CatLangRow> rows = parseCatDetail(html);
      expect(rows.length, 3);
      expect(rows.first.lang, '简体');
      expect(rows.first.url, 'https://www.subtitlecat.com/download/1.srt');
      expect(rows[1].url, 'https://www.subtitlecat.com/download/2.srt');
    });

    test('优先级：简中 > 繁中 > 其它中文 > 英文', () {
      final CatPick? pick = pickCatDownload(parseCatDetail(html));
      expect(pick, isNotNull);
      expect(pick!.label, '简中');
      expect(pick.url, endsWith('/download/1.srt'));
    });

    test('只有英文时选英文；都没有命中语言时取第一条并原样标注', () {
      const String onlyEn =
          '<tr><td>English</td>'
          '<td><a href="/download/9.srt">x</a></td></tr>';
      expect(pickCatDownload(parseCatDetail(onlyEn))!.label, '英文');

      const String unknown =
          '<tr><td>Klingon</td>'
          '<td><a href="/download/8.srt">x</a></td></tr>';
      final CatPick? pick = pickCatDownload(parseCatDetail(unknown));
      expect(pick!.label, 'Klingon');
      expect(pick.lang, 'Klingon');
    });

    test('空表返回 null（不编造一条假字幕）', () {
      expect(pickCatDownload(<CatLangRow>[]), isNull);
      expect(parseCatDetail(''), isEmpty);
    });
  });

  group('相关性过滤', () {
    test('要求关键词长度 ≥2 且规范化后包含', () {
      expect(
        catRelevant('Animal Friends 2026', <String>['Animal Friends']),
        isTrue,
      );
      expect(
        catRelevant('Animal.Friends.2026.1080p', <String>['animalfriends']),
        isTrue,
      );
      expect(
        catRelevant('Friends.S01', <String>['Animal Friends']),
        isFalse,
        reason: '只要求整词包含、不做分词召回：宁可少给，不给错片',
      );
      expect(catRelevant('完全无关的片子', <String>['Animal Friends']), isFalse);
      expect(catRelevant('', <String>['x']), isFalse);
      expect(
        catRelevant('Animal', <String>['a']),
        isFalse,
        reason: '单字符关键词不作数',
      );
    });
  });

  group('URL 工具', () {
    test('catFileNameFromUrl 去掉查询与目录', () {
      expect(catFileNameFromUrl('https://x/download/1.srt?token=abc'), '1.srt');
      expect(catFileNameFromUrl('1.srt'), '1.srt');
    });
  });
  group('真实抓取夹具（2026-12-01 现场抓，非手写）', () {
    test('搜索页夹具能解析出条目，且相关性过滤认得 Inception', () {
      final String html = File('test/fixtures/subtitlecat_search.html')
          .readAsStringSync();
      final List<CatRow> rows = parseCatSearch(html);
      expect(rows.length, greaterThan(5));
      expect(rows.first.url, startsWith('https://www.subtitlecat.com/subs/'));
      expect(
        rows.any((CatRow r) => catRelevant(r.name, <String>['Inception'])),
        isTrue,
      );
    });

    test('详情页夹具能解析出 .srt 直链并按语言挑一条', () {
      final String html = File('test/fixtures/subtitlecat_detail.html')
          .readAsStringSync();
      final List<CatLangRow> rows = parseCatDetail(html);
      expect(rows, isNotEmpty);
      expect(rows.first.url, contains('.srt'));
      final CatPick? pick = pickCatDownload(rows);
      expect(pick, isNotNull);
      expect(pick!.url, rows.first.url);
    });

    test('真实下载的 SRT 能被解析（严格 UTF-8、上千条、可定位）', () {
      final List<int> bytes = File('test/fixtures/subtitlecat_sample.srt')
          .readAsBytesSync();
      final SubtitleDecode decode = decodeSubtitleBytes(bytes);
      expect(decode.usedFallback, isFalse, reason: '这份是 UTF-8');
      final List<SubtitleCue> cues = parseSubtitleFile(
        'subtitlecat_sample.srt',
        decode.text,
      );
      expect(cues.length, greaterThan(500));
      expect(cues.first.start, closeTo(93.467, 1e-3));
      expect(cueTextAt(cues, 94), isNotEmpty);
    });
  });
}
