import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_line_label.dart';

EpisodeGroup _group({
  required String flag,
  required String sampleUrl,
  String? label,
  int episodes = 1,
}) {
  return EpisodeGroup(
    flag: flag,
    label: label ?? flag,
    sourceName: flag,
    sampleUrl: sampleUrl,
    episodes: <Episode>[
      for (int i = 1; i <= episodes; i++)
        Episode(name: '第$i集', url: sampleUrl),
    ],
  );
}

void main() {
  group('panLineBadge', () {
    test('夸克分享链接 → 夸克网盘', () {
      final EpisodeGroup g = _group(
        flag: '夸克转存',
        sampleUrl: 'https://pan.quark.cn/s/ff2f6d29b0fd',
      );
      expect(panLineBadge(g), '夸克网盘');
    });

    test('百度分享链接（带提取码）→ 百度网盘', () {
      final EpisodeGroup g = _group(
        flag: '至尊线路',
        sampleUrl: 'https://pan.baidu.com/s/1IAITTSAmbGKZhPGH4snmow?pwd=1202',
      );
      expect(panLineBadge(g), '百度网盘');
    });

    test('UC / 阿里 → 各自的中文名', () {
      expect(
        panLineBadge(_group(flag: 'x', sampleUrl: 'https://drive.uc.cn/s/abc')),
        'UC网盘',
      );
      expect(
        panLineBadge(
          _group(flag: 'x', sampleUrl: 'https://www.alipan.com/s/abc'),
        ),
        '阿里云盘',
      );
    });

    test('直链 m3u8 不加徽标', () {
      final EpisodeGroup g = _group(
        flag: '自检线路A',
        sampleUrl: 'https://example.com/a.m3u8',
      );
      expect(panLineBadge(g), '');
    });

    test('认不出的网盘不加徽标（不猜）', () {
      final EpisodeGroup g = _group(
        flag: '某个网盘',
        sampleUrl: 'https://example.com/share/abc',
      );
      expect(panLineBadge(g), '');
    });
  });

  group('panLineTitle', () {
    test('线路名 + 徽标', () {
      final EpisodeGroup g = _group(
        flag: '夸克转存',
        label: '夸克转存',
        sampleUrl: 'https://pan.quark.cn/s/abc',
      );
      expect(panLineTitle(g), '夸克转存 · 夸克网盘');
    });

    test('直链线路只回线路名', () {
      final EpisodeGroup g = _group(
        flag: '自检线路A',
        sampleUrl: 'https://example.com/a.m3u8',
      );
      expect(panLineTitle(g), '自检线路A');
    });
  });

  group('stripPanShareLinks', () {
    test('摘掉夸克分享链接，保留正文', () {
      const String raw =
          'https://pan.quark.cn/s/ff2f6d29b0fd\n这是一部关于海难后重生的电影。';
      expect(stripPanShareLinks(raw), '这是一部关于海难后重生的电影。');
    });

    test('摘掉百度分享链接（含提取码）', () {
      const String raw =
          '本片资源：https://pan.baidu.com/s/1abc?pwd=1202 提取码 1202';
      final String out = stripPanShareLinks(raw);
      expect(out.contains('pan.baidu.com'), isFalse);
      expect(out.contains('提取码 1202'), isTrue);
    });

    test('普通网址不动（不改站源内容）', () {
      const String raw = '取材自 https://movie.douban.com/subject/123/ 的公开资料';
      expect(stripPanShareLinks(raw), raw);
    });

    test('没有链接时原样返回', () {
      const String raw = '该作品暂无简介';
      expect(stripPanShareLinks(raw), raw);
    });

    test('全是被摘掉的链接时返回空串', () {
      expect(stripPanShareLinks('https://pan.quark.cn/s/abc'), '');
    });
  });
}
