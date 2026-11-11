import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

import 'package:m3_catvod/ui/player/controller/player_facade.dart';

/// B2-1：HLS 类型识别与 `formatHint` 传递的单测。
///
/// 判定只读 URL；controller 构造只走 `video_player` 公开 API（不 initialize，不触网）。
const String _proxy = 'http://127.0.0.1:9978/proxy';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isHlsSourceUrl：显式信号判定', () {
    test('do=m3u8 → HLS', () {
      expect(isHlsSourceUrl('$_proxy?do=m3u8&url=https%3A%2F%2Fa.example.com%2Fx%2Findex.m3u8'), isTrue);
      expect(isHlsSourceUrl('$_proxy?do=m3u8'), isTrue);
      expect(isHlsSourceUrl('$_proxy?do=m3u8&url=%2Fa&headers=VXNlcg%3D%3D'), isTrue);
      // 代理 URL 里 url 参数指向 TS 也仍然是 HLS 清单路由（do 才是路由信号）
      expect(isHlsSourceUrl('$_proxy?do=m3u8&url=https%3A%2F%2Fa%2Fseg%2F1.ts'), isTrue);
    });

    test('do=segment → 非 HLS（即使 url 参数里带 .m3u8）', () {
      expect(isHlsSourceUrl('$_proxy?do=segment&url=https%3A%2F%2Fa%2Fseg%2F1.ts'), isFalse);
      expect(isHlsSourceUrl('$_proxy?do=segment&url=https%3A%2F%2Fa%2Findex.m3u8'), isFalse);
    });

    test('普通 MP4 / MKV → 非 HLS', () {
      expect(isHlsSourceUrl('https://cdn.example.com/v/def.mp4'), isFalse);
      expect(isHlsSourceUrl('https://cdn.example.com/v/def.MP4?sign=abc'), isFalse);
      expect(isHlsSourceUrl('https://cdn.example.com/v/def.mkv'), isFalse);
      expect(isHlsSourceUrl('https://cdn.example.com/v/def.mp4.m3u8x'), isFalse);
      expect(isHlsSourceUrl('https://cdn.example.com/v/def.mp4/index.html'), isFalse);
    });

    test('.m3u8 后缀忽略大小写，do 值也忽略大小写', () {
      expect(isHlsSourceUrl('https://cdn.example.com/v/INDEX.M3U8'), isTrue);
      expect(isHlsSourceUrl('https://cdn.example.com/v/a.M3u8?t=1'), isTrue);
      expect(isHlsSourceUrl('$_proxy?do=M3U8'), isTrue);
      // 后缀必须真的在结尾，不是子串
      expect(isHlsSourceUrl('https://cdn.example.com/v/a.m3u8/extra'), isFalse);
      expect(isHlsSourceUrl('https://cdn.example.com/v/a.m3u8x'), isFalse);
    });

    test('m3u8 出现在无关位置不误判', () {
      expect(isHlsSourceUrl('$_proxy?q=m3u8'), isFalse);
      expect(isHlsSourceUrl('$_proxy?xdo=m3u8'), isFalse);
      expect(isHlsSourceUrl('$_proxy?do=m3u8x'), isFalse);
      expect(isHlsSourceUrl('$_proxy?do=m3u'), isFalse);
      expect(isHlsSourceUrl('$_proxy?m3u8=1'), isFalse);
      expect(isHlsSourceUrl('https://a.example.com/m3u8/1.mp4'), isFalse);
      // 只有 url 参数以 .m3u8 结尾、路径是 /proxy —— 不主动声明
      expect(isHlsSourceUrl('$_proxy?url=https%3A%2F%2Fa%2Findex.m3u8'), isFalse);
    });

    test('多余或无关查询参数不影响判定', () {
      expect(isHlsSourceUrl('$_proxy?a=1&do=m3u8&b=2&c=3'), isTrue);
      expect(isHlsSourceUrl('$_proxy?a=1&b=2'), isFalse);
      // 重复 do：与 ProxyServer.parseQuery 的「首个 key 生效」保持一致，避免提示与服务端路由不一致
      expect(isHlsSourceUrl('$_proxy?do=m3u8&do=segment'), isTrue);
      expect(isHlsSourceUrl('$_proxy?do=segment&do=m3u8'), isFalse);
    });

    test('空 URL 与异常 URL 安全处理（不抛异常）', () {
      for (final String s in <String>[
        '',
        '   ',
        'not a url',
        'http://',
        '://bad',
        '%E0%A4%A',
        'http://[::1',
        'http://127.0.0.1:9978/proxy?do=%E0%A4%A',
        'http://127.0.0.1:9978/proxy?do',
      ]) {
        expect(isHlsSourceUrl(s), isFalse, reason: 'url=$s');
      }
    });
  });

  group('buildNetworkController：formatHint 传递', () {
    test('HLS：formatHint=hls，URL 与 headers 原样保留', () {
      const String url =
          'http://127.0.0.1:9978/proxy?do=m3u8&url=https%3A%2F%2Fa.example.com%2Fx%2Findex.m3u8&headers=VXNlci1BZ2VudA%3D%3D';
      const Map<String, String> headers = <String, String>{
        'User-Agent': 'M3CatVod/1.0',
        'Referer': 'https://a.example.com/',
      };

      final VideoPlayerController c = VideoPlayerFacade.buildNetworkController(url, headers);

      expect(c.formatHint, VideoFormat.hls);
      expect(c.dataSource, url, reason: 'URL 不能被改写');
      expect(c.httpHeaders, same(headers), reason: 'headers 不能被丢弃或重建');
      expect(c.httpHeaders['User-Agent'], 'M3CatVod/1.0');
      // 查询参数（含被编码的 url / headers）不解码、不丢失
      expect(Uri.parse(c.dataSource).queryParameters['url'], 'https://a.example.com/x/index.m3u8');
      expect(Uri.parse(c.dataSource).queryParameters['headers'], 'VXNlci1BZ2VudA==');
      expect(Uri.parse(c.dataSource).queryParameters['do'], 'm3u8');
    });

    test('.m3u8 直连也声明 HLS', () {
      final VideoPlayerController c =
          VideoPlayerFacade.buildNetworkController('https://cdn.example.com/v/INDEX.M3U8?t=1', const <String, String>{});
      expect(c.formatHint, VideoFormat.hls);
      expect(c.dataSource, 'https://cdn.example.com/v/INDEX.M3U8?t=1');
    });

    test('MP4：不声明 HLS，headers 仍保留', () {
      const Map<String, String> headers = <String, String>{'Referer': 'https://a.example.com/'};
      final VideoPlayerController c =
          VideoPlayerFacade.buildNetworkController('https://cdn.example.com/v/def.mp4', headers);

      expect(c.formatHint, isNull);
      expect(c.httpHeaders['Referer'], 'https://a.example.com/');
      expect(c.dataSource, 'https://cdn.example.com/v/def.mp4');
    });

    test('do=segment 的代理 URL：不声明 HLS', () {
      final VideoPlayerController c = VideoPlayerFacade.buildNetworkController(
        '$_proxy?do=segment&url=https%3A%2F%2Fa%2Fseg%2F1.ts',
        const <String, String>{'Range': 'bytes=0-1'},
      );
      expect(c.formatHint, isNull);
      expect(c.httpHeaders['Range'], 'bytes=0-1');
    });
  });
}
