import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';
import 'package:m3_catvod/catvod/live/live_probe.dart';
import 'package:m3_catvod/config/subscription_envelope.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

TvBoxLive _live({
  String name = '测试直播',
  String url = 'http://live.local/t.txt',
}) {
  return TvBoxLive(name: name, url: url);
}

void main() {
  test('M3U 解析成功时带出分组、频道数与节目单', () async {
    const String text = '''
#EXTM3U url-tvg="http://epg.local/e.xml"
#EXTINF:-1 group-title="央视",CCTV-1
http://live.local/1.m3u8
#EXTINF:-1 group-title="央视",CCTV-2
http://live.local/2.m3u8
#EXTINF:-1 group-title="卫视",湖南卫视
http://live.local/3.m3u8
''';
    final summary = await probeLive(
      _live(),
      (live) async => LiveLoad(
        playlist: parseLivePlaylist(text),
        bytes: text.length,
        format: 'm3u',
      ),
    );
    expect(summary.ok, isTrue);
    expect(summary.groups, 2);
    expect(summary.channels, 3);
    expect(summary.epg, 'http://epg.local/e.xml');
    expect(summary.summaryLine, '测试直播 2 个分组 · 3 个频道 · 有节目单');
  });

  test('取回失败时如实记原因，不伪装成功', () async {
    final summary = await probeLive(_live(), (live) async {
      throw StateError('连接被重置');
    });
    expect(summary.ok, isFalse);
    expect(summary.channels, 0);
    expect(summary.summaryLine, contains('解析失败'));
    expect(summary.summaryLine, contains('连接被重置'));
  });

  test('取到内容但一个频道都没有时单独说清楚', () async {
    final summary = await probeLive(
      _live(name: ''),
      (live) async => const LiveLoad(
        playlist: LivePlaylist(epg: '', groups: <LiveGroup>[]),
        bytes: 32,
        format: 'txt',
      ),
    );
    expect(summary.ok, isTrue);
    expect(summary.channels, 0);
    // 名字为空时退化成用地址标识，不让结论变成一句空话。
    expect(summary.summaryLine, contains('http://live.local/t.txt'));
    expect(summary.summaryLine, contains('没有任何频道'));
  });

  test('取到但不是 M3U/TXT 时点明形态不对，而不是说源是空的', () async {
    final summary = await probeLive(
      _live(name: '综合'),
      (live) async => const LiveLoad(
        playlist: LivePlaylist(epg: '', groups: <LiveGroup>[]),
        bytes: 20480,
        format: 'unknown',
      ),
    );
    expect(summary.ok, isTrue);
    expect(summary.summaryLine, contains('20.0 KB'));
    expect(summary.summaryLine, contains('不是 M3U/TXT 形态'));
    expect(summary.summaryLine, isNot(contains('没有任何频道')));
  });

  test('直播正文解码不能走订阅信封：M3U 里的 //host 必须保留', () {
    const String m3u =
        '#EXTM3U\n#EXTINF:-1 group-title="央视",CCTV1\nhttp://173.208.212.130:8181/720p/cctv1.m3u8\n';
    final String decoded = decodeLiveText(utf8.encode(m3u));
    expect(decoded, m3u);
    expect(decoded.contains('://'), isTrue);
    // 反面证据：订阅信封解码会把 // 之后当注释吃掉（真机 42.9 KB 变 2.1 KB 的原因）。
    final String viaEnvelope = decodeSubscriptionBytes(utf8.encode(m3u));
    expect(viaEnvelope.contains('http://173.208'), isFalse);
  });
}
