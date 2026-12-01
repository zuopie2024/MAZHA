# P4 收口第二片：Dart JS 引擎探针（把「JS 源能不能跑」变成可测事实）

## 1. 为什么需要第二支探针

P4c 的原生路由探针已经把内核那一侧问清楚了：真机 51 个站源、`applyConfig="sites":51`、
`probeAll="verified":5`，轨道分布 **KERNEL 0 · LEGACY 40 · DIRECT 11** ——
**没有任何站源被内核执行**。内核要接管 JS 必须宿主另装同签名模块
`com.fongmi.runtime.quickjs`（`SiteCompat.loaderOf` 会硬校验 classloader）。

于是「JS 源到底跑不跑得起来」这个问题，只剩 Dart 侧进程内 QuickJS
（`lib/catvod/js/js_spider_engine.dart` + `js_script_cache.dart`）能回答。
以前它只是「代码在那儿，没人证明它能跑」；这一片把它变成页面上的一个结论。

## 2. 新增 `lib/catvod/js/js_site_probe.dart`

```dart
class JsSiteProbeResult { siteKey, ok, detail, action, scriptBytes, preview; summaryLine }
typedef JsEngineFactory = JsSpiderEngine Function();
const List<String> kJsHomeActions = ['homeContent', 'home', 'homeVod'];

Future<JsSiteProbeResult> probeJsSite({
  required TvBoxSite site,
  required JsScriptCache cache,
  JsEngineFactory? engineFactory,
  List<String> actions = kJsHomeActions,
  int timeoutSeconds = 15,
});

TvBoxSite? firstJsSite(TvBoxConfig config);
```

判定口径（写死在实现里，避免「跑不通也说通」）：

1. `api` 不是 `js:` / `js_` / `.js` 形态 → 直接判「没有可执行脚本地址」，不发请求；
2. 取脚本失败（`JsScriptException`）→ 记「取脚本失败：<原因>」；
3. 脚本加载失败（`JsSpiderException`）→ 记「脚本加载失败：<原因>」；
4. 依次试 `homeContent / home / homeVod`，**只有拿到非空、且不是 `{"__error":…}` 的返回才算成功**；
5. 全部失败时，保留**第一条真原因**（脚本自己报的错 / 抛的异常），
   而不是被后面动作的「返回空」覆盖 —— 这是第一次跑测试时踩到的真 bug
   （`脚本返回 __error 不当成功` 用例实际报 `homeVod 返回空`，改完实现才通过）。

## 3. 接线

`lib/ui/settings/site_runtime_view.dart`：

- 构造新增 `final Future<JsSiteProbeResult?> Function()? jsProbe;`（平台/网络/QuickJS 都不能在
  widget 测试里跑，注入是唯一能验证这条分支的办法）；
- 默认实现 `_nativeJsProbe()`：从订阅里 `firstJsSite(config)` 取第一个 JS 源 →
  `JsScriptCache(fetcher: HttpJsScriptFetcher())`（复用 P4b 的 6h 磁盘缓存）→ `probeJsSite(...)`；
- 内核路由探针拿到结论**之后**再跑 JS 探针（两条结论并排才有意义）；
- 新增 `_JsProbeCard`：成功显示「<站源> 已由 Dart 侧 QuickJS 执行成功：<动作> 返回：<预览>」，
  失败显示「<站源> 在 Dart 侧跑不起来：<原因>」，没有 JS 源时明确写「这份订阅里没有 JS 站源」。

## 4. 测试

`test/p4_js_site_probe_test.dart` **8 passed**：

1. 第一个动作有返回 → 成功，带动作名与预览，且 `ext` 真的传进了 `open`；
2. 第一个动作为空 → 继续试下一个，命中即停（调用序列 `['homeContent','home']`）；
3. 全部为空 → 失败，动作停在最后一个，原因含「返回空」；
4. 脚本返回 `{"__error":…}` → 不当成功；
5. 脚本加载抛错 → 「脚本加载失败」，且不再尝试任何动作；
6. `api` 不是 JS 形态 → 「api 为空」，且**不打开脚本**；
7. `firstJsSite` 跳过 CMS 站，挑出第一个 JS 源；
8. 没有 JS 源 → `null`。

`test/p4_kernel_probe_view_test.dart` 增 3 条（注入 `jsProbe`）：成功文案 / 失败原因透出 / 无 JS 源说明。

`test/p4_site_runtime_view_test.dart` 因新卡片把逐站源列表挤出 800×600 首屏而失败，
**改测试不改实现**：先 `scrollUntilVisible(find.text('Python 站点'), 220, …)` 再断言
（`ListView` 懒构建，不滚就没有那些行）。

## 5. 真机结论（这次是实测，不是推断）

APK **2248** `39,761,086 B` / `SHA256 2A43D55B6C3DF98AD71FAAF15B323FCC66FC0032E5886571DD61B7659650C2D7`，
我的 → 站源运行时诊断：

- 汇总：`共 51 个站源 · 可执行 51 · 不可执行 0`、`jar 47 / JS 4`；
- 原生路由探针：`内核已返回 51 条路由结论：LEGACY 40 · DIRECT 11`，
  回执 `applyConfig={"sites":51,"kernel":0,…}` / `probeAll={"sites":51,"verified":5,"kernel":0,…}`；
- **Dart JS 引擎探针**：

```
虎牙js 在 Dart 侧跑不起来：脚本加载失败：脚本初始化失败：
ReferenceError: 'pdfh' is not defined
  at <anonymous> (<eval>:79)
  at <eval> (<eval>:80)
```

这条错误的含义很明确：**脚本本身取到了、也真的在 QuickJS 里执行了**
（CJS 包装、`require` 桩、`init(ext)` 全都跑过了），卡在 drpy 蜘蛛依赖的宿主函数
`pdfh`（HTML 选择器）没有注入。不是网络问题，不是缓存问题，更不是「配置不对」。

证据：`docs/evidence/upstream_p4/p4_5_js_probe_pdfh_missing_2248.png`。

## 6. 结论与下一步

- **PASS**：JS 源的可执行性现在有页面级结论，且结论来自真实执行（单元测试 8 条 + 真机错误原文）；
- **PASS**：脚本获取/缓存/ESM→CJS 转换/初始化链路在真机上确实走通（否则不会跑到第 79 行）；
- **PARTIAL（P4 仍未完成的部分）**：宿主模块尚未接入 —— drpy 蜘蛛要的
  `pdfh / pd / pdfl`（HTML 解析）、`req`（同步 HTTP）、`crypto-js` 等还在桩里；
  真机上 4 个 JS 源目前全部卡在这一步。
- **下一步（P4 收口第三片）**：按上游 `assets/js_lib/{net,pdfh,utils}.js` 的约定注入宿主模块，
  优先 `pdfh/pd/pdfl`（纯解析、可在 Dart 侧用一个轻量 DOM 选择器实现），再做 `req`；
  每接一个模块就把本探针的结论从「跑不起来」推到「homeContent 有返回」。

## 7. P4 收口第三片：宿主库装载（本页的后续）

上游 `js_bootstrap.dart` 靠 `require('cheerio.min.js')` 走「同步回调宿主」的桥取库，
而 flutter_js 0.8.7 的 `sendMessage` 是**单向**的（`lib/javascript_runtime.dart` 只
`evaluate("DART_TO_QUICKJS_CHANNEL_sendMessage(...)")`，没有返回值），照搬必然拿不到库。

改为「Dart 读源码 → base64 传入 → QuickJS 里按 CJS 执行 → 挂全局名」：

| 环节 | 实现 |
| --- | --- |
| 传源码 | `buildHostModuleScript({source, moduleId, globalName})`，`base64Encode(utf8.encode(source))` + `new Function("module","exports","require",src)` |
| 解码 | `kBase64BootstrapScript` 自实现 base64→UTF-8（QuickJS 没有 `atob`/`decodeURIComponent` 之外的工具，这里用 `decodeURIComponent('%XX')` 还原） |
| ESM | cheerio 在 assets 里是 ESM/UMD 混合体，先过同一套 `transformToCjs`，否则 `SyntaxError: unsupported keyword: export` |
| 取库 | 结果挂 `globalThis.__CHEERIO__ / __CRYPTOJS__`，DSL 里按这两个名字取 |
| DSL | `kHostDslScriptSource` 移植上游 `parseInfo / hikerToJq / selectOne / selectChain / parseDomForUrl / parseDomForArray / parseDomForList` 与 `pdfh / pd / pdfa / pdfla`，并**无条件覆盖**引擎桩里的 `joinUrl`（桩版只做字符串拼接，会把 `/vod/1` 拼成 `<base>/vod/1`） |

与上游的**唯一语义差异**（有意为之）：`pdfla(html, '.list a', 'Text', 'href')` 里的
`href` 是当前元素的属性名，上游把它当 CSS 选择器去找 `<href>` 标签，结果恒为空；
本移植把它识别成「取当前元素属性」。真机上这条链因此能给出非空链接。

`JsSpiderEngine` 相应新增 `_hostLoaded` / `loadHostLibs({bool force})` / `hostReady` /
`evaluateToString(expr)`；`probeJsSite(..., bool loadHostLibs = true)` 在打开站点脚本
**之前**装载宿主库（脚本在 `init` 阶段就会调 `pdfh`），并把 `hostReady` 带进结论。

测试 `test/p4_host_dsl_test.dart` **12 passed**（真实 QuickJS）：`hostReady`、
装载幂等、`pdfh &&Text`、`:eq(1)/:eq(-1)`、`pd` 拼绝对/根/相对 URL、`pdfa.length`、
`pdfla` 标题+链接、`CryptoJS.MD5("abc")=900150983cd24fb0d6963f7d28e17f72`、
`joinUrl` 三态、缺库时抛出 `JsSpiderException` 而不是静默空、base64 不内插源码。
`p4_js_site_probe_test` 的 8 条改为 `loadHostLibs: false`（它们用 `_FakeEngine` 只验编排）。

> Windows 主机上跑这些用例要把 flutter_js 的
> `windows/shared/quickjs_c_bridge.dll` 加进 `PATH`，否则报 `error code: 126`。

真机 APK **2249**（`39,913,916 B` / `SHA256 152B0C8F95D5D9578C99A88DB4886F9011413003DD14405B501DC1A76E90697C`）：

```
Dart JS 引擎探针
虎牙js 已由 Dart 侧 QuickJS 执行成功：home 返回：{"class":[]}
```

即：宿主库在 Android 上装载成功、drpy 脚本初始化通过、`home` 真的被调用并返回了
JSON（`{"class":[]}` 是空分类表，属于脚本自身的数据口径，不是执行失败）。

证据：`docs/evidence/upstream_p4/p4_6_host_libs_js_home_ok_2249.png`。

结论更新：
- **PASS**：宿主库（cheerio + CryptoJS + 海阔 DSL）在真机 QuickJS 里可用，12 条真运行时单测；
- **PASS**：`pdfh` 缺失这条阻塞已消除，探针从「跑不起来」变成「执行成功」；
- **PARTIAL**：`home` 返回空分类（站点自身口径），且 `req/http` 仍未接入 —— 需要网络的
  动作（`homeContent` 拉远程配置、`category` 拉列表）还没验证；
- **NOT TESTED**：带网络的真实取数（`homeVod` / `category` / `detail`）。
