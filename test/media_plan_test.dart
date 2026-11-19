// C3 纯逻辑单测：媒体传输计划。
//
// 覆盖：类型判定（mime / 扩展名 / query）、是否走代理的四条界线、
// 有效期、探测结果回填、以及「日志摘要不得泄漏 URL 与请求头」。
import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/catvod/media_plan.dart';

void main() {
  group('detectKind', () {
    test('mime 优先：HLS / DASH / 普通文件', () {
      expect(
        MediaPlanBuilder.detectKind(
          url: 'https://cdn.example.com/x',
          mimeHint: 'application/vnd.apple.mpegurl',
        ),
        MediaKind.hls,
      );
      expect(
        MediaPlanBuilder.detectKind(
          url: 'https://cdn.example.com/x',
          mimeHint: 'application/dash+xml',
        ),
        MediaKind.dash,
      );
      expect(
        MediaPlanBuilder.detectKind(
          url: 'https://cdn.example.com/x',
          mimeHint: 'video/mp4',
        ),
        MediaKind.directFile,
      );
    });

    test('扩展名与 query 兜底', () {
      expect(
        MediaPlanBuilder.detectKind(url: 'https://a.example.com/live.m3u8'),
        MediaKind.hls,
      );
      expect(
        MediaPlanBuilder.detectKind(url: 'https://a.example.com/movie.mkv'),
        MediaKind.directFile,
      );
      expect(
        MediaPlanBuilder.detectKind(
          url: 'https://a.example.com/api/play?id=1&format=M3U8',
        ),
        MediaKind.hls,
      );
      expect(
        MediaPlanBuilder.detectKind(url: 'https://a.example.com/play?id=1'),
        MediaKind.unknown,
      );
    });
  });

  group('build', () {
    test('带请求头 → 必须代理，原因是 needs-headers', () {
      final MediaTransportPlan plan = MediaPlanBuilder.build(
        url: 'https://cdn.example.com/a.mp4',
        headers: const <String, String>{'Referer': 'https://site.example/'},
        refresh: MediaRefreshSource.siteSource,
      );
      expect(plan.needsProxy, isTrue);
      expect(plan.proxyReason, 'needs-headers');
      expect(plan.hasHeaders, isTrue);
    });

    test('HLS → 必须代理（重写分片），原因是 hls-rewrite', () {
      final MediaTransportPlan plan = MediaPlanBuilder.build(
        url: 'https://cdn.example.com/index.m3u8',
        refresh: MediaRefreshSource.siteSource,
      );
      expect(plan.kind, MediaKind.hls);
      expect(plan.needsProxy, isTrue);
      expect(plan.proxyReason, 'hls-rewrite');
    });

    test('干净的 mp4 → 直连，无代理原因', () {
      final MediaTransportPlan plan = MediaPlanBuilder.build(
        url: 'https://cdn.example.com/a.mp4',
        refresh: MediaRefreshSource.siteSource,
      );
      expect(plan.kind, MediaKind.directFile);
      expect(plan.needsProxy, isFalse);
      expect(plan.proxyReason, '');
    });

    test('探测结果回填 supportsRange 与长度', () {
      final MediaTransportPlan plan = MediaPlanBuilder.build(
        url: 'https://cdn.example.com/a.mp4',
        refresh: MediaRefreshSource.panAuthorization,
      ).withProbe(supportsRange: true, contentLength: 1024);
      expect(plan.supportsRange, isTrue);
      expect(plan.contentLength, 1024);
      expect(plan.refresh, MediaRefreshSource.panAuthorization);
    });

    test('换地址时保留其余字段', () {
      final MediaTransportPlan plan = MediaPlanBuilder.build(
        url: 'https://cdn.example.com/a.mp4',
        refresh: MediaRefreshSource.siteSource,
      ).withUrl('http://127.0.0.1:9978/proxy?do=segment&u=x');
      expect(plan.url, startsWith('http://127.0.0.1'));
      expect(plan.kind, MediaKind.directFile);
    });
  });

  group('summary', () {
    test('只给 host 与计数，不含 URL 原文与请求头值', () {
      const String url =
          'https://cdn.example.com/a.mp4?sign=SECRET_SIGNATURE&x=1';
      final MediaTransportPlan plan = MediaPlanBuilder.build(
        url: url,
        headers: const <String, String>{'Cookie': 'UID=SECRET_TOKEN'},
        refresh: MediaRefreshSource.panAuthorization,
        contentLength: 2048,
      );
      final String line = plan.summary();
      expect(line.contains('SECRET_SIGNATURE'), isFalse);
      expect(line.contains('SECRET_TOKEN'), isFalse);
      expect(line.contains('cdn.example.com'), isTrue);
      expect(line.contains('hdr=1'), isTrue);
      expect(line.contains('len=2048'), isTrue);
      expect(line.contains('proxy=on'), isTrue);
      expect(line.contains('why=needs-headers'), isTrue);
    });
  });

  test('expiredAt 只看 expiresAt，过期返回 true', () {
    final DateTime past = DateTime.now().subtract(const Duration(minutes: 1));
    final MediaTransportPlan plan = MediaPlanBuilder.build(
      url: 'https://cdn.example.com/a.mp4',
      refresh: MediaRefreshSource.panAuthorization,
      expiresAt: past,
    );
    expect(plan.expiredAt(DateTime.now()), isTrue);
    final MediaTransportPlan alive = MediaPlanBuilder.build(
      url: 'https://cdn.example.com/a.mp4',
      refresh: MediaRefreshSource.panAuthorization,
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
    expect(alive.expiredAt(DateTime.now()), isFalse);
  });
}
