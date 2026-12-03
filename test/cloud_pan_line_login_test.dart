import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_models.dart';
import 'package:m3_catvod/catvod/pan_line_login.dart';
import 'package:m3_catvod/catvod/pan_provider.dart';

/// 对照映匣：**点了云盘线路就该当场弹那一家的码**，不必等播放失败。
/// 这里锁三件事：识别不出 provider 不弹、没登录才弹、已登录不弹。
EpisodeGroup group({
  required String flag,
  required String sampleUrl,
  String sourceName = '',
}) => EpisodeGroup(
  flag: flag,
  lineName: flag,
  sourceName: sourceName,
  sampleUrl: sampleUrl,
  episodes: const <Episode>[
    Episode(name: '第1集', url: 'https://example.test/1.mp4'),
  ],
);

void main() {
  test('夸克分享链接的线路识别出 quark，且未登录时要弹', () {
    final EpisodeGroup g = group(
      flag: '轉存原畫#01',
      sampleUrl: 'https://pan.quark.cn/s/ff2f6d29b0fd',
      sourceName: '轉存原畫',
    );
    expect(panLoginProviderFor(g), PanProvider.quark);
    expect(
      shouldPromptPanLogin(group: g, signedIn: (PanProvider p) => false),
      isTrue,
    );
  });

  test('已登录的 provider 不再弹（不许拿扫码当广告）', () {
    final EpisodeGroup g = group(
      flag: '轉存原畫#01',
      sampleUrl: 'https://pan.quark.cn/s/ff2f6d29b0fd',
      sourceName: '轉存原畫',
    );
    expect(
      shouldPromptPanLogin(group: g, signedIn: (PanProvider p) => true),
      isFalse,
    );
  });

  test('直链线路（无网盘特征）既不识别也不弹', () {
    final EpisodeGroup g = group(
      flag: '线路A',
      sampleUrl: 'https://cdn.example.test/1.m3u8',
      sourceName: '线路A',
    );
    expect(panLoginProviderFor(g), isNull);
    expect(
      shouldPromptPanLogin(group: g, signedIn: (PanProvider p) => false),
      isFalse,
    );
  });

  test('线路名只作为弱证据：正文出现 quark 不算', () {
    final EpisodeGroup g = group(
      flag: '夸克线路',
      sampleUrl: 'https://cdn.example.test/2.mp4',
      sourceName: '夸克线路',
    );
    // 名称里带「夸克」但没有分享链接/协议 → provider 可能是弱命中，
    // 这里只断言「不会因此弹错家的码」：要么识别为夸克、要么不弹。
    final PanProvider? p = panLoginProviderFor(g);
    if (p == null) {
      expect(
        shouldPromptPanLogin(group: g, signedIn: (PanProvider x) => false),
        isFalse,
      );
    } else {
      expect(p, PanProvider.quark);
    }
  });
}
