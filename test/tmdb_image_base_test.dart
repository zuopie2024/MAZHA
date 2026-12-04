import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/metadata/tmdb_config.dart';
import 'package:m3_catvod/metadata/tmdb_image_base.dart';
import 'package:m3_catvod/metadata/tmdb_image_service.dart';

void main() {
  group('normalizeTmdbImageBase', () {
    test('去空白并去掉尾部斜杠', () {
      expect(
        normalizeTmdbImageBase('  https://img.example.com/t/p/  '),
        'https://img.example.com/t/p',
      );
    });

    test('空字符串表示回到官方域名', () {
      expect(normalizeTmdbImageBase(''), '');
      expect(normalizeTmdbImageBase('   '), '');
    });

    test('非 http(s) 或含空格视为无效', () {
      expect(normalizeTmdbImageBase('img.example.com'), '');
      expect(normalizeTmdbImageBase('ftp://img.example.com'), '');
      expect(normalizeTmdbImageBase('https://img.example.com/a b'), '');
    });
  });

  group('isCustomTmdbImageBase', () {
    test('合法自定义基址为真', () {
      expect(isCustomTmdbImageBase('https://cdn.example.com/tmdb'), isTrue);
    });

    test('空值为假', () {
      expect(isCustomTmdbImageBase(''), isFalse);
    });
  });

  group('resolveTmdbImageBase', () {
    test('配置优先于接口返回值', () {
      expect(
        resolveTmdbImageBase(
          configured: 'https://cdn.example.com/t/p',
          secureBaseUrl: 'https://image.tmdb.org/t/p/',
        ),
        'https://cdn.example.com/t/p',
      );
    });

    test('未配置时回落到接口返回值并去尾斜杠', () {
      expect(
        resolveTmdbImageBase(
          configured: '',
          secureBaseUrl: 'https://image.tmdb.org/t/p/',
        ),
        'https://image.tmdb.org/t/p',
      );
    });

    test('两边都空时给官方默认（PR #268 之后是 images.tmdb.org）', () {
      expect(
        resolveTmdbImageBase(configured: '', secureBaseUrl: ''),
        'https://images.tmdb.org/t/p',
      );
    });

    test('接口返回值结尾带多个斜杠时全部削掉（不给拼接留双斜杠）', () {
      expect(
        resolveTmdbImageBase(
          configured: '',
          secureBaseUrl: 'https://image.tmdb.org/t/p//',
        ),
        'https://image.tmdb.org/t/p',
      );
      expect(
        resolveTmdbImageBase(
          configured: '',
          secureBaseUrl: 'https://image.tmdb.org/t/p///',
        ),
        'https://image.tmdb.org/t/p',
      );
    });

    test('接口返回值的多余斜杠不会污染最终图片 URL', () {
      const TmdbImageConfig config = TmdbImageConfig.fallback;
      final TmdbImageService service = TmdbImageService(config);
      TmdbImageService.activeImageBase = '';
      final String base = resolveTmdbImageBase(
        configured: '',
        secureBaseUrl: 'https://image.tmdb.org/t/p//',
      );
      final String url = applyTmdbImageBase(
        base: base,
        size: 'w500',
        file: '/abc.jpg',
      );
      expect(url, 'https://image.tmdb.org/t/p/w500/abc.jpg');
      expect(url.contains('//w500'), isFalse);
      expect(service.url('/abc.jpg', TmdbImageKind.poster), isNotNull);
    });
  });

  group('applyTmdbImageBase', () {
    test('前缀型保留尺寸档与原始路径', () {
      expect(
        applyTmdbImageBase(
          base: 'https://cdn.example.com/t/p',
          size: 'w500',
          file: '/abc.jpg',
        ),
        'https://cdn.example.com/t/p/w500/abc.jpg',
      );
    });

    test('模板型替换 {size} 与 {path}', () {
      expect(
        applyTmdbImageBase(
          base: 'https://cdn.example.com/tmdb/{size}{path}',
          size: 'w780',
          file: 'x/y.jpg',
        ),
        'https://cdn.example.com/tmdb/w780/w780/x/y.jpg',
      );
    });

    test('模板型替换 {file}', () {
      expect(
        applyTmdbImageBase(
          base: 'https://cdn.example.com/{size}/{file}',
          size: 'w92',
          file: '/p.png',
        ),
        'https://cdn.example.com/w92/p.png',
      );
    });
  });

  group('withOriginalTmdbSize', () {
    test('w 档换成 original', () {
      expect(
        withOriginalTmdbSize('https://image.tmdb.org/t/p/w500/abc.jpg'),
        'https://image.tmdb.org/t/p/original/abc.jpg',
      );
    });

    test('没有尺寸段时原样返回', () {
      const String url = 'https://cdn.example.com/tmdb/abc.jpg';
      expect(withOriginalTmdbSize(url), url);
    });
  });

  group('TmdbImageService 使用自定义基址', () {
    const TmdbImageConfig config = TmdbImageConfig.fallback;

    test('url() 走自定义基址并保持尺寸档', () {
      final TmdbImageService service = TmdbImageService(
        config,
        imageBase: 'https://cdn.example.com/t/p',
      );
      final String? url = service.url('/poster.jpg', TmdbImageKind.poster);
      expect(url, isNotNull);
      expect(url!.startsWith('https://cdn.example.com/t/p/'), isTrue);
      expect(url.endsWith('/poster.jpg'), isTrue);
    });

    test('candidates 提供「用途档 → original」两级', () {
      final TmdbImageService service = TmdbImageService(
        config,
        imageBase: 'https://cdn.example.com/t/p',
      );
      final List<String> chain = service.candidates(
        '/poster.jpg',
        TmdbImageKind.poster,
      );
      expect(chain.length, 2);
      expect(chain.last, 'https://cdn.example.com/t/p/original/poster.jpg');
    });

    test('空路径不给候选，避免打无效请求', () {
      final TmdbImageService service = TmdbImageService(config);
      expect(service.candidates('', TmdbImageKind.poster), isEmpty);
    });

    test('完整 http 地址原样返回', () {
      final TmdbImageService service = TmdbImageService(
        config,
        imageBase: 'https://cdn.example.com/t/p',
      );
      expect(
        service.url('https://other.example.com/a.jpg', TmdbImageKind.poster),
        'https://other.example.com/a.jpg',
      );
    });

    test('未传基址时使用全局 activeImageBase', () {
      TmdbImageService.activeImageBase = 'https://global.example.com/t/p';
      addTearDown(() => TmdbImageService.activeImageBase = '');
      final TmdbImageService service = TmdbImageService(config);
      expect(
        service.url('/a.jpg', TmdbImageKind.still),
        contains('global.example.com/t/p/'),
      );
    });
  });
}
