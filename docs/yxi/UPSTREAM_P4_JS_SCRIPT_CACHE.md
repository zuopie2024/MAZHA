# P4 第二块：JS 蜘蛛脚本的获取与 6 小时磁盘缓存（移植自 MisaTV）

- 上游：`yagami-hue/MisaTV`（GPL-3.0），文件 `lib/services/js_spider/js_spider.dart`
- 上游实现位置：`_scriptFor(SourceBean site)`（约 324–410 行）、`_validateScript`、`_scriptCacheFile`、`_httpGet`
- 移植方式：**轻量适配**（逻辑逐段对齐，取字节抽成可注入接口以便测试）

## 1. 为什么这块必须先做

MAZHA 的 `lib/config/tvbox_config.dart` 早已把 TVBox 站点建好模（`TvBoxSite.type` 0=xml / 1=json / 3=`csp_` / 4=js，`api`/`ext`/`spider` 全部解析），原生内核 `android/adapter/.../SiteCompat.kt` 也已按 `csp_` / `.js` / `node:` / `.py` 分类。真正缺的是**运行时与脚本来源**。

而脚本来源这一层有四个必须处理好的现实问题，全部来自上游踩过的坑：

| 现象 | 原因 | 上游处置 | 本移植 |
| --- | --- | --- | --- |
| 每次启动都要重下所有 `.js` | 无缓存 | 6 小时落盘缓存 | 同 |
| 断网后源整块不可用 | 回源失败直接抛 | 退回旧缓存 | 同 |
| 报「语法错误」但脚本看着正常 | 源站 200 返回 HTML 错误页 | 拦截 `<` 开头与 `not found` | 同 |
| `assets://` / `clan://` 源 8ms 就失败 | Dart `HttpClient` 不认这些 scheme（`Unsupported scheme 'assets'`） | 走 `rootBundle`，缺脚本给人话 | 同（本应用不分发第三方脚本，直接给人话） |
| `//bb` 开头的脚本跑不了 | 那是 QuickJS 字节码 | 明确告知 | 同 |

## 2. 落地代码

`lib/catvod/js/js_script_cache.dart`

```dart
class JsScriptCache {
  JsScriptCache({
    required JsScriptFetcher fetcher,
    Directory? cacheDir,
    DateTime Function()? clock,
    this.ttl = const Duration(hours: 6),
  });

  Future<String> load(String api, {int timeoutSeconds = 15}); // 内存 → 未过期磁盘 → 回源 → 回退旧缓存
  static String validate(String raw, String api);             // BOM/空/字节码/HTML 四类校验
  static String fingerprint(String text);                     // md5，用于判断脚本是否换过
}

abstract class JsScriptFetcher { Future<String> get(String url, int timeoutSeconds); }
class HttpJsScriptFetcher implements JsScriptFetcher { ... }   // UA okhttp/3.15
class JsScriptException implements Exception { ... }
```

`lib/catvod/js/js_spider_engine.dart` 增一个入口，把「取脚本」与「执行脚本」串起来：

```dart
Future<void> open(JsScriptCache cache, String api, {String? ext, int timeoutSeconds = 15}) async {
  final String source = await cache.load(api, timeoutSeconds: timeoutSeconds);
  load(source, ext: ext);
}
```

## 3. 与原生内核的关系（如实说明）

MAZHA 的原生内核 `QuickJsProbe.kt` 走 FongMi 5.8.7 的 `RuntimeModule.QUICKJS`，该链路**硬校验** `implementation.getClassLoader() != loader`，也就是要求宿主侧另装同签名的外部模块 APK `com.fongmi.runtime.quickjs`。没装这个包时原生 JS 源跑不起来——这是上游机制的硬约束，不是 MAZHA 的缺陷。

因此本层的定位是：**原生模块缺失时的进程内兜底路径**。它已经能完成「取脚本 → ESM 转 CJS（上一块 `esm_transform.dart`）→ QuickJS 执行 → 调 action」的前三步半；剩下的一步是 `req()` 这类**同步**宿主函数（网络），需要 Dart→QuickJS 的同步回调（上游是自研 `QuickJsRuntime2` FFI），目前尚未接入，`require('net')` 命中显式桩并返回可识别错误。

## 4. 测试

`test/p4_js_script_cache_test.dart` **9 条全过**：

1. 首次下载：回源一次、落盘、内存命中后不再回源
2. 磁盘缓存未过期：新实例直接读盘，不回源
3. 缓存过期（文件 mtime 拨到 7 小时前）：重新回源并覆盖
4. 回源失败：退回旧缓存，不把源炸掉
5. 回源失败且没有缓存：抛原始错误
6. 校验：空白 / `//bb` 字节码 / HTML 页 / `Not Found` 四类都给人话
7. 校验：去 BOM 与首尾空白
8. 内置脚本 scheme（`assets://`）直接报人话，不走网络
9. 指纹随内容变化

引擎测试 `test/p4_js_engine_test.dart` 8 条仍全过；两套合计 **17 passed**。

## 5. 产物

- `flutter analyze lib --no-pub`：**0 error**（294 issues 均为 warning/info）
- APK **2198**：`39,170,742 B` / `SHA-256 B4DFF8049C1372C391048C8BA2C179CB158987D3C8D415A21507D7B4B468FC46`，装机 Success，启动首页正常（`docs/evidence/upstream_p4/p4_2_home_after_script_cache_2198.png`）
- 未完成项：`req()` 同步网络桥接（NOT TESTED，需 FFI 回调）、真实 JS 源端到端取数（BLOCKED，需外置 runtime APK 或完成桥接）
