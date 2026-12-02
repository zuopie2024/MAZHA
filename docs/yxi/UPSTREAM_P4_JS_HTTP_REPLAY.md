# P4 收口第四片：`req()` 网络重放（Dart 补取 → 回灌 → 重放）

## 1. 问题

进程内 QuickJS 没有同步网络能力：

- `flutter_js-0.8.7/lib/flutter_js.dart:62` 只有 `MethodChannel('io.abner.flutter_js')`，`evaluate` 走 `invokeMethod("evaluate")`，是异步的；
- `evaluateAsync` 直接 `throw UnimplementedError()`；
- 蜘蛛脚本里的 `req(url)` 却是同步语义（drpy / 海阔规则全按同步写）。

上游 MisaTV 的做法是另装同签名原生模块 `com.fongmi.runtime.quickjs`，由它在 QuickJS 里注册同步 HTTP 宿主函数。MAZHA 没有这个模块，所以换一条路：**先把缺口记下来，回到 Dart 侧真发请求，再把响应回灌进脚本，重放一遍**。

## 2. 机制

JS 侧（`kHostStubScript` 追加）：

```js
var __m3HttpCache = {};
var __m3HttpMissing = [];
function __m3HttpKey(method, url, body) { ... }   // "GET url" / "POST url #body"
function __m3HttpSeed(key, body) { __m3HttpCache[key] = body; }
function __m3HttpTakeMissing() { var out = __m3HttpMissing; __m3HttpMissing = []; return out; }
function req(url, options, postType) {
  var key = __m3HttpKey(...);
  var hit = __m3HttpCache[key];
  if (typeof hit === 'string') { return hit; }
  __m3HttpMissing.push(key);
  throw new Error('__M3_HTTP_MISSING__ ' + key);
}
```

Dart 侧（`lib/catvod/js/js_spider_engine.dart`）：

- `void seedHttp(String key, String body)` — 把取回的正文塞回 JS 缓存；
- `Future<String> invokeWithHttp(String action, List<Object?> args, {required JsHttpFetcher fetcher, int maxRounds = 6})`
  1. 调 `invoke`；
  2. 结果里含 `__M3_HTTP_MISSING__`（或抛出的 `JsSpiderException` 消息含该标记）→ 从 JS 取缺口列表；
  3. 逐个 `fetcher(request)` → `seedHttp` → 重放；
  4. 轮次用尽抛 `网络重放 N 轮仍未拿到 …`；缺口解析失败抛 `请求缺口无法解析：…`。

配套两个修正：

1. **`invoke` 的返回不再被二次转义**：改成 `JSON.stringify({v: __m3Call(...)})` 再 `jsonDecode` 取 `v`。旧实现只剥最外层引号，蜘蛛返回 `{"raw":"[\"a\"]"}` 会变成非法 JSON。
2. 新增 `class JsHttpRequest { key, method, url, body; factory JsHttpRequest.fromKey(...); bool get isPost }` 与 `typedef JsHttpFetcher = Future<String> Function(JsHttpRequest request)`。

生产取回器 `dioJsHttpFetch`（`lib/catvod/js/js_site_probe.dart` 尾部）：Dio `connect 12s / receive 18s / send 12s`、`followRedirects`、`maxRedirects 4`、`ResponseType.bytes`、`validateStatus: (_) => true`；POST 时 `data: request.body`；`utf8.decode(bytes, allowMalformed: true)`。

## 3. 接线

- `probeJsSite(..., JsHttpFetcher? httpFetcher)`：内部计数 `fetches`，每次补取 +1，结论用 `JsSiteProbeResult.httpFetches` 带出。
- 首页可能只是静态分类表（不碰网络）。这时探针再打一次 `searchContent`（`_probeSearchStage`）：搜索必然过 `req()`，能把重放这条路真跑一遍；跑不通就返回 null，首页结论照旧。
- `jsSites(config, {limit = 8})` + `probeJsSites(...)` + `class JsProbeBatch { total, okCount, fetchTotal, best }`：诊断页改为**逐个 JS 站源**跑，`best` 优先「跑通且取过网络」，其次「跑通」，最后「第一条失败」。
- 诊断页卡片（`_JsProbeCard`）：成功时若 `httpFetches > 0` 追加「（Dart 侧补取并重放 N 次）」；每个站源另落一行日志 `JS_PROBE site=… ok=… fetches=… action=… detail=…`。

## 4. 测试

`test/p4_js_http_replay_test.dart`（真实 QuickJS + 临时目录脚本缓存，**6 passed**）：

1. 缺响应 → 取回 → 重放拿到真实结果（`home['raw'] == '["a","b"]'`、`home['len'] == 9`）；
2. POST + body 原样带出（`/detail/42`、`body=id=42`）；
3. 同一执行里重复 URL 只请求一次（`calls.length == 1`）；
4. fetcher 抛 `SocketException` 如实冒泡；
5. 每轮换新 URL 时 `maxRounds: 3` 抛「网络重放 3 轮」且 `calls.length == 3`；
6. `seedHttp` 预置后不再取回。

`test/p4_js_site_probe_test.dart` 的「第一个动作为空会继续试下一个，命中即停」按新行为更新期望动作序列为 `['homeContent', 'home', 'searchContent']`（第二段是刻意加的联网验证，结论仍算首页那条）。

## 5. 真机

APK **2257** `39,962,136 B` / `SHA256 455C9E7F710E07D2350FBD55625CEB9EFEFE268A9694F47BF6B547EE317662D3`（2254→2255→2256→2257 为接线与站源遍历的连续迭代）。

诊断页四个 JS 站源的日志（`docs/evidence/upstream_p4/p4_8_js_probe_log_2257.txt`）：

```
JS_PROBE site=虎牙js        ok=true  fetches=0 action=home     detail=home 有返回
JS_PROBE site=斗鱼js        ok=true  fetches=0 action=home     detail=home 有返回
JS_PROBE site=dr_兔小贝      ok=true  fetches=0 action=home     detail=home 有返回
JS_PROBE site=file_axios_min ok=false fetches=0 action=homeVod  detail=homeContent 报错：{"__error":"缺少方法：homeContent"}
```

页面卡片（`docs/evidence/upstream_p4/p4_7_js_probe_after_http_replay_2257.png`）与上一片一致：`虎牙js 已由 Dart 侧 QuickJS 执行成功：home 返回：{"class":[]}`，没有「补取 N 次」后缀 —— 符合日志，这几个站源的首页/搜索这段路没有真的发过网络请求。

## 6. 结论

| 项 | 结论 |
| --- | --- |
| `req()` 缺口记录 → Dart 取回 → 回灌 → 重放 | PASS（真实 QuickJS 6 条用例，含 POST body、去重、轮次上限、异常透传） |
| `invoke` 返回不再二次转义 | PASS（`{v: …}` 包一层） |
| 探针把补取次数带进结论与页面 | PASS（`httpFetches` + 卡片后缀 + `JS_PROBE` 日志） |
| 真机上「确实发生过补取」的证据 | **PARTIAL** —— 本机订阅的 4 个 JS 站源在首页与搜索阶段都不发网络（`fetches=0`），重放分支今天没机会在真机跑 |
| 用重放结果驱动真实内容列表（分类/详情/播放） | NOT TESTED —— 收藏库、搜索、详情仍走 Dart/原生内核链路，重放目前只服务探针 |

下一步（若继续 P4）：把这套 `invokeWithHttp` 接到真实的「JS 站源搜索/分类」入口上，那时 `fetches` 会真的非零，也才有条件验证「重放拿到的数据能变成列表」。

## 7. 第二段：`http()/request()` 别名与 JS 站点客户端

上游 `C:\pt\up\MisaTV\lib\services\js_spider\js_bootstrap.dart:113` 只定义 `req(url, options)` 返回正文串，`:125` 的 `http(url, options)` 返回**响应对象**（`{content, headers, …}`）；海阔系的蜘蛛脚本两种写法都有。MAZHA 原先只有 `req`，脚本里写 `http(...)` 的站源会直接 `ReferenceError`，这也解释了为什么真机上四个 JS 源的 `searchContent` 阶段 `fetches=0`（搜索一进去就抛错，被吞掉）。

宿主桩补上（`lib/catvod/js/js_spider_engine.dart`）：

```js
function __m3HttpResponse(url, options) {
  var body = req(url, options);
  return { content: body, body: body, code: 200, status: 200, ok: true, headers: {} };
}
function http(url, options) { return __m3HttpResponse(url, options); }
function request(url, options) { return __m3HttpResponse(url, options); }
function fetch(url, options) { return __m3HttpResponse(url, options); }
```

新增 `lib/catvod/js/js_site_client.dart`：把「能跑」推进到「能拿数据」。

- `static Future<JsSiteClient> open({required TvBoxSite site, required JsScriptCache cache, JsHttpFetcher? httpFetcher, JsEngineFactory? engineFactory, int timeoutSeconds = 15, bool loadHostLibs = true})`：装宿主库 → 取脚本 → `init(ext)`；
- `Future<List<Vod>> search(String keyword)` → `searchContent`；
- `Future<List<Vod>> category(String tid, {int page = 1})` → `categoryContent`（参数 `[tid, page, false, {}]`）；
- `int fetches`：本次会话由 Dart 侧补取的真实网络次数；
- `List<Vod> parseVodList(String raw)`：认 `{"list":[…]}` / `{"data":{"list":[…]}}` / 裸数组三种形状，`vod_id|id`、`vod_name|name|title`、`vod_pic|pic|img`；缺 id/name 的条目**丢掉**，不补默认内容。

`test/p4_js_site_client_test.dart` **4 passed**（真实 QuickJS）：
1. 搜索整链：脚本 `req()` → Dart 补取 → 重放 → 解析成 2 条真实 `Vod`（含 cover），`fetches == 1`，URL 带 URL 编码后的关键词；
2. 分类：`categoryContent` 收到 `tid`/`page` 且 URL 是 `/api/list?tid=movie&page=3`；
3. 空词不发请求、不编数据；
4. 解析口径：非 JSON / `{"error":…}` / 缺 id 一律空表，`{data:{list}}` 与裸数组能解。

`test/p4_js_http_replay_test.dart` 扩到 **8 passed**，新增两条：`http()` 走同一条重放且返回对象带 `content`/`status`；`request()` 是它的别名。

真机复验（APK **2258** `39,963,156 B` / `SHA256 7243093A324D0FEF5D9C1A78C450A96560FA15D0F9D22BC717F6B5B1A9A15FD9`）：四个 JS 源仍是 `fetches=0 action=home`。说明这几个站源的首页与搜索在这份订阅里确实不碰网络（或搜索方法名不同），**重放分支的真机证据仍为 PARTIAL**；但 `JsSiteClient` 已把「重放拿到数据 → 变成 Vod 列表」这条链在真实 QuickJS 上跑通，接进仓储层后即可直接给搜索供数。

## 8. JS 站源接进仓储层（APK 2259）

问题：`JsSiteClient` 有了、`http()/request()` 别名也有了，但**没有任何调用点** —— `CatVodRepository.search()` 一律 `_api.search()` 走原生内核，而内核对 JS 站源的结论是 `KERNEL 0/51`（必须装 `com.fongmi.runtime.quickjs`）。也就是说 Dart 侧这套能力在 App 里等于不存在。

接法（`lib/catvod/catvod_repository.dart`）：

- `search()` 的 `_dispatch` 闭包开头先问一句「这个 siteKey 是不是 JS 站源」：`final TvBoxSite? jsSite = _jsSiteOrNull(siteKey); if (jsSite != null) { return _searchWithJsSite(jsSite, keyword); }`，否才落到原来的内核调用。**原生 CMS/JAR 源的行为完全不变**。
- `_jsSiteOrNull` 用 `_sites[siteKey]` + `isJsSiteApi(site.api)` 判定，判定口径与探针页同一套（`js:` / `js_` / `.js` 四种形态），不存在「两处认法不一致」。
- `_searchWithJsSite`：按 siteKey 缓存 `JsSiteClient`（`_jsClients`），共用一份 `JsScriptCache(fetcher: HttpJsScriptFetcher())`；每次搜索记 `SOURCE_03_C js.search site=… kw.len=… hits=… fetches=…`，异常记 `failed=…` 后 `rethrow`（不静默吞成空列表）。
- `_doClose()`（关会话）里调 `_disposeJsClients()` 释放 QuickJS 运行时，避免关会话后还挂着引擎。

真机（APK **2259**，`39,977,356 B`，`SHA256 540F8F212A8FED627612795434DF9E508709666C989A900114F32A1DE718CFA1`，搜索词 `FBI` 与 `LOL` 各搜一次）：

```
SOURCE_03_C js.search site=file_axios_min kw.len=3 hits=0 fetches=0
SOURCE_03_C js.search site=斗鱼js       kw.len=3 hits=0 fetches=0
SOURCE_03_C js.search site=虎牙js       kw.len=3 hits=0 fetches=0
```

证据：`p4_9_js_site_search_routing_2259.txt`。

结论：

- **PASS**：JS 站源的搜索真的走了 Dart 侧 QuickJS（三条 `js.search` 全部命中真实站源 key，且**没有** `failed=` 行）；`dr_兔小贝` 未出现在搜索里是它 `searchable=0`，属预期。
- **PARTIAL**：`hits=0 fetches=0` —— 这三个是直播站源，`searchContent` 对 `FBI`/`LOL` 真的没有内容可返回（不发网络即返回空表），所以「真机 JS 搜索拿到非空列表」这条还没有证据；能证明取网络+解析的是单测（`p4_js_site_client_test` 里 `fetches==1` 且解析出 2 条 Vod）。