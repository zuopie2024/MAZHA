import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';

void main() {
  group('TmdbImageConfig.fromImages', () {
    test('解析完整配置', () {
      final TmdbImageConfig config = TmdbImageConfig.fromImages(<String, Object?>{
        'secure_base_url': 'https://image.tmdb.org/t/p/',
        'backdrop_sizes': <String>['w300', 'w780', 'w1280'],
        'poster_sizes': <String>['w92', 'w500'],
        'logo_sizes': <String>['w45', 'w300'],
        'profile_sizes': <String>['w45', 'w185'],
        'still_sizes': <String>['w300'],
      }, changeKeys: <String>['images'], fetchedAt: DateTime.utc(2026, 1, 1));
      expect(config.secureBaseUrl, 'https://image.tmdb.org/t/p/');
      expect(config.posterSizes, contains('w500'));
      expect(config.changeKeys, <String>['images']);
      expect(config.isValid, isTrue);
    });

    test('字段缺失回落默认且补齐结尾斜杠', () {
      final TmdbImageConfig config = TmdbImageConfig.fromImages(<String, Object?>{
        'secure_base_url': 'https://cdn.example.com/p',
      });
      expect(config.secureBaseUrl, 'https://cdn.example.com/p/');
      expect(config.posterSizes, TmdbImageConfig.fallback.posterSizes);
    });
  });

  group('TmdbImageService.pickSize', () {
    const TmdbImageConfig config = TmdbImageConfig(
      secureBaseUrl: 'https://image.tmdb.org/t/p/',
      backdropSizes: <String>['w300', 'w780', 'w1280'],
      posterSizes: <String>['w92', 'w154', 'w342', 'w500'],
      logoSizes: <String>['w45', 'w92'],
      profileSizes: <String>['w45', 'w185'],
      stillSizes: <String>['w92', 'w300'],
    );
    const TmdbImageService service = TmdbImageService(config);

    test('海报挑不小于 500 的最小档', () {
      expect(service.pickSize(TmdbImageKind.poster), 'w500');
    });

    test('对比度：需求超过最大档时取最大档', () {
      expect(service.pickSize(TmdbImageKind.logo), 'w92');
    });

    test('背景挑 w1280', () {
      expect(service.pickSize(TmdbImageKind.backdrop), 'w1280');
    });
  });

  group('TmdbImageService.url', () {
    const TmdbImageConfig config = TmdbImageConfig(
      secureBaseUrl: 'https://image.tmdb.org/t/p/',
      backdropSizes: <String>['w1280'],
      posterSizes: <String>['w500'],
      logoSizes: <String>['w300'],
      profileSizes: <String>['w185'],
      stillSizes: <String>['w300'],
    );
    const TmdbImageService service = TmdbImageService(config);

    test('普通路径拼接', () {
      expect(
        service.url('/abc.jpg', TmdbImageKind.poster),
        'https://image.tmdb.org/t/p/w500/abc.jpg',
      );
    });

    test('空路径返回 null', () {
      expect(service.url('', TmdbImageKind.poster), isNull);
      expect(service.url(null, TmdbImageKind.poster), isNull);
    });

    test('完整 URL 原样返回', () {
      const String url = 'https://cdn.example.com/a.jpg';
      expect(service.url(url, TmdbImageKind.poster), url);
    });

    test('无前导斜杠也能拼对', () {
      expect(
        service.url('abc.jpg', TmdbImageKind.poster),
        'https://image.tmdb.org/t/p/w500/abc.jpg',
      );
    });
  });
}
