import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/live/epg_parser.dart';

const String _xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<tv info-name="fixture">
  <channel id="CCTV1"><display-name lang="zh">CCTV1 综合</display-name></channel>
  <channel id="CCTV10"><display-name lang="zh">CCTV10</display-name></channel>
  <programme channel="CCTV1" start="20261201190000 +0800" stop="20261201200000 +0800">
    <title lang="zh">新闻联播</title>
  </programme>
  <programme channel="CCTV1" start="20261201200000 +0800" stop="20261201203000 +0800">
    <title lang="zh">焦点访谈</title>
  </programme>
  <programme channel="CCTV10" start="20261201190000 +0800" stop="20261201200000 +0800">
    <title lang="zh">剧说历史（第二季）-44</title>
  </programme>
  <programme channel="CCTV10" start="20261201200000 +0800">
    <title lang="zh">没有 stop 的条目</title>
  </programme>
  <programme channel="CCTV10" start="20261201200000 +0800" stop="20261201200000 +0800">
    <title lang="zh"></title>
  </programme>
</tv>
''';

void main() {
  group('parseXmltv', () {
    test('读出频道名与节目，坏条目被跳过', () {
      final EpgTable table = parseXmltv(_xml);
      expect(table.channelCount, 2);
      expect(table.displayNames['CCTV1'], 'CCTV1 综合');
      // CCTV10 只有一条完整节目（缺 stop 与空标题的两条被丢掉）
      expect(table.byChannel['CCTV10']!.length, 1);
      expect(table.byChannel['CCTV1']!.length, 2);
      expect(table.byChannel['CCTV1']!.first.title, '新闻联播');
    });

    test('节目按开始时间升序，便于线性查当前档', () {
      final EpgTable table = parseXmltv(_xml);
      final List<EpgProgramme> list = table.byChannel['CCTV1']!;
      expect(list.first.start.isBefore(list.last.start), isTrue);
    });

    test('programmeAt 左闭右开，边界与空档都如实返回', () {
      final EpgTable table = parseXmltv(_xml);
      final DateTime start = parseXmltvTime('20261201190000 +0800')!;
      final DateTime mid = start.add(const Duration(minutes: 30));
      final DateTime boundary = start.add(const Duration(hours: 1));

      expect(table.programmeAt('CCTV1', mid)?.title, '新闻联播');
      // 右边界属于下一档
      expect(table.programmeAt('CCTV1', boundary)?.title, '焦点访谈');
      // 早于第一档 → null，不编造
      expect(
        table.programmeAt('CCTV1', start.subtract(const Duration(minutes: 1))),
        isNull,
      );
      // 不存在的频道 → null
      expect(table.programmeAt('NOT-EXIST', mid), isNull);
    });

    test('nextAfter 给下一档，最后一档之后返回 null', () {
      final EpgTable table = parseXmltv(_xml);
      final DateTime start = parseXmltvTime('20261201190000 +0800')!;
      expect(table.nextAfter('CCTV1', start)?.title, '焦点访谈');
      expect(
        table.nextAfter('CCTV1', start.add(const Duration(hours: 2))),
        isNull,
      );
    });

    test('channelIdByName 按台名反查，空名返回 null', () {
      final EpgTable table = parseXmltv(_xml);
      expect(table.channelIdByName('CCTV10'), 'CCTV10');
      expect(table.channelIdByName('不存在'), isNull);
      expect(table.channelIdByName(''), isNull);
    });

    test('空文本返回空表而不是崩溃', () {
      final EpgTable table = parseXmltv('');
      expect(table.isEmpty, isTrue);
      expect(table.programmeCount, 0);
    });
  });

  group('parseXmltvTime', () {
    test('带时区偏移换算到本机时区，往返一致', () {
      final DateTime? t = parseXmltvTime('20261201190000 +0800');
      expect(t, isNotNull);
      // 换回 UTC 后应当等于 UTC 11:00
      expect(t!.toUtc(), DateTime.utc(2026, 12, 1, 11));
    });

    test('不认的写法返回 null，不猜', () {
      expect(parseXmltvTime(''), isNull);
      expect(parseXmltvTime('2026-12-01 19:00:00'), isNull);
      expect(parseXmltvTime('abc'), isNull);
    });
  });

  group('epgFromBytes', () {
    test('gzip 内容自动解压（真机 epg.xml.gz 就是这个形态）', () {
      final List<int> gz = gzip.encode(utf8.encode(_xml));
      expect(looksLikeGzip(gz), isTrue);
      final EpgTable table = epgFromBytes(gz);
      expect(table.channelCount, 2);
      expect(table.byChannel['CCTV1']!.first.title, '新闻联播');
    });

    test('裸 XML 也认', () {
      final EpgTable table = epgFromBytes(utf8.encode(_xml));
      expect(table.channelCount, 2);
    });

    test('不是 XML / 不是 gzip 时返回空表', () {
      expect(epgFromBytes(const <int>[]).isEmpty, isTrue);
      expect(
        epgFromBytes(utf8.encode('<html>403 Forbidden</html>')).isEmpty,
        isTrue,
      );
      // 声称是 gzip 但内容坏掉 → 空表，不抛
      expect(epgFromBytes(<int>[0x1f, 0x8b, 0x00, 0x01, 0x02]).isEmpty, isTrue);
    });
  });
}
