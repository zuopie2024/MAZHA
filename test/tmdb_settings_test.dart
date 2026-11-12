import 'package:flutter_test/flutter_test.dart';

import 'package:m3_catvod/metadata/tmdb_diag.dart';
import 'package:m3_catvod/metadata/tmdb_settings.dart';

void main() {
  group('TmdbSettings.sanitize', () {
    test('去掉「API 读访问令牌」前缀并抽出 JWT', () {
      final String token =
          'eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI2OWY2In0.signature_part_123456';
      expect(
        TmdbSettings.sanitize('API读访问令牌$token'),
        token,
      );
    });

    test('去掉 Bearer 前缀与引号', () {
      final String token =
          'eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiIxMjM0In0.sig_abcdefghijklmnop';
      expect(
        TmdbSettings.sanitize('"Bearer $token"'),
        token,
      );
    });

    test('从混排文字里抽出 32 位 v3 key', () {
      const String key = '0123456789abcdef0123456789abcdef';
      expect(
        TmdbSettings.sanitize('API Key: $key (v3)'),
        key,
      );
    });

    test('纯空白返回空串', () {
      expect(TmdbSettings.sanitize('   \n '), '');
    });
  });

  group('TmdbSettings.normalizeBaseUrl', () {
    test('空值回默认', () {
      expect(TmdbSettings.normalizeBaseUrl(''), TmdbSettings.kDefaultBaseUrl);
    });

    test('补协议与 /3', () {
      expect(
        TmdbSettings.normalizeBaseUrl('tmdb.example.com'),
        'https://tmdb.example.com/3',
      );
    });

    test('去尾部斜杠', () {
      expect(
        TmdbSettings.normalizeBaseUrl('http://127.0.0.1:8099/3/'),
        'http://127.0.0.1:8099/3',
      );
    });
  });

  group('TmdbCredentials', () {
    test('token 优先展示且掩码不泄露完整凭据', () {
      const TmdbCredentials credentials = TmdbCredentials(
        apiKey: '0123456789abcdef0123456789abcdef',
        readToken: 'eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiIxIn0.sig_abcdefghijkl',
      );
      expect(credentials.isNotEmpty, isTrue);
      expect(credentials.masked.startsWith('Token '), isTrue);
      expect(credentials.masked.length, lessThan(20));
      expect(credentials.masked.contains('eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiIxIn0'), isFalse);
    });
  });

  group('tmdbRedact', () {
    test('抹掉 token 与 32 位 key', () {
      final String text = tmdbRedact(
        'failed eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiIxIn0.abcdefghij key=0123456789abcdef0123456789abcdef',
      );
      expect(text.contains('eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiIxIn0'), isFalse);
      expect(text.contains('0123456789abcdef0123456789abcdef'), isFalse);
    });
  });
}
