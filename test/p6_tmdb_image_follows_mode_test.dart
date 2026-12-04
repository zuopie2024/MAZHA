import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_endpoint.dart';

/// P6：图片基址「先用户、后连接方式」的推导规则。
///
/// 现场背景：选了「内置反代」的机器，元数据走 `t.coolmarket.eu.org/3`，
/// 但「图片域名」留空 → 以前恒等官方 `image.tmdb.org`，海报直连官方域名。
/// 在官方图片域名不可达的网络里就是「API 通、海报灰」，诊断还看不出问题。
void main() {
  group('tmdbResolveImageBase', () {
    test('用户填了就以用户为准（不被连接方式覆盖）', () {
      expect(
        tmdbResolveImageBase(
          mode: TmdbConnectionMode.builtinProxy,
          customRoot: kTmdbBuiltinProxyRoot,
          configuredImageBase: 'https://cdn.example.com/t/p',
        ),
        'https://cdn.example.com/t/p',
      );
      expect(
        tmdbResolveImageBase(
          mode: TmdbConnectionMode.direct,
          customRoot: '',
          configuredImageBase: 'https://cdn.example.com/tmdb/{size}{path}',
        ),
        'https://cdn.example.com/tmdb/{size}{path}',
      );
    });

    test('留空 + 直连 → 官方图片域名', () {
      expect(
        tmdbResolveImageBase(
          mode: TmdbConnectionMode.direct,
          customRoot: '',
          configuredImageBase: '',
        ),
        kTmdbDirectImageBase,
      );
    });

    // 「内置反代」档在 2026-12 退役（t.coolmarket.eu.org 真机连续 000）：
    // 图片域名留空时这一档跟随官方新域名 images.tmdb.org，不再跟着死主机走。
    test('留空 + 内置反代 → 官方新图片域名', () {
      final String base = tmdbResolveImageBase(
        mode: TmdbConnectionMode.builtinProxy,
        customRoot: kTmdbBuiltinProxyRoot,
        configuredImageBase: '',
      );
      expect(base, kTmdbDirectImageBase);
      expect(base.contains('images.tmdb.org'), isTrue);
    });

    test('留空 + 自定义根域 → 该根域下的 /t/p，且吃掉多余斜杠', () {
      expect(
        tmdbResolveImageBase(
          mode: TmdbConnectionMode.custom,
          customRoot: 'https://mirror.example.com/tmdb//',
          configuredImageBase: '',
        ),
        'https://mirror.example.com/tmdb/t/p',
      );
    });

    test('自定义档没填根域时与 API 一致地落到内置反代', () {
      final String api = tmdbApiBaseFor(TmdbConnectionMode.custom, '');
      final String image = tmdbResolveImageBase(
        mode: TmdbConnectionMode.custom,
        customRoot: '',
        configuredImageBase: '',
      );
      expect(image, '${api.substring(0, api.length - 2)}/t/p');
    });

    test('空白字符串等同于留空', () {
      expect(
        tmdbResolveImageBase(
          mode: TmdbConnectionMode.builtinProxy,
          customRoot: kTmdbBuiltinProxyRoot,
          configuredImageBase: '   ',
        ),
        kTmdbDirectImageBase,
      );
    });
  });
}
