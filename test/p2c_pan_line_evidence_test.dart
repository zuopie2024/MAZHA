import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_line_login.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';

/// 四条「夸克网盘」线路的定责用例（P2-② §3.4：名字不许当唯一证据）。
///
/// 真机日志（`source_03_b.log`，2026-12-04 10:58）里这几条线路的实际形态：
///   * `夸父原` / flag `轉存原畫`：集地址是网盘分享 → 要登录；
///   * `嘟嘟无限` / flag `代理普畫`：集地址是普通 http(s) → 不该弹码。
/// 下面用同样的形状构造 EpisodeGroup，钉住「要不要登录」这一层判定。
EpisodeGroup _group({
  required String label,
  required String flag,
  required List<String> urls,
}) {
  return EpisodeGroup(
    flag: flag,
    label: label,
    lineName: label,
    sourceName: label,
    episodes: <Episode>[
      for (int i = 0; i < urls.length; i++)
        Episode(name: '第${i + 1}集', url: urls[i]),
    ],
  );
}

void main() {
  test('夸父原 / 轉存原畫：集地址是 quark 分享 → 需要登录', () {
    final EpisodeGroup g = _group(
      label: '夸父原.夸克网盘',
      flag: '轉存原畫',
      urls: const <String>['quark://a1b2c3d4e5f6/0123456789abcdef'],
    );
    expect(g.pan.provider, PanProvider.quark);
    expect(g.pan.evidence, PanEvidence.scheme);
    expect(panLineNeedsLogin(g), isTrue);
  });

  test('夸父智 / 轉存原畫#02：分享页地址同样算需要登录', () {
    final EpisodeGroup g = _group(
      label: '夸父智.夸克网盘',
      flag: '轉存原畫#02',
      urls: const <String>['https://pan.quark.cn/s/a1b2c3d4e5f6'],
    );
    expect(g.pan.evidence, PanEvidence.shareUrl);
    expect(g.pan.provider, PanProvider.quark);
    expect(panLineNeedsLogin(g), isTrue);
  });

  test('嘟嘟无限 / 代理普畫：只有名字 + 普通 http(s) → 不弹码', () {
    final EpisodeGroup g = _group(
      label: '嘟嘟无限.夸克网盘',
      flag: '代理普畫#02',
      urls: const <String>[
        'https://cdn.example.com/vod/134877/1/index.m3u8',
        'https://cdn.example.com/vod/134877/2/index.m3u8',
      ],
    );
    // 名字里的「夸克」是站源自己的标注，证据只有 label。
    expect(g.pan.evidence, PanEvidence.label);
    expect(panLineNeedsLogin(g), isFalse);
  });

  test('优汐原：只有名字、没有地址 → 保守不弹码', () {
    final EpisodeGroup g = _group(
      label: '优汐原.夸克网盘',
      flag: '优汐原',
      urls: const <String>[],
    );
    expect(panLineNeedsLogin(g), isFalse);
  });

  test('识别不出来的线路一律不弹码', () {
    final EpisodeGroup g = _group(
      label: '线路A',
      flag: '线路A',
      urls: const <String>['https://cdn.example.com/a.m3u8'],
    );
    expect(g.pan.known, isFalse);
    expect(panLineNeedsLogin(g), isFalse);
  });

  test('插件自有 scheme（dudu://）不弹码，且标记插件家族', () {
    final EpisodeGroup g = _group(
      label: '嘟嘟无限',
      flag: '嘟嘟',
      urls: const <String>['dudu://abc123'],
    );
    // dudu 是插件家族 scheme：识别为 unknown + familyScheme，交给插件自己登录。
    expect(g.pan.known, isFalse);
    expect(g.pan.familyScheme, 'dudu');
    expect(panLineNeedsLogin(g), isFalse);
    expect(panLoginProviderFor(g), isNull);
  });
}
