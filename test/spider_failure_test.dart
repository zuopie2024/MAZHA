import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/spider_failure.dart';

/// A2/A4：把笼统的 `IllegalStateException` / `PlatformException` 拆成可解释类别。
/// 真实样本取自设备日志（`docs/evidence/source_p7_spider_failure/`）。
void main() {
  const String classMissing =
      '站点「♻️爱刷┃短视」的 spider 加载失败：Didn\'t find class '
      '"com.github.catvod.spider.csp_SsspGuard" on path: '
      'DexPathList[[zip file "/data/user/0/com.m3catvod/files/catvod/fallback-spider.jar"],'
      'nativeLibraryDirectories=[/system/lib64, /system/lib]]';

  group('分类', () {
    test('Didn\'t find class 归为 class-missing，并抠出类名与 jar', () {
      final SpiderFailure f = SpiderFailure.fromError(
        _FakePlatformError('error', classMissing),
        sourceKey: '爱刷',
        siteName: '♻️爱刷┃短视',
      );
      expect(f.kind, SpiderFailureKind.classMissing);
      expect(f.className, 'com.github.catvod.spider.csp_SsspGuard');
      expect(f.jarPath, contains('fallback-spider.jar'));
      expect(f.needsPackedRuntime, isTrue);
      expect(f.readableReason, contains('加固壳'));
    });

    test('超时优先于下载类关键字', () {
      expect(
        spiderFailureKindOf(
          _FakePlatformError('error', '源站 8 秒没有响应（Connection reset）'),
        ),
        SpiderFailureKind.timeout,
      );
      expect(
        spiderFailureKindOf(Exception('TimeoutException after 0:00:08')),
        SpiderFailureKind.timeout,
      );
    });

    test('md5 / 下载 / 依赖 / 构造 / 初始化 / 文件 / ClassLoader 各自归类', () {
      expect(
        spiderFailureKindOf(Exception('jar md5 mismatch: expected=… actual=…')),
        SpiderFailureKind.md5Mismatch,
      );
      expect(
        spiderFailureKindOf(Exception('java.net.UnknownHostException: oss4liview.moji.com')),
        SpiderFailureKind.downloadFailed,
      );
      expect(
        spiderFailureKindOf(Exception('java.lang.NoClassDefFoundError: com/orhanobut/logger/Logger')),
        SpiderFailureKind.dependencyMissing,
      );
      expect(
        spiderFailureKindOf(Exception('java.lang.InstantiationException: csp_X')),
        SpiderFailureKind.constructorFailed,
      );
      expect(
        spiderFailureKindOf(Exception('java.lang.ExceptionInInitializerError')),
        SpiderFailureKind.initializeFailed,
      );
      expect(
        spiderFailureKindOf(Exception('java.util.zip.ZipException: invalid entry')),
        SpiderFailureKind.fileInvalid,
      );
      expect(
        spiderFailureKindOf(Exception('DexClassLoader 初始化失败: Unsupported class file')),
        SpiderFailureKind.classloaderFailed,
      );
    });

    test('普通执行期异常落到 runtime-failed，null 落到 unknown', () {
      expect(
        spiderFailureKindOf(
          _FakePlatformError('java.lang.ArrayIndexOutOfBoundsException', 'length=1; index=1'),
        ),
        SpiderFailureKind.runtimeFailed,
      );
      expect(spiderFailureKindOf(null), SpiderFailureKind.unknown);
    });
  });

  test('A4：同根因才归一组，不拿一个样本代表全部', () {
    SpiderFailure f(String key, String cls) => SpiderFailure.fromError(
      _FakePlatformError('error', classMissing.replaceAll('csp_SsspGuard', cls)),
      sourceKey: key,
    );
    final groups = groupSpiderFailures(<SpiderFailure>[
      f('爱刷', 'csp_SsspGuard'),
      f('王子', 'csp_AppGet'),
      f('咖啡体育', 'csp_SportsKafei'),
      // 同一类名 + 同一 jar + 同一异常类型 → 才合并
      f('爱刷2', 'csp_SsspGuard'),
    ]);
    expect(groups.length, 3);
    expect(groups.first.count, 2);
    expect(groups.first.sourceKeys, containsAll(<String>['爱刷', '爱刷2']));
    expect(groups.first.toJson()['kind'], 'spider-class-missing');
    expect(
      groups.every((g) => g.kind == SpiderFailureKind.classMissing),
      isTrue,
    );
  });

  test('诊断记录不含路径以外的猜测字段，且 toJson 稳定', () {
    final SpiderFailure f = SpiderFailure.fromError(
      _FakePlatformError('error', classMissing),
      sourceKey: '种子',
      siteName: '种子 • 4K',
    );
    final json = f.toJson();
    expect(json['kind'], 'spider-class-missing');
    expect(json['source_key'], '种子');
    expect(json['packed_runtime'], isTrue);
    expect(json['reason'], isNotEmpty);
  });
}

/// 模拟平台通道异常：只带 code/message，不依赖 Flutter binding。
class _FakePlatformError implements Exception {
  _FakePlatformError(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'PlatformException($code, $message)';
}
