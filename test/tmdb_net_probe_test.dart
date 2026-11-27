import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_net_probe.dart';

void main() {
  setUp(() {
    TmdbNetProbe.reset();
    TmdbNetProbe.enabled = true;
  });

  tearDown(() {
    TmdbNetProbe.reset();
    TmdbNetProbe.enabled = false;
  });

  group('脱敏', () {
    test('API Key 查询参数被抹掉，路径与其它参数保留', () {
      final String out = TmdbNetProbe.sanitize(
        'https://api.themoviedb.org/3/movie/550?api_key=abc123secret&language=zh-CN',
      );
      expect(out, contains('api_key=***'));
      expect(out, isNot(contains('abc123secret')));
      expect(out, contains('language=zh-CN'));
      expect(out, contains('/3/movie/550'));
    });

    test('Bearer token 一类的敏感键同样脱敏', () {
      final String out = TmdbNetProbe.sanitize(
        'https://api.example.com/3/x?access_token=zzz&session_id=yyy&sig=kkk',
      );
      expect(out, contains('access_token=***'));
      expect(out, contains('session_id=***'));
      expect(out, contains('sig=***'));
      expect(out, isNot(contains('zzz')));
      expect(out, isNot(contains('yyy')));
    });

    test('无查询串时原样保留主机与路径', () {
      expect(
        TmdbNetProbe.sanitize('https://image.tmdb.org/t/p/w500/a.jpg'),
        'https://image.tmdb.org/t/p/w500/a.jpg',
      );
    });

    test('带端口的主机保留端口', () {
      expect(
        TmdbNetProbe.sanitize('http://127.0.0.1:8080/t/p/w92/x.jpg'),
        'http://127.0.0.1:8080/t/p/w92/x.jpg',
      );
    });
  });

  group('失败分层', () {
    test('DNS 解析失败', () {
      expect(
        TmdbNetProbe.layerFor(
          error: Exception('SocketException: Failed host lookup: '
              "'api.themoviedb.org'"),
        ),
        TmdbProbeLayer.dns,
      );
    });

    test('连接超时归到 TCP', () {
      expect(
        TmdbNetProbe.layerFor(
          error: Exception('SocketException: Connection timed out (errno = 110)'),
        ),
        TmdbProbeLayer.tcp,
      );
    });

    test('证书错误归到 TLS', () {
      expect(
        TmdbNetProbe.layerFor(
          error: Exception('HandshakeException: CERTIFICATE_VERIFY_FAILED'),
        ),
        TmdbProbeLayer.tls,
      );
    });

    test('拿到状态码时按状态分层', () {
      expect(TmdbNetProbe.layerFor(status: 200), TmdbProbeLayer.ok);
      expect(TmdbNetProbe.layerFor(status: 401), TmdbProbeLayer.http);
      expect(TmdbNetProbe.layerFor(status: 404), TmdbProbeLayer.http);
      expect(TmdbNetProbe.layerFor(status: 503), TmdbProbeLayer.http);
    });

    test('未知异常不至于谎报成功', () {
      expect(
        TmdbNetProbe.layerFor(error: StateError('boom')),
        TmdbProbeLayer.unknown,
      );
      expect(TmdbNetProbe.layerFor(), TmdbProbeLayer.unknown);
    });
  });

  group('记录行为', () {
    test('关闭时不记录任何东西', () {
      TmdbNetProbe.enabled = false;
      TmdbNetProbe.record(
        channel: TmdbProbeChannel.api,
        url: 'https://api.themoviedb.org/3/configuration',
        layer: TmdbProbeLayer.ok,
        status: 200,
        elapsedMs: 12,
      );
      expect(TmdbNetProbe.entries, isEmpty);
      expect(
        TmdbNetProbe.shouldProbeImage('https://image.tmdb.org/t/p/w92/a.jpg'),
        isFalse,
      );
    });

    test('开启后记录状态码/耗时/最终 URL，且 URL 已脱敏', () {
      TmdbNetProbe.record(
        channel: TmdbProbeChannel.api,
        url: 'https://api.themoviedb.org/3/movie/550?api_key=secret',
        finalUrl: 'https://api.themoviedb.org/3/movie/550?api_key=secret',
        status: 200,
        elapsedMs: 321,
        layer: TmdbProbeLayer.ok,
      );
      expect(TmdbNetProbe.entries, hasLength(1));
      final TmdbProbeEntry e = TmdbNetProbe.entries.single;
      expect(e.status, 200);
      expect(e.elapsedMs, 321);
      expect(e.layer, TmdbProbeLayer.ok);
      expect(e.url, isNot(contains('secret')));
      expect(e.finalUrl, isNot(contains('secret')));
      expect(e.toLine(), contains('"status":200'));
    });

    test('缓冲有上限，超出丢最旧的', () {
      for (int i = 0; i < TmdbNetProbe.maxEntries + 5; i += 1) {
        TmdbNetProbe.record(
          channel: TmdbProbeChannel.api,
          url: 'https://api.themoviedb.org/3/x/$i',
          layer: TmdbProbeLayer.ok,
          status: 200,
        );
      }
      expect(TmdbNetProbe.entries, hasLength(TmdbNetProbe.maxEntries));
      expect(TmdbNetProbe.entries.first.url, endsWith('/x/5'));
    });

    test('同一图片 URL 只探测一次', () {
      const String url = 'https://image.tmdb.org/t/p/w500/a.jpg';
      expect(TmdbNetProbe.shouldProbeImage(url), isTrue);
      expect(TmdbNetProbe.shouldProbeImage(url), isFalse);
      expect(TmdbNetProbe.shouldProbeImage('https://image.tmdb.org/t/p/w92/b.jpg'), isTrue);
    });

    test('错误信息会被截断，不会把整页响应塞进日志', () {
      TmdbNetProbe.record(
        channel: TmdbProbeChannel.image,
        url: 'https://image.tmdb.org/t/p/w500/a.jpg',
        layer: TmdbProbeLayer.tcp,
        error: Exception('x' * 500),
      );
      final TmdbProbeEntry e = TmdbNetProbe.entries.single;
      expect(e.errorText!.length, lessThanOrEqualTo(241));
      expect(e.errorType, contains('Exception'));
      expect(e.status, isNull);
    });
  });

  group('手动探针', () {
    test('固定 URL 是 https 的 TMDB 图片地址，且带 w185 档', () {
      final Uri uri = Uri.parse(TmdbNetProbe.manualImageUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, 'image.tmdb.org');
      expect(uri.path, startsWith('/t/p/w185/'));
      expect(uri.path, endsWith('.jpg'));
    });

    test('诊断开关关闭时手动记录仍然落库（人主动触发）', () {
      TmdbNetProbe.enabled = false;
      TmdbNetProbe.record(
        channel: TmdbProbeChannel.image,
        url: TmdbNetProbe.manualImageUrl,
        layer: TmdbProbeLayer.tcp,
        elapsedMs: 6004,
        force: true,
        label: 'manual',
      );
      final TmdbProbeEntry entry = TmdbNetProbe.entries.single;
      expect(entry.channel, TmdbProbeChannel.image);
      expect(entry.layer, TmdbProbeLayer.tcp);
      expect(entry.elapsedMs, 6004);
      expect(entry.label, 'manual');
    });

    test('没有 force 时关闭状态一条都不记', () {
      TmdbNetProbe.enabled = false;
      TmdbNetProbe.record(
        channel: TmdbProbeChannel.api,
        url: 'https://api.themoviedb.org/3/trending/movie/week',
        layer: TmdbProbeLayer.ok,
        status: 200,
      );
      expect(TmdbNetProbe.entries, isEmpty);
    });

    test('手动探针不占用自动探针的去重名额', () {
      const String url = TmdbNetProbe.manualImageUrl;
      // 手动路径不写 _probedImages，所以自动路径仍可对同一 URL 探测一次。
      expect(TmdbNetProbe.shouldProbeImage(url), isTrue);
      expect(TmdbNetProbe.shouldProbeImage(url), isFalse);
    });
  });
}