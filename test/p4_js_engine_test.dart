import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_spider_engine.dart';

/// P4 第二块：JS 蜘蛛执行引擎的**可离线验证部分**。
///
/// QuickJS 只在真机/模拟器上有原生库，单测里跑不起来，所以这里锁定的是
/// 引擎生成出来的脚本与参数编码——这部分错了，真机上一定错，而且极难定位。
void main() {
  group('参数编码', () {
    test('标量、null、bool 都按 JS 字面量编码', () {
      expect(
        encodeArgs(<Object?>['abc', 1, true, null]),
        '["abc",1,true,null]',
      );
    });

    test('字符串里的引号与反斜杠被转义', () {
      expect(encodeArgs(<Object?>['a"b\\c']), '["a\\"b\\\\c"]');
    });

    test('Map 与 List 递归编码成对象/数组字面量', () {
      expect(
        encodeArgs(<Object?>[
          <String, Object?>{'year': '2026', 'filter': true},
          <Object?>['x', 2],
        ]),
        '[{"year":"2026","filter":true},["x",2]]',
      );
    });
  });

  group('引导脚本', () {
    test('包进 CJS 包装器并用 __m3Call 暴露导出方法', () {
      final String script = buildBootstrapScript('var rule = 1;');
      expect(script, contains('var module = { exports: {} };'));
      expect(script, contains('(function(module, exports, require) {'));
      expect(script, contains('var rule = 1;'));
      expect(script, contains('function __m3Call(action, args)'));
      expect(script, contains('缺少方法'));
    });

    test('优先取 default 导出，并调用 init(ext)', () {
      final String script = buildBootstrapScript(
        'module.exports.default = { init: function(){} };',
        ext: 'https://x/y.json',
      );
      expect(script, contains('module.exports.default !== undefined'));
      expect(script, contains('"https://x/y.json"'));
      expect(script, contains('__m3Init.call(__m3Rule, __m3Ext)'));
    });

    test('ext 为空时也写成空串字面量，不出现裸 undefined 传参', () {
      final String script = buildBootstrapScript('var a = 1;');
      expect(script, contains('var __m3Ext = "";'));
    });
  });

  group('宿主桩', () {
    test('require 对未接入模块返回可识别的 __error，而不是静默 null', () {
      final String stub = buildHostStubScript();
      expect(stub, contains('__m3HostMissing'));
      expect(stub, contains('宿主模块未接入'));
      expect(stub, contains('function require(name)'));
      expect(stub, contains('function joinUrl('));
    });
  });

  group('生命周期', () {
    test('未加载脚本就调用 → 抛 JsSpiderException', () {
      final JsSpiderEngine engine = JsSpiderEngine(moduleName: 'demo');
      expect(
        () => engine.invoke('home', const <Object?>[]),
        throwsA(isA<JsSpiderException>()),
      );
      expect(engine.isReady, isFalse);
    });
  });
}
