import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/runtime_capability.dart';
import 'package:m3_catvod/config/tvbox_config.dart';

/// B-2：运行时能力矩阵的判定规则。
///
/// 这些用例锁的是「**能不能真的跑起来**」这件事的判定口径，不是 UI：
/// - `csp_*` 站点要依赖宿主 jar，jar 不在就是不可运行；
/// - `js_*` / `.js` 站点走 QuickJS 通道，可运行；
/// - `.py` 站点当前内核没有 Python 运行时，必须明确标成不可运行；
/// - `type=3` 但不是 `csp_` 的按直播流处理，`http` 按 CMS 处理，
///   其余形状不认识（unknown），不允许猜测成「能跑」。
TvBoxSite _site({
  required String key,
  required String api,
  int type = 3,
  String name = 'site',
}) {
  return TvBoxSite(key: key, name: name, type: type, api: api);
}

void main() {
  group('capabilityOf', () {
    test('csp_ 站点：宿主 jar 在 → 可运行', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'a', api: 'csp_DouBan'),
        jarPresent: true,
      );
      expect(cap.runtime, SourceRuntime.javaJar);
      expect(cap.runnable, isTrue);
      expect(cap.reason, isEmpty);
      expect(cap.runtimeLabel, contains('Java'));
    });

    test('csp_ 站点：宿主 jar 缺失 → 不可运行且说明原因', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'a', api: 'csp_DouBan'),
        jarPresent: false,
      );
      expect(cap.runtime, SourceRuntime.javaJar);
      expect(cap.runnable, isFalse);
      expect(cap.reason, 'jar-missing');
    });

    test('js_ 与 .js 站点 → JavaScript 通道可运行', () {
      expect(
        capabilityOf(_site(key: 'a', api: 'js_drpy'), jarPresent: false).runtime,
        SourceRuntime.javascript,
      );
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'b', api: 'https://x/y/drpy2.min.js'),
        jarPresent: false,
      );
      expect(cap.runtime, SourceRuntime.javascript);
      expect(cap.runnable, isTrue);
    });

    test('.js?query 也算 JavaScript', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'c', api: 'https://x/y/drpy3.js?v=2'),
        jarPresent: true,
      );
      expect(cap.runtime, SourceRuntime.javascript);
    });

    test('.py 站点 → 不可运行，原因是没有 Python 运行时', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'd', api: 'https://x/spider.py'),
        jarPresent: true,
      );
      expect(cap.runtime, SourceRuntime.pythonMissing);
      expect(cap.runnable, isFalse);
      expect(cap.reason, 'no-python-runtime');
      expect(cap.runtimeLabel, contains('Python'));
    });

    test('type=3 非 csp 的 api → 直播流', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'e', api: 'http://live.example.com/list.txt'),
        jarPresent: true,
      );
      expect(cap.runtime, SourceRuntime.liveStream);
      expect(cap.runnable, isTrue);
    });

    test('普通 http 站点（type=1）→ CMS/HTTP', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'f', api: 'https://cms.example.com/api.php/provide/vod', type: 1),
        jarPresent: true,
      );
      expect(cap.runtime, SourceRuntime.cmsHttp);
      expect(cap.runnable, isTrue);
    });

    test('形状不认识 → unknown，不冒充可运行', () {
      final RuntimeCapability cap = capabilityOf(
        _site(key: 'g', api: 'weird://shape', type: 7),
        jarPresent: true,
      );
      expect(cap.runtime, SourceRuntime.unknown);
      expect(cap.runnable, isFalse);
      expect(cap.reason, 'unknown-api-shape');
    });
  });

  group('runtimeMatrixOf', () {
    test('混合配置的分档计数与可运行数', () {
      final TvBoxConfig config = TvBoxConfig(
        spider: 'http://host/spider.jar;md5;abc123',
        sites: <TvBoxSite>[
          _site(key: 'a', api: 'csp_One'),
          _site(key: 'b', api: 'csp_Two'),
          _site(key: 'c', api: 'https://x/drpy.js'),
          _site(key: 'd', api: 'https://x/spider.py'),
          _site(key: 'e', api: 'https://cms.example.com/api.php/provide/vod', type: 1),
        ],
      );
      final RuntimeMatrix matrix = runtimeMatrixOf(config);
      expect(matrix.items.length, 5);
      expect(matrix.jarPresent, isTrue);
      expect(matrix.jarUrl, 'http://host/spider.jar');
      expect(matrix.counts[SourceRuntime.javaJar], 2);
      expect(matrix.counts[SourceRuntime.javascript], 1);
      expect(matrix.counts[SourceRuntime.pythonMissing], 1);
      expect(matrix.counts[SourceRuntime.cmsHttp], 1);
      // 2 java + 1 js + 1 cms 可运行；python 不可运行。
      expect(matrix.runnableCount, 4);
      expect(matrix.blockedCount, 1);
      expect(matrix.blockedReasons['no-python-runtime'], 1);
    });

    test('没有 spider 字段时 jarPresent=false，csp 站点全部不可运行', () {
      final TvBoxConfig config = TvBoxConfig(
        sites: <TvBoxSite>[_site(key: 'a', api: 'csp_One')],
      );
      final RuntimeMatrix matrix = runtimeMatrixOf(config);
      expect(matrix.jarPresent, isFalse);
      expect(matrix.jarUrl, isNull);
      expect(matrix.runnableCount, 0);
      expect(matrix.blockedReasons['jar-missing'], 1);
    });

    test('summaryLine 把总数/分档/jar/原因都写出来', () {
      final RuntimeMatrix matrix = runtimeMatrixOf(
        TvBoxConfig(
          spider: 'http://host/spider.jar;md5;abc',
          sites: <TvBoxSite>[
            _site(key: 'a', api: 'csp_One'),
            _site(key: 'b', api: 'https://x/s.py'),
          ],
        ),
      );
      final String line = matrix.summaryLine();
      expect(line, contains('total=2'));
      expect(line, contains('java=1'));
      expect(line, contains('py=1'));
      expect(line, contains('runnable=1'));
      expect(line, contains('blocked=1'));
      expect(line, contains('jar=yes'));
      expect(line, contains('no-python-runtime'));
    });
  });
}
