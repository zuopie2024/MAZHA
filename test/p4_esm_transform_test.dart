import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/esm_transform.dart';

/// P4 第一块：ESM→CJS 改写（移植自 MisaTV `esm_transform.dart`）。
///
/// 这些用例对着上游注释里承诺的行为写：常见蜘蛛脚本形态要能改写，
/// 无法安全展开的语法必须抛 [EsmTransformException]，CJS 原文不动。
void main() {
  test('export default 改写为 module.exports.default', () {
    final String out = transformToCjs(
      'export default { init(cfg) {}, home() {} };',
      'demo',
    );
    expect(out, contains('module.exports.default = '));
    expect(out, isNot(contains('export default')));
  });

  test('export function / export async function 改成普通声明并在尾部挂 exports', () {
    final String out = transformToCjs(
      'export function home() {}\nexport async function detail(id) {}',
      'demo',
    );
    expect(out, contains('function home()'));
    expect(out, contains('async function detail(id)'));
    expect(out, contains('module.exports["home"] = home;'));
    expect(out, contains('module.exports["detail"] = detail;'));
    expect(out, isNot(contains('export function')));
  });

  test('export const/let/var 同步挂 exports', () {
    final String out = transformToCjs('export const rule = { a: 1 };', 'demo');
    expect(out, contains('const rule = { a: 1 };'));
    expect(out, contains('module.exports["rule"] = rule;'));
  });

  test('默认导入与具名导入都转成 require，并带 default 互操作', () {
    final String out = transformToCjs(
      "import crypto from 'crypto-js';\n"
      "import { md5 as m } from 'utils';\n"
      "const x = 1;",
      'demo',
    );
    expect(out, contains('= require("crypto-js");'));
    expect(out, contains('.default !== undefined ? '));
    expect(out, contains('= require("utils");'));
    expect(out, contains('const m = '));
    expect(out, isNot(contains('import ')));
  });

  test('侧效应导入改成裸 require', () {
    final String out = transformToCjs("import 'polyfill';\nconst y = 2;", 'demo');
    expect(out, contains('require("polyfill");'));
  });

  test('export { A as B } from 会 require 后逐项赋值', () {
    final String out = transformToCjs(
      "export { a as b, c } from 'mod';\nconst z = 1;",
      'demo',
    );
    expect(out, contains('= require("mod");'));
    expect(out, contains('module.exports["b"] = '));
    expect(out, contains('module.exports["c"] = '));
  });

  test('export * from 无法安全展开 → 抛 EsmTransformException', () {
    expect(
      () => transformToCjs("export * from 'huge';", 'demo'),
      throwsA(isA<EsmTransformException>()),
    );
  });

  test('本来就是 CJS 的脚本原样返回（不做任何改写）', () {
    const String cjs =
        'var rule = { home: function(){} };\nmodule.exports = rule;';
    expect(transformToCjs(cjs, 'demo'), cjs);
  });

  test('同时存在 import 与 export default 时按顺序都处理掉', () {
    final String out = transformToCjs(
      "import { get } from 'net';\nexport default { home: get };",
      'demo',
    );
    expect(out, contains('const get = '));
    expect(out, contains('module.exports.default = '));
    expect(out, isNot(contains('export ')));
    expect(out, isNot(contains('import ')));
  });
}
