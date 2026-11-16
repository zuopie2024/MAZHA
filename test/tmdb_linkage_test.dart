import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/l10n/app_language.dart';
import 'package:m3_catvod/metadata/tmdb_client.dart';
import 'package:m3_catvod/metadata/tmdb_module.dart';

/// 记录请求 URI 的假适配器：不发真实网络包，但**保留真实 query 参数**。
class _Recorder implements HttpClientAdapter {
  final List<Uri> calls = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options.uri);
    return ResponseBody.fromString(
      '{"page":1,"total_pages":1,"total_results":0,"results":[]}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final List<AppLanguage> langs = <AppLanguage>[
    AppLanguage.zhHans,
    AppLanguage.en,
    AppLanguage.fr,
  ];

  for (final AppLanguage lang in langs) {
    test('${lang.code} 的 TMDB 请求参数联动 language/region/image_language', () async {
      final _Recorder rec = _Recorder();
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://api.themoviedb.org/3'));
      dio.httpClientAdapter = rec;

      final TmdbClient client = TmdbClient(
        apiKey: 'test-key',
        language: lang.tmdbLanguage,
        region: lang.defaultRegion,
        imageLanguage: lang.imageLanguage,
        dio: dio,
      );

      await client.module(TmdbModule.byId('movie_trending')!);

      expect(rec.calls, isNotEmpty, reason: '没有发出任何请求');
      final Uri uri = rec.calls.last;
      expect(uri.queryParameters['language'], lang.tmdbLanguage);
      expect(uri.path, contains('/trending/movie/day'));
      if (uri.queryParameters.containsKey('region')) {
        expect(uri.queryParameters['region'], lang.defaultRegion);
      }
      final String? imgLang = uri.queryParameters['include_image_language'];
      if (imgLang != null) {
        expect(imgLang.split(',').first, lang.imageLanguage);
      }
    });
  }

  test('三种语言的 language 参数互不相同且与映射表一致', () {
    final List<String> values = langs.map((AppLanguage l) => l.tmdbLanguage).toList();
    expect(values.toSet().length, 3);
    expect(values, <String>['zh-CN', 'en-US', 'fr-FR']);
    expect(langs.map((AppLanguage l) => l.defaultRegion).toList(),
        <String>['CN', 'US', 'FR']);
    expect(langs.map((AppLanguage l) => l.imageLanguage).toList(),
        <String>['zh', 'en', 'fr']);
  });
}
