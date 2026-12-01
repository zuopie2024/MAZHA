import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:m3_catvod/catvod/js/js_script_cache.dart';

/// P4 第三块：JS 蜘蛛脚本的获取 / 缓存 / 校验（移植自 MisaTV `_scriptFor`）。
class _FakeFetcher implements JsScriptFetcher {
  _FakeFetcher(this.body, {this.fail = false});

  String body;
  bool fail;
  int calls = 0;

  @override
  Future<String> get(String url, int timeoutSeconds) async {
    calls++;
    if (fail) {
      throw JsScriptException('boom');
    }
    return body;
  }
}

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('m3js'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  JsScriptCache cacheOf(_FakeFetcher fetcher, {DateTime Function()? clock}) =>
      JsScriptCache(fetcher: fetcher, cacheDir: tmp, clock: clock);

  test('首次下载：回源一次、落盘、内存命中后不再回源', () async {
    final _FakeFetcher fetcher = _FakeFetcher('var rule = { home(){} };');
    final JsScriptCache cache = cacheOf(fetcher);

    final String first = await cache.load('https://x/a.js');
    expect(first, contains('var rule'));
    expect(fetcher.calls, 1);
    expect(tmp.listSync().whereType<File>().length, 1);

    await cache.load('https://x/a.js');
    expect(fetcher.calls, 1, reason: '内存缓存应命中');
  });

  test('磁盘缓存未过期：新实例也直接读盘，不回源', () async {
    final _FakeFetcher fetcher = _FakeFetcher('var rule = 1;');
    await cacheOf(fetcher).load('https://x/b.js');
    expect(fetcher.calls, 1);

    final _FakeFetcher second = _FakeFetcher('var rule = 2;');
    final String text = await cacheOf(second).load('https://x/b.js');
    expect(text, 'var rule = 1;');
    expect(second.calls, 0, reason: '未过期应读盘');
  });

  test('缓存过期：重新回源并覆盖', () async {
    final _FakeFetcher fetcher = _FakeFetcher('var v = 1;');
    await cacheOf(fetcher).load('https://x/c.js');
    // 过期判定走文件 mtime，所以把落盘文件的修改时间拨到 7 小时前。
    final File cached = tmp.listSync().whereType<File>().single;
    cached.setLastModifiedSync(
      DateTime.now().subtract(const Duration(hours: 7)),
    );

    final _FakeFetcher newer = _FakeFetcher('var v = 2;');
    final String text = await cacheOf(newer).load('https://x/c.js');
    expect(newer.calls, 1);
    expect(text, contains('v = 2'));
  });

  test('回源失败：退回旧缓存，不把源炸掉', () async {
    final _FakeFetcher ok = _FakeFetcher('var keep = 1;');
    await cacheOf(ok).load('https://x/d.js');

    final _FakeFetcher broken = _FakeFetcher('', fail: true);
    final String text = await cacheOf(
      broken,
      clock: () => DateTime.now().add(const Duration(days: 1)),
    ).load('https://x/d.js');
    expect(broken.calls, 1);
    expect(text, 'var keep = 1;');
  });

  test('回源失败且没有缓存：抛原始错误', () async {
    final _FakeFetcher broken = _FakeFetcher('', fail: true);
    await expectLater(
      cacheOf(broken).load('https://x/e.js'),
      throwsA(isA<JsScriptException>()),
    );
  });

  test('校验：空白 / QuickJS 字节码 / HTML 页 都给出人话', () {
    expect(
      () => JsScriptCache.validate('   ', 'u'),
      throwsA(isA<JsScriptException>()),
    );
    expect(
      () => JsScriptCache.validate('//bb0102030a', 'u'),
      throwsA(predicate((Object e) => '$e'.contains('字节码'))),
    );
    expect(
      () => JsScriptCache.validate('<!DOCTYPE html><html></html>', 'u'),
      throwsA(predicate((Object e) => '$e'.contains('网页'))),
    );
    expect(
      () => JsScriptCache.validate('Not Found', 'u'),
      throwsA(predicate((Object e) => '$e'.contains('网页'))),
    );
  });

  test('校验：去 BOM 与首尾空白', () {
    expect(JsScriptCache.validate('\uFEFF  var a = 1;  \n', 'u'), 'var a = 1;');
  });

  test('内置脚本 scheme 直接报人话，不走网络', () async {
    final _FakeFetcher fetcher = _FakeFetcher('x');
    await expectLater(
      cacheOf(fetcher).load('assets://hipy.js'),
      throwsA(predicate((Object e) => '$e'.contains('内置脚本'))),
    );
    expect(fetcher.calls, 0);
  });

  test('指纹随内容变化', () {
    expect(
      JsScriptCache.fingerprint('var a = 1;'),
      isNot(JsScriptCache.fingerprint('var a = 2;')),
    );
    expect(
      JsScriptCache.fingerprint('var a = 1;'),
      JsScriptCache.fingerprint('var a = 1;'),
    );
  });
}
