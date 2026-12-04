# P6 收口：弱网/挂死的量化与一处真 bug（`TimeoutException` 逃逸）

## 1. 这一块补的是哪条

`docs/yxi/UPSTREAM_P6_TMDB_RETRY_CACHE.md` §6 当时留了三条 NOT TESTED：

1. 真机「弱网 / 断网」注入——没有可复现的网络抖动环境；
2. 缓存命中到底省了多少（没埋点）；
3. 断网时 `_fallback` 双 Base 切换的真实回退。

本轮把 **① ②** 从「没测」推进到「有数字」，并在测的过程中发现并修掉一个真 bug（见 §4）；③ 仍缺样本，如实留在 §7。

## 2. 做法：一个可以「想快就快、想慢就慢」的 TMDB 替身

真机弱网很难复现，但**网络客户端这一层**可以完全量化。夹具脚本：`docs/evidence/upstream_p6/p6_45_slow_tmdb_fixture.py`（运行副本在 `C:\pt\slow_tmdb\slow_tmdb.py`）。

| 端点 | 作用 |
|---|---|
| `GET /ctl?ms=N` | 把之后每个 `/3/*` 请求的响应延迟改成 N 毫秒（模拟慢网） |
| `GET /ctl/stats` | 按「方法 + 路径」回吐命中次数（`/ctl/reset` 清零），用来验证「有没有真的发出去 / 有没有被缓存挡住」 |
| `GET /3/discover/*` | 返回一条 `Fixture Movie`（id 870028） |
| `GET /3/search/*` | 返回单条 `The Matrix`（id 603） |
| `GET /3/movie/603` | 返回电影详情 |
| `GET /t/p/*` | 立即回 1×1 PNG，避免海报请求干扰计时 |

跑法：`python slow_tmdb.py 8899`，然后把 `TmdbClient(baseUrl: 'http://127.0.0.1:8899/3', apiKey: 'fixture')` 指过去——**真 socket、真 Dio、真 `TmdbClient`**，只是对端是我们自己。

## 3. 四组实测（`test/p6_weak_network_test.dart`，4 passed）

| 用例 | 夹具延迟 | 实测耗时 | `failure` | 夹具侧请求数 | 结论 |
|---|---|---|---|---|---|
| 正常上游 | 0 ms | **51 ms** | `ok`（1 条） | `/3/discover/movie` ×1 | 通畅时远低于 8 s 的 `receiveTimeout`，不触发任何降级 |
| 慢但没超时 | 2500 ms | **2511 ms** | `ok` | ×1 | 2.5 s 的抖动**不被误判**成失败（不降级、不重试） |
| 挂死 | 12000 ms | **8004 ms** | `network`，message `连接 TMDB 超时，请稍后重试` | ×1 | 在 8 s 处切；`discover()` 不经 `retryTmdb`，所以只打一次 |
| 缓存边界 | — | 见 §5 | — | 二次 resolve：`/3/search/multi` **0 次**、`/3/movie/603` **1 次**；换片名：search **1 次** | 检索被缓存挡住，详情每次重取（如实记录） |

原始输出：`docs/evidence/upstream_p6/p6_44_weak_network_run.txt`
夹具流水：`docs/evidence/upstream_p6/p6_46_slow_tmdb_fixture_log.txt`

夹具流水里的两行是缓存的直接证据（同一部片第二次 resolve）：

```
21:39:29 API /3/search/multi delay=0ms served_after=0ms -> 200
21:39:32 API /3/movie/603 delay=3000ms served_after=3000ms -> 200
21:39:35 API /3/search/multi delay=3000ms served_after=3000ms -> 200   ← 换了片名才再打 search
```

## 4. 测出来的真 bug：`discover()` 的 8 s 超时是「抛出去」的，不是「归成 NETWORK」

第一轮四例全红，其中一例的报错原文是：

```
TimeoutException after 0:00:08.000000: Future not completed
```

根因：`lib/metadata/tmdb_client.dart` 的 `discover()` 只写了 `on DioException catch`，可 `.timeout(timeout)` 那一刀抛的是 **`dart:async` 的 `TimeoutException`**，不是 Dio 的异常——于是上游一挂死，整个「发现页」拿到的是一句未处理异常，而不是一条「网络不可达」的结果。这直接违反本仓库 P3-2 起立的规矩：**资料层永不阻断资源层**。

修法（`lib/metadata/tmdb_client.dart`）：

```dart
} on DioException catch (error) {
  …原样保留…
} on Object catch (error) {
  // `.timeout(timeout)` 那一刀抛的是 dart:async 的 TimeoutException，**不是**
  // DioException（P6 弱网夹具实测：上游挂死 12 s 时整页拿到的是一句
  // `TimeoutException after 0:00:08`，而不是一条 NETWORK 结果）。
  return TmdbFeed<TmdbCard>(
    items: const <TmdbCard>[],
    failure: error is TimeoutException
        ? TmdbFailureKind.network
        : _classifyError(error),
    message: error is TimeoutException
        ? '连接 TMDB 超时，请稍后重试'
        : 'TMDB 请求失败，请稍后重试',
  );
}
```

同时补 `import 'dart:async';`。修前 `failure=unknown`（异常逃逸），修后 `failure=network` + 明确文案。

## 5. 顺着这条线又抓到两个真 bug（都在 `discover()` 上）

做「401 时换凭据」的验证时发现，`discover()` 和别的方法不一样：

**bug ①：`discover()` 根本不带凭据。** 参数表里只有 `language / sort_by / page / query`，没有 `..._auth`（`lib/metadata/tmdb_client.dart:737-742` 原样如此），而 `trendingFeed`（`:1176`）与 `_searchUncached`（`:367`）都带了。夹具流水是最直接的证据：修之前那条请求长这样——

```
API /3/discover/movie?language=zh-CN&sort_by=popularity.desc&page=1 -> 401 key=''
```

也就是说：**用 api_key 的用户在真机上「发现页」永远是 401**，界面显示「TMDB 网络不可达」，可同一份配置下首页横滑条正常。这正是 P7 那轮看到的「TMDB 网络不可达 NETWORK」的另一半原因——不全是网络。

**bug ②：401 换凭据只有 trending 有。** `_fallback` 的注释写「仅当自定义凭据返回 401 时使用」，但实际只有 `trendingFeed`（`:1172-1185`）和 `configuration()` 接了这段，`discover()` 拿到 401 直接降级。现在抽出 `_discoverWithFallback(...)`，**Dio 异常分支与状态码分支都调用它**（Dio 默认 `validateStatus: status < 500` 时 401 会走状态码分支，但配了自定义 Dio 时可能抛异常，两条路都要覆盖），返回 `usedFallback: true` + 「自定义凭据已失效，本次使用内置凭据」。

修后同一场景的夹具流水（先 401 再换 key 拿 200）：

```
API /3/discover/movie?api_key=bad&… -> 401 key='bad'
API /3/discover/movie -> 200 key='good'
```

`test/p6_tmdb_fallback_test.dart` **3 passed**：

| 用例 | 期望 | 实测 |
|---|---|---|
| 只有失效凭据 | `auth`，只打 1 次 | ✅ `auth`，`/3/discover/movie` ×1 |
| 配了兜底凭据 | 第一次 401、第二次换 key 拿到 200，且**同一主机** | ✅ 2 次请求、1 条路径、`ok` + 1 条结果 |
| `usingBuiltin` 实例 | 不再兜底（不套娃） | ✅ `auth`，×1 |

三个 P6 套件合跑 **17 passed**（`p6_tmdb_fallback` 3 + `p6_weak_network` 4 + `p6_tmdb_retry` 10），`analyze lib` 0 error。

### 5.2 再往下追一层：搜索与详情也得会换凭据

`discover()` 修好之后还剩半截状态：**首页靠兜底有片、点进详情却查不到资料**。原因是 `resolve()`（`lib/metadata/tmdb_client.dart:338`）先 `_search` 再 `_detail`，这两个方法都没接兜底。

改法两处：

- `_searchUncached` 循环里改调 `Future<({List<TmdbCandidate> items, bool auth})> _searchKeyword(keyword)`，累计 `sawAuth`；若 `results.isEmpty && sawAuth && _fallback != null` → `return fallback._searchUncached(query, keywords);`。
- `_detail` 先判 `response.statusCode == 401` 再解析（**关键**：Dio 默认 `validateStatus: status < 500`，401 是"正常响应"，只写 `on DioException` 那一支在真机上打不到——第一次只加异常分支时测试里 `detailHits=1`、`info=null` 就是这个坑）。

`test/p6_tmdb_fallback_test.dart` 扩到 **5 passed**，两条新例的实测：

| 用例 | 期望 | 实测 |
|---|---|---|
| 坏 key + 好兜底，`resolve('The Matrix')` | 搜索与详情各打两遍后拿到片子 | ✅ `P6E resolve title=The Matrix id=603 searchHits=2 detailHits=2` |
| 只有坏 key，`resolve()` | 返回 null 且不空转 | ✅ `null`，`/3/search/multi` ×1、`/3/movie/603` ×0 |

夹具这一轮也补了两处（`C:\pt\slow_tmdb\slow_tmdb.py`）：`/3/movie/<id>`、`/3/tv/<id>` 现在回**详情体**（原先回的是 search 形状 `{"page":1,"results":[]}`，`_parseDetail` 取不到 `title` 就返回 null，把夹具缺陷误读成客户端缺陷）；`/ctl/auth?ok_key=` 是进程级共享状态，`p6_weak_network_test` 的 12 s 挂死会把并行跑的其它用例一起拖超时，因此夹具相关的套件要串行跑：

```powershell
flutter test --concurrency=1 test/p6_tmdb_fallback_test.dart test/p6_weak_network_test.dart `
  test/p6_tmdb_retry_test.dart test/tmdb_match_test.dart test/tmdb_linkage_test.dart
# → 36 passed
```

## 6. 缓存边界（别把它说成「整页都缓存了」）
- 只有 `_search` 被缓存：`lib/metadata/tmdb_client.dart:356` `_searchCache.memoize(cacheKey, () => _searchUncached(query, keywords))`，key = `'${keywords.join('\u0001')}\u0002$language'`，TTL 10 分钟。
- `resolve()` 每次都 `_detail(candidate)`（`:340-344`），**详情不缓存**。
- 所以「同一部片第二次打开」省的是 search 那一次请求，不是整次 resolve。上一版文档里「只证明功能正确、不声称快了多少」这句话现在可以升级成：**检索省掉 1 次网络**；但详情仍会打，真实耗时取决于 detail 接口本身。

## 7. 结论

| 项 | 状态 | 依据 |
|---|---|---|
| 8 s 超时被正确归类为 `NETWORK`（不再抛异常） | **PASS** | §3 第三行 + §4 修复 + `p6_44` 输出 |
| 2.5 s 抖动不误判 | **PASS** | §3 第二行（2511 ms，仍 `ok`） |
| 检索缓存命中（请求级，不是耗时级） | **PASS** | §5 + `p6_46` 流水 |
| 详情缓存的耗时收益 | **N/A（设计如此）** | `resolve()` 不缓存 detail |
| 真机弱网（蜂窝/丢包）注入 | **NOT TESTED** | 本轮是在回环上用延迟模拟，没有无线电层与环境噪声 |
| 401 时`_fallback` 换凭据再打（`discover()`） | **PASS** | §5 三例 + `p6_47`/`p6_48`；顺带修掉「`discover()` 不带凭据」 |
| 401 时换凭据（`resolve()` 的 search + detail） | **PASS（单测）** | §5.2 两例：`searchHits=2 detailHits=2` 拿到片子；只有坏 key 时 null 且不空转 |
| 真机「发现页从 401 到有数据」的肉眼复验 | **NOT TESTED** | 设备本轮全程离线（`adb devices` 空、无 AVD），只能在 PC 侧用真 socket + 真 `TmdbClient` 量 |
| 重试（`retryTmdb`）在弱网下的退避曲线 | **PASS（单测）** | 早前 `test/p6_tmdb_retry_test.dart` 10 条已覆盖，本轮不重复 |

## 8. 复现命令

```powershell
# 1) 起夹具
cd C:\pt\slow_tmdb; python slow_tmdb.py 8899
# 2) 跑四组实测（会自动把延迟改回去）
cd "D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod"
D:\dev\flutter\bin\flutter.bat test test/p6_weak_network_test.dart
# 3) 想看夹具流水
Get-Content C:\pt\slow_tmdb\out.log -Tail 20
```

夹具没起时整组 `markTestSkipped`，不会把「环境缺失」伪装成通过。

## 9. 真机弱网三档（APK 2361，2026-12-04）

前八节都在 PC 侧跑（真 socket + 真 Dio + 真 `TmdbClient`）。这一节把同一套夹具接到**真机**上，因为
「PC 上超时会被捕获」不等于「用户看到的是人话」。做法：`我的 → 影视资料来源 → TMDB 资料` 把连接方式
切到「自定义」，两个基址填 `http://127.0.0.1:8899` 与 `http://127.0.0.1:8899/t/p`（`adb reverse tcp:8899`），
每次由夹具 `/ctl?ms=` 改延迟、`/ctl/reset` 清计数，然后 `am force-stop` + 冷启动进「发现」。

| 档位 | 夹具流水 | 界面 | 判定 |
|---|---|---|---|
| `ms=0` 基线 | `/3/trending/*`、`/3/watch/providers/*`、`/3/movie/<id>` 全 `served_after=0ms -> 200` | hero 显示 `Fixture Beta`，豆瓣两栏正常 | PASS |
| `ms=2500` 慢 | 每条 `served_after=2500/2501ms -> 200`，海报 `/t/p/w1280/a.png` 200 | 同上，**无错误横幅** | PASS（慢 ≠ 失败） |
| `ms=12000` 挂死 | 全部 `served_after=12000ms -> 200`（服务端照常答完，客户端已放弃） | **修前**：`TMDB 请求异常 · TimeoutException after 0:00:08.000000: Future not completed`<br>**修后**：`TMDB 网络不可达 NETWORK · 连接 TMDB 超时，请稍后重试` | PASS（修复后） |

发现的真缺陷：`.timeout(timeout)` 抛的是 dart:async 的 `TimeoutException`，不是 `DioException`。
`discover()` 早先已经认它（§4），但 `module()` 与 `trendingFeed()` 走的是 generic `catch`，于是把
**原始异常串当提示贴给用户**。修法两处：

1. `TmdbClient._failureFeed<T>(Object error)` —— 只有它能决定「给用户看什么话」：超时→`连接 TMDB 超时，请稍后重试`；
   有响应→`TMDB 返回 <status>，请稍后重试`；无响应→`网络不可达，请稍后重试`；解析失败→`TMDB 返回内容无法解析`；
   其余→`TMDB 请求失败，请稍后重试`。`module()` / `trendingFeed()` 的 generic 分支改为委托它。
2. `_classifyError` 补 `if (error is TimeoutException) return TmdbFailureKind.network;`（原先落到 `unknown`）。

回归：`test/p6_tmdb_timeout_message_test.dart` 起一个「收请求但永不回包」的本地 `HttpServer`，
断言 `failure == network`、`message == '连接 TMDB 超时，请稍后重试'`、且不含 `TimeoutException` / `Future not completed`。

### 9.1 401 与内置凭据兜底（真机）

夹具加 `GET /ctl/auth?ok_key=<token>` 后只认指定 key：

- 先让夹具只认 `good`（用户 token 必 401）：界面 `TMDB 认证失败 AUTH（401）· Invalid API key`，夹具 14 条 `-> 401`，
  其余 50 条 `-> 200`（豆瓣栏自己的请求），**没有兜底**。读码确认这不是 bug：`TmdbClient._fallback`
  （`lib/metadata/tmdb_client.dart:153-168`）构造兜底客户端时 `baseUrl: _dio.options.baseUrl` —— 沿用自定义基址，
  策略是「镜像可能没问题、只是这把 key 失效」，所以同一个只认某把 key 的夹具当然继续 401。
- 再把夹具改成**只认内置 Token**（`kDefaultTmdbReadToken`，239 字符，`lib/metadata/tmdb_default_credentials.dart`）：
  夹具 401 14 条、`-> 200 key=` 64 条，hero 变为 `Fixture Gamma` —— 说明**确实是兜底客户端用内置 Token 打通的**。
- 已知缺口（未做，记在这里）：兜底成功后界面**不提示**「自定义凭据已失效，本次使用内置凭据」；
  `TmdbFeed.usedFallback` 目前没有接到任何 UI 上（全仓 `usedFallback` 只出现在播放器的解码回退日志里）。

### 9.2 证据

- `docs/evidence/upstream_p6/p6_58_device_slow_2500ms_discover_ok_2361.png`（慢速档，无错误横幅）
- `docs/evidence/upstream_p6/p6_59_device_hang_12000ms_friendly_timeout_2361.png`（挂死档，修复后的人话）
- `docs/evidence/upstream_p6/p6_60_device_401_fallback_to_builtin_2361.png`（兜底档，hero 来自夹具）
- `docs/evidence/upstream_p6/p6_61_device_weak_network_fixture_log_2361.txt`（三档夹具流水，`key` / `ok_key` 已脱敏）

收尾状态：实验结束后把连接方式改回「内置反代」（两栏自动写回 `https://t.coolmarket.eu.org/3` 与 `/t/p`），
`adb reverse --remove-all`、夹具进程停止，发现页用公网 TMDB + 豆瓣复核正常。
