# SOURCE-P6-E-R1 公共搜索运行时修复（半开恢复 + SourceBusy 一次性重试）

基线：`main @ a583603`，工作区 clean。保护范围 `spider/`、`android/`、`pubspec.yaml` 与本批无关，未改动。

## 1. 问题（来自 P6-E 审计实测）

| 现象 | 实测证据 |
| --- | --- |
| 一次网络抖动把大量源同时打入降级，冷却 24h，当天没有任何恢复路径 | 审计轮 `AGG summary … unhealthy=10`，`kHealthHalfOpenAfter = 24h`，且 `canParticipateAt` 到期即无条件放行（没有"谁来探测/只探一次"的概念） |
| 站源自报「源站忙」时直接记 busy，用户只能手动重搜 | 审计轮 `busy=6`（UC/文采/斗鱼js/比特/立播/Dm84 共 6 源），`AGG search … status=busy err=SourceBusy` |

只改常量不成立：`canParticipateAt` 到期后对所有并发会话同时放行，等于放大对同一个源的请求。本批按"冷却 + 单探测名额互斥 + 受控一次重试"落地。

## 2. 改动

### 2.1 `lib/catvod/source_health.dart`

- `kHealthHalfOpenAfter`：24 小时 → **30 分钟**（含注释说明一次网络抖动会让十几个源同时降级）。
- 新增 `const Duration kHealthHalfOpenProbeInterval = Duration(minutes: 2);`
- `SourceHealthRecord`：
  - 新增 `DateTime? halfOpenProbeAt;`
  - `bool isHalfOpenAt({DateTime? now})`：仅 `state == unhealthy` 且 `now - unhealthySince >= kHealthHalfOpenAfter`。
  - `bool claimHalfOpenProbe({DateTime? now})`：冷却到期后按 `kHealthHalfOpenProbeInterval` **互斥发放名额**，领到才写 `halfOpenProbeAt` 并返回 true。
- `SourceHealthStore`：`isHalfOpenAt(siteKey)`、`claimHalfOpenProbe(siteKey)` 转发到记录。

### 2.2 `lib/catvod/aggregate_search_coordinator.dart`

- 构造新增 `busyRetryBackoff`（默认 1500ms）。
- 队列构建阶段接入准入：

```dart
if (health!.isHalfOpenAt(d.key, now: now) &&
    !health!.claimHalfOpenProbe(d.key, now: now)) {
  blockedByHealth[d.key] = '另一个搜索正在探测该站源';
  _log('AGG halfopen_busy src=${d.key} kw=${_clip(keyword)}');
  continue;
}
```

  该源本轮不进队列，`states` 初始化时按 `unhealthy` + 上面这句原因展示 —— **展示与准入同源**，不会出现"界面说健康、实际被跳过"。

- 新增 `_searchWithBusyRetry(...)`：只在 `_isBusyError(error) && alive()` 且
  `overallBudget - elapsed - busyRetryBackoff > 0` 时退避后**重试一次**；其余情况 `rethrow` 走原有分类。
  worker 里原来的直接调用改为走该 helper，`alive()` 在退避前后各判一次。

## 3. 测试

新增 `test/p6e_health_busy_test.dart`（16 例，全绿）：

半开（9）：冷却未到期不参与；到期 half-open 可参与；2 分钟内只放一个探测；超过间隔可再领；健康源不进入 half-open；**两个并发会话对同一 half-open 源只发一次请求**（另一个会话展示为 unhealthy 且带原因）；探测成功恢复参与；探测仍失败重新隔离；展示与准入一致。

SourceBusy（7）：首次忙后重试成功（调用 2 次，出结果）；两次都忙只重试一次并记 busy；非忙异常不重试；超时不重试；退避会越过整体预算时直接放弃（调用 1 次）；会话取消后不再重试；`concurrency: 1` 下重试不破并发上限（峰值并发 1）。

```
flutter test test\p6e_health_busy_test.dart --no-pub           → +16 All tests passed!
flutter test test\aggregate_search_coordinator_test.dart \
             test\aggregate_search_coverage_test.dart \
             test\aggregate_type_bucket_test.dart --no-pub      → +36 All tests passed!
flutter analyze lib --no-pub                                   → 0 error
```

## 4. 构建与装机

| 项 | 值 |
| --- | --- |
| 设备 | SM-W9025 内屏 1856×2160（`RFCX61NMQQM`） |
| APK | `app-arm64-v8a-release.apk` |
| 大小 | `17,366,219 B` |
| SHA256 | `83DACBDDF89EC8A31AD3890A04016BE491D86B5D25C12087E1ABA6ADB475B31F` |
| versionName | 0.1.0 |
| 装机时间 | `2026-11-13 14:32:48` |

## 5. 真机验证（订阅：「豆豆 | 片单」，未增删改）

**同一订阅、同一账号、前后两版对比：**

| 指标 | P6-E 审计轮（旧） | P6-E-R1（本版） |
| --- | --- | --- |
| `AGG plan` | `src=31 conc=6 per_src_ms=20000 overall_ms=45000` | 同 |
| 结果 | `hit=4 empty=10 timeout=0 fail=0 busy=6 unhealthy=10 auth=1 n=64 ms=8730` | `hit=6 empty=10 timeout=4 fail=0 **busy=0** unhealthy=10 auth=1 n=99 ms=25904` |

- 「优汐┃搜搜」在审计轮是 6 个 busy 源之一；本版实测返回 **11 条结果**（截图 `p6e_r1_search.png`），busy 从 6 降到 0。
- 切词取消：`AGG plan sid=2 kw=batman` 之后 1.2s 内切到 `solo`，日志只出现 `AGG plan sid=3 kw=solo`，**sid=2 没有 summary**（会话被取消，未继续跑完），界面只显示 `solo` 会话的结果（截图 `p6e_r1_switch.png`）。

### PARTIAL（如实标注）

1. **30 分钟真实冷却未实机等待**：半开恢复逻辑由注入时钟的 16 条单测覆盖，真机只验证了"降级源重新入队并出结果"，没有等满 30 分钟。
2. **`busy_retry` 分支在真机未触发**：本版这一轮没有源回报「源站忙」（`busy=0`），日志 `busy_retry` 计数为 0；该分支仅由 7 条单测覆盖，真机证据缺失。
3. `unhealthy=10` 与审计轮一致：这 10 个源仍在各自冷却窗口内，本版没有强行绕过。

## 6. 影响面

- 只动公共搜索运行时（健康准入 + busy 重试），未改搜索 UI、未改 `searchSessionProvider`、未重写 coordinator、未动 `spider/`、`android/`、`pubspec.yaml`。
- 失败分类、并发上限（6）、单源 20s、整体 45s 预算、`alive()` 取消语义均保持原样；重试仅增加一次 1.5s 退避，且退避前先校验剩余预算。
