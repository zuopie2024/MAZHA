import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_endpoint.dart';
import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';

/// P6 图片线路：上游 `jo32/tvbox-silicon` PR #268（issue #237）的结论——
/// `image.tmdb.org` 在中国移动等网络里 TLS 被按 SNI 重置，`images.tmdb.org` 不被拦，
/// 两者是同一份 CDN。这里锁住三件事：
/// 1. 首选域名是 `images.tmdb.org`；
/// 2. 失败回退链里包含另一台官方域名（只换 host，不动尺寸与路径）；
/// 3. 自定义代理 / CDN 基址**不**被改写，否则会把用户的代理换成官方域名。
void main() {
  group('官方图片域名', () {
    test('首选是 images.tmdb.org，旧域名只做回退', () {
      expect(kTmdbDirectImageBase, 'https://images.tmdb.org/t/p');
      expect(kTmdbLegacyImageBase, 'https://image.tmdb.org/t/p');
      expect(TmdbImageConfig.fallback.secureBaseUrl,
          'https://images.tmdb.org/t/p/');
      expect(
        resolveTmdbImageBase(configured: '', secureBaseUrl: ''),
        'https://images.tmdb.org/t/p',
      );
    });

    test('换域名只改 host，尺寸档与路径原样保留', () {
      const String url = 'https://images.tmdb.org/t/p/w500/abc.jpg';
      expect(
        tmdbImageAlternateHost(url),
        'https://image.tmdb.org/t/p/w500/abc.jpg',
      );
      expect(
        tmdbImageAlternateHost('https://image.tmdb.org/t/p/original/abc.jpg'),
        'https://images.tmdb.org/t/p/original/abc.jpg',
      );
    });

    test('非官方域名（自定义代理）不换', () {
      expect(
        tmdbImageAlternateHost('https://img.example.com/t/p/w500/abc.jpg'),
        isNull,
      );
      expect(tmdbImageAlternateHost('https://t.coolmarket.eu.org/t/p/w500/a.jpg'),
          isNull);
      expect(tmdbImageAlternateHost(''), isNull);
    });
  });

  group('候选链', () {
    test('官方基址：尺寸档 → original → 另一台域名，且不重复', () {
      const TmdbImageService service = TmdbImageService(
        TmdbImageConfig.fallback,
      );
      final List<String> chain = service.candidates('/abc.jpg', TmdbImageKind.poster);
      expect(chain.first, startsWith('https://images.tmdb.org/t/p/'));
      expect(chain.where((String u) => u.contains('images.tmdb.org')).length, 2);
      expect(chain.where((String u) => u.contains('image.tmdb.org')).length, 2);
      expect(chain.toSet().length, chain.length);
      expect(chain.any((String u) => u.contains('/original/')), isTrue);
    });

    test('自定义基址：只走用户配置，不掺官方域名', () {
      const TmdbImageService service = TmdbImageService(
        TmdbImageConfig.fallback,
        imageBase: 'https://img.example.com/t/p',
      );
      final List<String> chain = service.candidates('/abc.jpg', TmdbImageKind.poster);
      expect(chain, isNotEmpty);
      expect(chain.every((String u) => u.startsWith('https://img.example.com/t/p/')),
          isTrue);
      expect(chain.any((String u) => u.contains('tmdb.org')), isFalse);
    });

    test('空路径没有任何候选', () {
      const TmdbImageService service = TmdbImageService(TmdbImageConfig.fallback);
      expect(service.candidates(null, TmdbImageKind.poster), isEmpty);
      expect(service.candidates('  ', TmdbImageKind.poster), isEmpty);
    });
  });
}
