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

## 5. 缓存边界（别把它说成「整页都缓存了」）

- 只有 `_search` 被缓存：`lib/metadata/tmdb_client.dart:356` `_searchCache.memoize(cacheKey, () => _searchUncached(query, keywords))`，key = `'${keywords.join('\u0001')}\u0002$language'`，TTL 10 分钟。
- `resolve()` 每次都 `_detail(candidate)`（`:340-344`），**详情不缓存**。
- 所以「同一部片第二次打开」省的是 search 那一次请求，不是整次 resolve。上一版文档里「只证明功能正确、不声称快了多少」这句话现在可以升级成：**检索省掉 1 次网络**；但详情仍会打，真实耗时取决于 detail 接口本身。

## 6. 结论

| 项 | 状态 | 依据 |
|---|---|---|
| 8 s 超时被正确归类为 `NETWORK`（不再抛异常） | **PASS** | §3 第三行 + §4 修复 + `p6_44` 输出 |
| 2.5 s 抖动不误判 | **PASS** | §3 第二行（2511 ms，仍 `ok`） |
| 检索缓存命中（请求级，不是耗时级） | **PASS** | §5 + `p6_46` 流水 |
| 详情缓存的耗时收益 | **N/A（设计如此）** | `resolve()` 不缓存 detail |
| 真机弱网（蜂窝/丢包）注入 | **NOT TESTED** | 本轮是在回环上用延迟模拟，没有无线电层与环境噪声 |
| `_fallback` 双 Base 切换的真实回退 | **NOT TESTED** | 需要「首 Base 返回 401、次 Base 可用」的线上条件 |
| 重试（`retryTmdb`）在弱网下的退避曲线 | **PASS（单测）** | 早前 `test/p6_tmdb_retry_test.dart` 10 条已覆盖，本轮不重复 |

## 7. 复现命令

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
