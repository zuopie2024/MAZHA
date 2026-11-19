import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

void main() {
  group('A5 单文件站源', () {
    test('.js 单文件被识别成内核 JS 源', () {
      const url = 'https://ghproxy.net/https://raw.githubusercontent.com/x/y/main/drpy2.min.js';
      final site = TvBoxSite.singleFile(url);
      expect(site.key, 'file_drpy2_min');
      expect(site.name, 'drpy2.min');
      expect(site.type, 4);
      expect(site.api, url);
      expect(site.isSpiderSite, isTrue);
      expect(TvBoxSite.singleFileRuntimeOf(url), 'js');
    });

    test('.py 单文件认识格式但不承诺运行时', () {
      const url = 'http://example.com/spider/foo_bar.py';
      final site = TvBoxSite.singleFile(url);
      expect(site.key, 'file_foo_bar');
      expect(TvBoxSite.singleFileRuntimeOf(url), 'python-unavailable');
      // 没有 Python 运行时：不能被当成 js 源混进内核 JS 通道
      expect(site.isSpiderSite, isFalse);
    });

    test('未知后缀不当作单文件源可运行', () {
      expect(TvBoxSite.singleFileRuntimeOf('http://example.com/a.jar'), 'unsupported');
    });

    test('单文件源能被内核配置下发（含 api 与 searchable）', () {
      final site = TvBoxSite.singleFile('https://example.com/drpy3.js', name: 'Drpy3');
      final config = TvBoxConfig(sites: [site]);
      final json = kernelConfigJson(config);
      expect(json, contains('"api":"https://example.com/drpy3.js"'));
      expect(json, contains('"key":"file_drpy3"'));
      expect(json, contains('"searchable":1'));
    });
  });
}
