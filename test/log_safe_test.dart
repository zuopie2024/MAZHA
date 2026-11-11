import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/diag/log_safe.dart';

/// P2-08A3：`sourceLog` 安全描述的最终文本断言（不是只测内部辅助）。
void main() {
  group('logDescribeUrl', () {
    test('带签名查询的媒体直链', () {
      const String hex = '4a9396a487c5559f4bcfb6bd2cab7071';
      final String url =
          'https://groupvideo.photo.qq.com/10002-1071_x.mp4?dis_k=$hex&dis_t=1794365139';
      final String out = logDescribeUrl(url);
      expect(out, 'url(scheme=https,host=groupvideo.photo.qq.com,ext=mp4,len=${url.length})');
      expect(out.contains(hex), isFalse);
      expect(out.contains('dis_k'), isFalse);
      expect(out.contains('dis_t'), isFalse);
      expect(out.contains('/10002'), isFalse);
    });

    test('嵌套 url 载荷的播放页', () {
      final String payload = 'F' * 112;
      final String url = 'https://hhjx.hhplayer.com/?url=$payload';
      final String out = logDescribeUrl(url);
      expect(out, 'url(scheme=https,host=hhjx.hhplayer.com,ext=-,len=${url.length})');
      expect(out.contains(payload), isFalse);
      expect(out.contains('?url'), isFalse);
    });

    test('大小写混写与端口', () {
      const String url = 'HTTPS://CDN.Example.COM:8443/Movie.M3U8?Sign=SECRET';
      final String out = logDescribeUrl(url);
      expect(out, 'url(scheme=https,host=cdn.example.com,port=8443,ext=m3u8,len=${url.length})');
      expect(out.contains('SECRET'), isFalse);
      expect(out.contains('Sign'), isFalse);
    });

    test('IPv6 / IPv4 / 无端口', () {
      expect(
        logDescribeUrl('http://[::1]:8080/a.ts'),
        'url(scheme=http,host=[::1],port=8080,ext=ts,len=22)',
      );
      expect(
        logDescribeUrl('http://127.0.0.1:9978/proxy?do=segment'),
        'url(scheme=http,host=127.0.0.1,port=9978,ext=-,len=38)',
      );
      expect(
        logDescribeUrl('https://v.test/a/b.m3u8'),
        'url(scheme=https,host=v.test,ext=m3u8,len=23)',
      );
    });

    test('编码与超长 host', () {
      expect(
        logDescribeUrl('https://x.test/p%2Fsecret%252F.mp4'),
        'url(scheme=https,host=x.test,ext=mp4,len=34)',
      );
      final String host = 'a' * 100;
      final String url = 'https://$host.com/x.mp4';
      final String out = logDescribeUrl(url);
      expect(out, 'url(scheme=https,host=long,ext=mp4,len=${url.length})');
      expect(out.contains(host), isFalse);
    });

    test('无效与空值', () {
      expect(logDescribeUrl(null), 'url(bad,len=0)');
      expect(logDescribeUrl(''), 'url(bad,len=0)');
      expect(logDescribeUrl('   '), 'url(bad,len=0)');
      expect(logDescribeUrl('not a url'), 'url(bad,len=9)');
      expect(logDescribeUrl('data:video/mp4;base64,AAAA'), 'url(bad,len=26)');
      expect(logDescribeUrl('https://'), 'url(bad,len=8)');
      expect(logDescribeUrl('https://[::1/a.ts'), 'url(bad,len=17)');
    });
  });

  group('logDescribeRef', () {
    test('URL 走结构化描述', () {
      expect(
        logDescribeRef('https://vip.ffzy-plays.com/20261003/59027_0107d843/index.m3u8@ffm3u8@剧名@01'),
        startsWith('url(scheme=https,host=vip.ffzy-plays.com,ext=-,len='),
      );
    });

    test('非 URL 的站源 id 只留长度', () {
      expect(logDescribeRef('4342.html'), 'id(len=9)');
      expect(logDescribeRef('quarkown://a/b?pwd=SECRET'), 'id(len=25)');
      expect(logDescribeRef(null), 'id(len=0)');
      expect(logDescribeRef(''), 'id(len=0)');
    });

    test('历史日志行不会出现原文', () {
      const String vodId =
          'https://vip.ffzy-plays.com/20261003/59027_0107d843/index.m3u8@ffm3u8@黑色五叶草第二季@01';
      final String line =
          'SOURCE_03_B history.write site=视界 vod=${logDescribeRef(vodId)} flag=FF有广 ep.len=80 pos=0 dur=1';
      expect(line.contains('/20261003/'), isFalse);
      expect(line.contains('index.m3u8'), isFalse);
      expect(line.contains('黑色五叶草'), isFalse);
      expect(line.contains('vod=url(scheme=https,host=vip.ffzy-plays.com'), isTrue);
    });
  });
}
