import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/catvod_repository.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// drpy 这类 JS 站源是 `api`（引擎）+ `ext`（规则）成对出现的，而且订阅里
/// 通常写成相对路径（`./libs/js/drpy2.min.js` / `./libs/js/007.js`）。
///
/// 只解析 `api` 会让 `ext` 保留相对路径：内核按 URL 抓规则时必然失败，
/// 表现为「站源加载成功、首页/搜索全空」。这组用例锁住 ext 也要解析，
/// 同时保证内联 JSON 形状的 ext 不被误当成路径处理。
final CatVodRepository repo = CatVodRepository(api: null);

void main() {
  group('resolveSpider', () {
    test('相对 jar 路径按订阅地址解析，并保留 md5 段', () {
      final String? spider = repo.resolveSpider(
        './fty.jar;md5;3d161697458ecbcd2651a749db761ba1',
        'https://cdn.example.com/box/m.json',
      );
      expect(spider, startsWith('https://cdn.example.com/box/fty.jar'));
      expect(spider, contains(';md5;3d161697458ecbcd2651a749db761ba1'));
    });

    test('绝对 jar 地址原样保留', () {
      final String? spider = repo.resolveSpider(
        'http://host/spider.jar;md5;abc',
        'https://cdn.example.com/box/m.json',
      );
      expect(spider, 'http://host/spider.jar;md5;abc');
    });
  });

  group('相对 ext 解析', () {
    // _resolveExt 只在解析配置时生效，这里通过公开的 resolveExt 走同一逻辑。
    test('./ 开头的规则文件按订阅地址解析', () {
      expect(
        repo.resolveExt(
          './libs/js/007.js',
          'https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json',
        ),
        'https://cdn.jsdelivr.net/gh/liu673cn/box@main/libs/js/007.js',
      );
    });

    test('不带 ./ 的规则文件名也解析', () {
      expect(
        repo.resolveExt(
          'libs/js/虎牙直播.js',
          'https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json',
        ),
        startsWith('https://cdn.jsdelivr.net/gh/liu673cn/box@main/libs/js/'),
      );
    });

    test('绝对地址保持原样', () {
      const String ext = 'https://x.example.com/rule.js';
      expect(
        repo.resolveExt(ext, 'https://cdn.example.com/box/m.json'),
        ext,
      );
    });

    test('内联 JSON 形状的 ext 不被改写成路径', () {
      const String ext = '{"site":"https://x"}';
      expect(
        repo.resolveExt(ext, 'https://cdn.example.com/box/m.json'),
        ext,
      );
    });

    test('空 ext 保持为空', () {
      expect(
        repo.resolveExt('', 'https://cdn.example.com/box/m.json'),
        '',
      );
    });
  });
}
