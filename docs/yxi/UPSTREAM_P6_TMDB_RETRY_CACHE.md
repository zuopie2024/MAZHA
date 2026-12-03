# P6 收口：TMDB 网络层的重试与短期缓存（无 VPN 链路的健壮性）

## 1. 为什么补这一块

P6 前半段（提交 `00da52c`）已把 TV 的三档连接方式移植进来：直连官方 / 内置反代 / 自定义，并修掉「保存后 API 基址被图片基址覆盖」的真 bug。

但「无 VPN 能用」的失败形态往往不是彻底不通，而是**抖一下**：首包超时、连接被重置、DNS 慢、偶尔 429/502。此前 `TmdbClient` 一次超时就把整页降级成「未匹配到 TMDB」，用户只看到没有海报、没有简介，看不出是网络问题还是没数据。

## 2. 新增基础设施 `lib/metadata/tmdb_retry.dart`

### `retryTmdb<T>(...)`

```dart
Future<T> retryTmdb<T>(Future<T> Function() attempt, {
  int attempts = 3,
  Duration base = const Duration(milliseconds: 260),
  int maxJitterMs = 90,
  bool Function(Object error)? retryIf,
  void Function(int attempt, Object error, Duration wait)? onRetry,
  math.Random? random,
})
```

- 指数退避：第 n 次等待 `base * 2^(n-1)` + 抖动（抖动可关、随机源可注入，便于测试）。
- `retryIf` 返回 false 立即放弃——**401 凭据错误不重试**，避免无意义连打。
- `onRetry` 暴露每次等待，便于写诊断日志。
- 失败时用 `Error.throwWithStackTrace` 保留原始栈。

### `TmdbTtlCache<K, V>`

- TTL + 容量上限（LRU：读一次即视为最近使用；超出上限淘汰最久未用）。
- `memoize(key, load)`：**同 key 并发只打一次网络**（in-flight 去重），避免详情页与推荐位同时触发两次相同请求。

## 3. 接入 `lib/metadata/tmdb_client.dart`

1. 需求最热的两条路径套上重试：`_searchUncached`（`/search/multi`）与 `_detail`（`/movie|/tv`），`retryIf: _retryable`，`base: 220ms`。
2. `_search` 拆成两层：外层 `_searchCache.memoize(key, () => _searchUncached(...))`，key = `关键词集合 + 语言`，TTL 10 分钟、上限 200 条。
3. 新增 `bool _retryable(Object error)`：网络类（超时/连接重置/证书/未知）→ 重试；`429` 与 `5xx` → 重试；其余（401/解析失败）→ 不重试。
4. 既有的 `_fallback` 客户端（401 时换链路）与 `_classifyError`/`TmdbFailureKind` 诊断体系保持不动。

## 4. 测试 `test/p6_tmdb_retry_test.dart`（10 passed）

- 首次成功不重试；连续失败后成功；全部失败抛出最后一次错误且调用次数准确；
- `retryIf=false` 立即放弃（模拟 401）；
- `onRetry` 报出的等待按 2 的幂增长（10ms → 20ms）；
- 注入随机源后等待落在 `[base, base+jitter]` 区间；
- 缓存：未过期命中 / 过期失效；LRU 淘汰最久未用；`memoize` 并发只打一次网络；`clear` 清空。

相关套件合计 **28 passed**（含 `tmdb_endpoint_test`、`tmdb_settings_test`、`detail_view_l10n_test`）。

## 5. 产物

- `flutter analyze lib --no-pub`：**0 error**（仅 warning/info）
- `flutter test --no-pub`：**1165 passed / 18 failed**（18 条为仓库既存失败，与本块无关）
- APK **2202**：`39,210,714 B` / `SHA-256 9E1972FC71103FA5FF33B04858E8399357A6DF73967E85340949BD7CA1CA7A4F`，装机 Success
- 真机（SM-W9025 内屏 1856×2160 / 420dpi）：《多喜一家人》详情正常，`TMDB 8.5`、23 集真实剧照、海报暖棕色板；返回再进入第二次打开正常（走缓存路径）

## 6. 如实标注

- **真机未做「弱网/断网」注入**（没有可复现的网络抖动环境），退避与失败隔离由单测覆盖 → 弱网真机表现 **NOT TESTED**。
- 缓存命中带来的**具体耗时差**没有测（没加计时埋点）→ 只证明功能正确，不声称「快了多少」。
- 断网时 `_fallback` 双 Base 切换后的真实回退未在真机断网复验 → PARTIAL。

> 后续：上面第 1、2 条已在 `docs/yxi/UPSTREAM_P6_WEAK_NETWORK.md` 里用「可调延迟的 TMDB 替身」量化（51 ms / 2511 ms / 8004 ms 三档 + 检索缓存命中 0 次请求），
> 并因此修掉一个真 bug：`discover()` 的 8 s 超时曾以 `TimeoutException` 逃出，而不是归成 `NETWORK`。
> 第 3 条（`_fallback` 双 Base）仍是 NOT TESTED。
