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
