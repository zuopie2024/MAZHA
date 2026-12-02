import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/live/live_parser.dart';

const String _m3u = '''
#EXTM3U url-tvg="http://epg.local/e.xml"
#EXTINF:-1 tvg-id="cctv1" tvg-name="CCTV-1" tvg-logo="http://logo/1.png" tvg-chno="1" group-title="央视",CCTV-1 综合
http://live.local/cctv1.m3u8
#EXTINF:-1 group-title="央视" http-user-agent="okhttp",CCTV-2 财经
http://live.local/cctv2.m3u8
#EXTINF:-1 group-title="卫视",湖南卫视
http://live.local/hunan.m3u8|User-Agent=VLC&Referer=http://live.local
#EXTINF:-1 group-title="卫视",没有地址的频道
''';

const String _txt = '''
央视频道,#genre#
CCTV-1,http://live.local/cctv1.m3u8
CCTV-2,http://live.local/cctv2.m3u8#http://live2.local/cctv2.m3u8
卫视频道,#genre#
湖南卫视,http://live.local/hunan.m3u8|User-Agent=VLC
''';

void main() {
  group('格式判定', () {
    test('含 #EXTM3U 且不含 #genre# 才当 M3U', () {
      expect(looksLikeM3u('#EXTM3U\n#EXTINF:-1,a\nhttp://x/1'), isTrue);
      expect(looksLikeM3u('#EXTM3U\n频道,#genre#\nA,http://x/1'), isFalse);
      expect(looksLikeM3u('频道,#genre#\nA,http://x/1'), isFalse);
    });

    test('空文本返回空清单，不抛异常', () {
      final playlist = parseLivePlaylist('   ');
      expect(playlist.isEmpty, isTrue);
      expect(playlist.groups, isEmpty);
    });
  });

  group('M3U', () {
    late LivePlaylist playlist;

    setUp(() => playlist = parseLivePlaylist(_m3u));

    test('按 group-title 分组，读到 EPG 地址', () {
      expect(playlist.epg, 'http://epg.local/e.xml');
      expect(playlist.groups.map((g) => g.name).toList(), <String>['央视', '卫视']);
      expect(playlist.groups.first.channels.length, 2);
    });

    test('频道属性完整带出（编号/图标/ID/UA）', () {
      final channel = playlist.channels.first;
      expect(channel.name, 'CCTV-1 综合');
      expect(channel.number, '1');
      expect(channel.logo, 'http://logo/1.png');
      expect(channel.tvgId, 'cctv1');
      expect(channel.tvgName, 'CCTV-1');
      expect(channel.urls, <String>['http://live.local/cctv1.m3u8']);
    });

    test('http-user-agent 生效；地址里的 | 后面是请求头', () {
      final cctv2 = playlist.channels.firstWhere((c) => c.name == 'CCTV-2 财经');
      expect(cctv2.userAgent, 'okhttp');
      final hunan = playlist.channels.firstWhere((c) => c.name == '湖南卫视');
      expect(hunan.urls, <String>['http://live.local/hunan.m3u8']);
      expect(hunan.headers['User-Agent'], 'VLC');
      expect(hunan.headers['Referer'], 'http://live.local');
    });

    test('只有 #EXTINF 没有地址的条目不算频道', () {
      expect(playlist.channels.any((c) => c.name == '没有地址的频道'), isFalse);
      expect(playlist.channelCount, 3);
    });
  });

  group('TXT', () {
    late LivePlaylist playlist;

    setUp(() => playlist = parseLivePlaylist(_txt));

    test('#genre# 起分组，逗号后是地址', () {
      expect(playlist.groups.map((g) => g.name).toList(), <String>[
        '央视频道',
        '卫视频道',
      ]);
      expect(
        playlist.groups.first.channels.map((c) => c.name).toList(),
        <String>['CCTV-1', 'CCTV-2'],
      );
    });

    test('一个频道多地址用 # 分隔，全部保留', () {
      final cctv2 = playlist.channels.firstWhere((c) => c.name == 'CCTV-2');
      expect(cctv2.urls, <String>[
        'http://live.local/cctv2.m3u8',
        'http://live2.local/cctv2.m3u8',
      ]);
    });

    test('地址后的 | 请求头也认', () {
      final hunan = playlist.channels.firstWhere((c) => c.name == '湖南卫视');
      expect(hunan.headers['User-Agent'], 'VLC');
    });

    test('没有分组行时先建一个空分组（与上游一致）', () {
      final playlist = parseLivePlaylist('CCTV-1,http://live.local/cctv1.m3u8');
      expect(playlist.groups.length, 1);
      expect(playlist.groups.first.name, '');
      expect(playlist.channelCount, 1);
    });
  });

  test('x-tvg-url 也当节目单地址（真机 tv/iptv.php 的写法）', () {
    final playlist = parseLivePlaylist(
      '#EXTM3U x-tvg-url="https://gitee.com/epg/112114.xml.gz"\n'
      '#EXTINF:-1 group-title="央视频道",CCTV1\n'
      'http://173.208.212.130:8181/720p/cctv1.m3u8\n',
    );
    expect(playlist.epg, 'https://gitee.com/epg/112114.xml.gz');
    expect(playlist.channelCount, 1);
  });
}
