import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_endpoint.dart';

/// 上游 `TmdbEndpointTest.java` 的断言逐条搬过来，再加归一化边界。
void main() {
  group('TMDB 连接方式（移植自上游 TmdbEndpoint）', () {
    test('直连档始终给官方 API 与图片基址', () {
      expect(
        tmdbApiBaseFor(TmdbConnectionMode.direct, 'https://custom.example/'),
        'https://api.themoviedb.org/3',
      );
      expect(
        tmdbImageBaseFor(TmdbConnectionMode.direct, 'https://custom.example/'),
        // PR #268：直连档的图片基址改成 images.tmdb.org，旧域名只做回退。
        'https://images.tmdb.org/t/p',
      );
    });

    test('内置反代档忽略自定义根域', () {
      expect(
        tmdbApiBaseFor(TmdbConnectionMode.builtinProxy, 'https://custom.example/'),
        'https://t.coolmarket.eu.org/3',
      );
      expect(
        tmdbImageBaseFor(
          TmdbConnectionMode.builtinProxy,
          'https://custom.example/',
        ),
        'https://t.coolmarket.eu.org/t/p',
      );
    });

    test('自定义档用自定义根域拼 /3 与 /t/p', () {
      expect(
        tmdbApiBaseFor(TmdbConnectionMode.custom, 'https://custom.example/'),
        'https://custom.example/3',
      );
      expect(
        tmdbImageBaseFor(TmdbConnectionMode.custom, 'https://custom.example/'),
        'https://custom.example/t/p',
      );
    });

    test('自定义档没填时退回内置反代（对应上游 root.isEmpty 的分支）', () {
      expect(
        tmdbApiBaseFor(TmdbConnectionMode.custom, '   '),
        'https://t.coolmarket.eu.org/3',
      );
      expect(tmdbCustomRootUsable('   '), isFalse);
      expect(tmdbCustomRootUsable('custom.example'), isTrue);
    });

    test('根域归一化：补 scheme、去 /3 与 /t/p 后缀', () {
      expect(
        normalizeTmdbRoot('custom.example'),
        'https://custom.example/',
      );
      expect(
        normalizeTmdbRoot('custom.example/3/'),
        'https://custom.example/',
      );
      expect(
        normalizeTmdbRoot('https://custom.example/t/p'),
        'https://custom.example/',
      );
      expect(
        normalizeTmdbRoot('http://10.0.0.5:8080/tmdb/3'),
        'http://10.0.0.5:8080/tmdb/',
      );
      expect(normalizeTmdbRoot(''), '');
      expect(normalizeTmdbRoot('ftp://custom.example'), '');
      expect(normalizeTmdbRoot('custom.example/api'), 'https://custom.example/api/');
    });

    test('模式名可往返持久化，非法值回落直连', () {
      for (final TmdbConnectionMode mode in TmdbConnectionMode.values) {
        expect(tmdbModeFromName(tmdbModeName(mode)), mode);
      }
      expect(tmdbModeFromName(null), TmdbConnectionMode.direct);
      expect(tmdbModeFromName('nonsense'), TmdbConnectionMode.direct);
    });

    test('生效根域三档都在 https 且只一个尾斜杠', () {
      for (final TmdbConnectionMode mode in TmdbConnectionMode.values) {
        final String root = tmdbEffectiveRoot(mode, 'https://c.example/');
        expect(root.startsWith('https://'), isTrue, reason: '$mode');
        expect(root.endsWith('/'), isTrue, reason: '$mode');
        expect(root.endsWith('//'), isFalse, reason: '$mode');
      }
    });
  });
}
