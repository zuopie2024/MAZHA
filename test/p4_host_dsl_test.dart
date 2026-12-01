import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_host_libs.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';

/// P9k：宿主库（cheerio + CryptoJS + 海阔规则 DSL）在进程内 QuickJS 里是否真的可用。
///
/// 这些断言跑在**真实 QuickJS** 上（不 mock 引擎），因为它们要证明的正是
/// 「上游 `js_bootstrap.dart` 的 pdfh 语义在我们这套运行时里成立」。
///
/// 注意：Windows 主机上跑这些用例需要把 flutter_js 的
/// `windows/shared/quickjs_c_bridge.dll` 加进 PATH，否则会报 `error code: 126`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String kSample =
      '<div class="box"><a class="item" href="/vod/1">第一集</a>'
      '<a class="item" href="/vod/2">第二集</a>'
      '<a class="item" href="/vod/3">第三集</a></div>';

  late JsSpiderEngine engine;

  setUp(() {
    engine = JsSpiderEngine();
  });

  tearDown(() {
    engine.dispose();
  });

  test('装载后 hostReady 为 true，且 cheerio / CryptoJS 都挂在全局', () async {
    expect(engine.hostReady, isFalse);
    await engine.loadHostLibs();
    expect(engine.hostReady, isTrue);
    expect(engine.evaluateToString('typeof __CHEERIO__.load'), 'function');
    expect(engine.evaluateToString('typeof __CRYPTOJS__.MD5'), 'function');
  });

  test('重复装载是幂等的（force 才会再装一次）', () async {
    await engine.loadHostLibs();
    await engine.loadHostLibs();
    expect(engine.hostReady, isTrue);
    expect(engine.evaluateToString('typeof pdfh'), 'function');
  });

  test('pdfh 取文本（海阔规则：&&Text 才是文本，裸规则返回 outerHTML）', () async {
    await engine.loadHostLibs();
    final String html = _jsString(kSample);
    expect(engine.evaluateToString('pdfh($html, ".box a.item&&Text")'), '第一集');
    // 与上游 HtmlParser 一致：不写 && 选项时返回元素 HTML 本身。
    expect(
      engine.evaluateToString('pdfh($html, ".box a.item")'),
      contains('href='),
    );
  });

  test('pdfh 支持 :eq 选第 N 个', () async {
    await engine.loadHostLibs();
    final String html = _jsString(kSample);
    expect(
      engine.evaluateToString('pdfh($html, ".box a.item:eq(1)&&Text")'),
      '第二集',
    );
    expect(
      engine.evaluateToString('pdfh($html, ".box a.item:eq(-1)&&Text")'),
      '第三集',
    );
  });

  test('pd 取属性并按站点基址拼接 url', () async {
    await engine.loadHostLibs();
    final String html = _jsString(kSample);
    expect(
      engine.evaluateToString(
        'pd($html, ".box a.item:eq(0)&&href", "https://demo.test/list")',
      ),
      'https://demo.test/vod/1',
    );
  });

  test('pdfa 遍历返回数组', () async {
    await engine.loadHostLibs();
    final String html = _jsString(kSample);
    expect(
      engine.evaluateToString('pdfa($html, ".box a.item").length'),
      anyOf('3', '"3"'),
    );
  });

  test('pdfla 拼出「标题 + 链接」列表', () async {
    await engine.loadHostLibs();
    final String html = _jsString(kSample);
    final String raw = engine.evaluateToString(
      'JSON.stringify(pdfla($html, ".box a.item", "Text", "href", '
      '"https://demo.test/list"))',
    );
    expect(raw, contains('第一集'));
    expect(raw, contains('https://demo.test/vod/2'));
  });

  test('CryptoJS 可用：MD5 结果与已知值一致', () async {
    await engine.loadHostLibs();
    expect(
      engine.evaluateToString('__CRYPTOJS__.MD5("abc").toString()'),
      '900150983cd24fb0d6963f7d28e17f72',
    );
  });

  test('joinUrl 处理绝对地址、根路径与相对路径', () async {
    await engine.loadHostLibs();
    expect(
      engine.evaluateToString('joinUrl("https://a.test/x/y", "/z")'),
      'https://a.test/z',
    );
    expect(
      engine.evaluateToString('joinUrl("https://a.test/x/y", "z")'),
      'https://a.test/x/z',
    );
    expect(
      engine.evaluateToString('joinUrl("https://a.test/x/y", "https://b/c")'),
      'https://b/c',
    );
  });

  test('缺库时 DSL 抛明确错误，而不是静默返回空', () {
    // 不装载宿主库：pdfh 此时在全局上是 undefined。
    expect(engine.evaluateToString('typeof pdfh'), 'undefined');
    expect(
      () => engine.evaluateToString('pdfh("<div></div>", "div")'),
      throwsA(isA<JsSpiderException>()),
    );
  });

  test('buildHostModuleScript 把源码用 base64 传进去（不直接内插）', () {
    final String script = buildHostModuleScript(
      source: 'module.exports = { hi: 1 };',
      moduleId: '__X__',
      globalName: '__XG__',
    );
    expect(script, contains('__m3Decode'));
    expect(script, isNot(contains('module.exports = { hi: 1 };')));
  });

  test('kBase64BootstrapScript 自带解码器（QuickJS 没有 atob）', () {
    expect(kBase64BootstrapScript, contains('__m3Decode'));
    expect(kBase64BootstrapScript, contains('decodeURIComponent'));
  });
}

/// 把一个 Dart 字符串变成 JS 字面量（含换行与引号都不破坏语法）。
String _jsString(String raw) {
  final String escaped = raw
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');
  return '"$escaped"';
}
