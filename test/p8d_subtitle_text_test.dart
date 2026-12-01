import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/subtitle/subtitle_text.dart';

/// P8d：字幕解析（纯 Dart，语义对齐上游 MisaTV `subtitle_text.dart`）。
void main() {
  group('时间码', () {
    test('HH:MM:SS,mmm 与中文/点号分隔都能认', () {
      expect(parseSubtitleTimecode('00:01:02,500'), closeTo(62.5, 1e-9));
      expect(parseSubtitleTimecode('01:02:03.004'), closeTo(3723.004, 1e-9));
      expect(parseSubtitleTimecode('00:00:00,050'), closeTo(0.05, 1e-9));
    });

    test('缺小时的 MM:SS,mmm 也支持', () {
      expect(parseSubtitleTimecode('02:03,250'), closeTo(123.25, 1e-9));
    });

    test('认不出返回 null，不返回 0', () {
      expect(parseSubtitleTimecode('乱码'), isNull);
      expect(parseSubtitleTimecode(''), isNull);
    });
  });

  group('SRT', () {
    const String srt =
        '\uFEFF1\r\n'
        '00:00:01,000 --> 00:00:03,500\r\n'
        '第一句\r\n'
        '\r\n'
        '2\r\n'
        '00:00:04,000 --> 00:00:06,000\r\n'
        '第二句\r\n'
        '换行第二行\r\n'
        '\r\n';

    test('按块解析，保留多行正文', () {
      final List<SubtitleCue> cues = parseSrt(srt);
      expect(cues.length, 2);
      expect(cues.first.start, closeTo(1.0, 1e-9));
      expect(cues.first.end, closeTo(3.5, 1e-9));
      expect(cues.first.text, '第一句');
      expect(cues.last.text, '第二句\n换行第二行');
    });

    test('坏块（时间倒挂 / 无时间行 / 空正文）被跳过，不编造', () {
      const String broken =
          '1\n00:00:05,000 --> 00:00:04,000\n倒挂\n\n'
          '2\n没有时间行\n\n'
          '3\n00:00:07,000 --> 00:00:08,000\n\n';
      expect(parseSrt(broken), isEmpty);
    });

    test('cueTextAt 左闭右开，交界处不双命中', () {
      final List<SubtitleCue> cues = parseSrt(srt);
      expect(cueTextAt(cues, 0.5), isEmpty);
      expect(cueTextAt(cues, 1.0), '第一句');
      expect(cueTextAt(cues, 3.5), isEmpty, reason: '3.5 已属第二句之前、第一句之外');
      expect(cueTextAt(cues, 4.0), '第二句\n换行第二行');
    });
  });

  group('WebVTT', () {
    test('跳过 NOTE/STYLE 块，忽略 cue 设置', () {
      const String vtt =
          'WEBVTT - 测试\n\n'
          'NOTE 这是注释\n不该出现\n\n'
          'STYLE\n::cue { color: red }\n\n'
          '1\n00:00:02.000 --> 00:00:04.000 align:start\n你好\n';
      final List<SubtitleCue> cues = parseVtt(vtt);
      expect(cues.length, 1);
      expect(cues.single.text, '你好');
      expect(cues.single.start, closeTo(2.0, 1e-9));
    });
  });

  group('ASS', () {
    test('取 Dialogue 行的起止与末段文本，去掉样式标签', () {
      const String ass =
          '[Script Info]\nTitle: x\n\n'
          '[Events]\n'
          'Dialogue: 0,0:00:01.00,0:00:02.50,Default,,0,0,0,,{\\b1}加粗文本\n'
          'Comment: 0,0:00:03.00,0:00:04.00,Default,,0,0,0,,注释行\n';
      final List<SubtitleCue> cues = parseAss(ass);
      expect(cues.length, 1);
      expect(cues.single.start, closeTo(1.0, 1e-9));
      expect(cues.single.end, closeTo(2.5, 1e-9));
      expect(cues.single.text, '加粗文本');
    });
  });

  group('文件分派', () {
    test('扩展名说谎时按内容嗅探', () {
      const String assBody =
          '[Script Info]\n\n[Events]\n'
          'Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,嗅探成功\n';
      final List<SubtitleCue> cues = parseSubtitleFile('wrong.srt', assBody);
      expect(cues.single.text, '嗅探成功');
    });

    test('真 SRT 走扩展名即可', () {
      const String srt = '1\n00:00:01,000 --> 00:00:02,000\nok\n';
      expect(parseSubtitleFile('a.srt', srt).single.text, 'ok');
    });
  });

  group('时间偏移', () {
    test('整体后移/前移；完全落到 0 前丢弃，跨零钳到 0', () {
      final List<SubtitleCue> base = <SubtitleCue>[
        const SubtitleCue(start: 1, end: 2, text: 'a'),
        const SubtitleCue(start: 10, end: 12, text: 'b'),
      ];
      final List<SubtitleCue> later = shiftCues(base, 1.5);
      expect(later.first.start, closeTo(2.5, 1e-9));
      final List<SubtitleCue> earlier = shiftCues(base, -11);
      expect(earlier.length, 1, reason: 'a 完全落到 0 前应被丢弃');
      expect(earlier.single.start, 0);
      expect(earlier.single.text, 'b');
    });
  });

  group('回写 SRT', () {
    test('cuesToSrt 能再解析回来（往返一致）', () {
      final List<SubtitleCue> cues = <SubtitleCue>[
        const SubtitleCue(start: 0.5, end: 2.25, text: '一'),
        const SubtitleCue(start: 3723.004, end: 3724.5, text: '二\n续行'),
      ];
      final List<SubtitleCue> again = parseSrt(cuesToSrt(cues));
      expect(again.length, 2);
      expect(again.last.start, closeTo(3723.004, 1e-6));
      expect(again.last.text, '二\n续行');
    });
  });

  group('解码', () {
    test('UTF-8 带 BOM 正确去掉 BOM', () {
      final List<int> bytes = <int>[0xef, 0xbb, 0xbf, ...utf8.encode('你好')];
      final SubtitleDecode r = decodeSubtitleBytes(bytes);
      expect(r.text, '你好');
      expect(r.usedFallback, isFalse);
    });

    test('UTF-16LE 走 BOM 分支', () {
      final List<int> bytes = <int>[0xff, 0xfe, 0x60, 0x4f, 0x7d, 0x59];
      expect(decodeSubtitleBytes(bytes).text, '你好');
    });

    test('非 UTF-8 字节不抛异常，但标记 usedFallback', () {
      final SubtitleDecode r = decodeSubtitleBytes(<int>[
        0xd6,
        0xd0,
        0xce,
        0xc4,
      ]);
      expect(r.usedFallback, isTrue);
      expect(r.text, isNotEmpty);
    });
  });
}
