import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/metadata/tmdb_net_probe.dart';

/// P6：诊断探针的 HEAD 误报。
///
/// 现场：选了内置反代后，图片链路走 `t.coolmarket.eu.org/t/p/...`，
/// 海报其实正常显示，但诊断日志整排 `status=405 layer=http` —— 因为该反代
/// 禁用了 HEAD。405/501 只说明「探测方法不被允许」，不能据此判断图片失败。
void main() {
  group('tmdbHeadUnsupported', () {
    test('405 / 501 视为 HEAD 不被支持', () {
      expect(tmdbHeadUnsupported(405), isTrue);
      expect(tmdbHeadUnsupported(501), isTrue);
    });

    test('2xx / 3xx / 404 / 403 都不算 HEAD 不支持', () {
      expect(tmdbHeadUnsupported(200), isFalse);
      expect(tmdbHeadUnsupported(204), isFalse);
      expect(tmdbHeadUnsupported(302), isFalse);
      expect(tmdbHeadUnsupported(403), isFalse);
      expect(tmdbHeadUnsupported(404), isFalse);
      expect(tmdbHeadUnsupported(429), isFalse);
      expect(tmdbHeadUnsupported(503), isFalse);
    });
  });
}
