# Spider 任务生命周期：修复说明（B 阶段）

基线问题：超时后任务仍在跑、`abandoned-running` 反复出现（历史日志 127 条 `SPIDER busy
reason=abandoned-running`），且调用方与内核之间没有取消通道。

## 1. 根因

| 层 | 事实 | 后果 |
| --- | --- | --- |
| Dart 协调器 | `cancel()` 只把 `_active = null`；每源 `search(...).timeout(20s)` 只放弃 Future | 超时/换词/离开页面都不会通知内核 |
| MethodChannel | `search` 只传 `site/keyword/quick`，没有句柄 | 无法定位要取消的任务 |
| CatVodBridge | 固定 4 线程池 | 协调器 6 并发里 2 个在桥层排队，Dart 视角「源站慢」 |
| CatVodEngine | `FOREGROUND_BUDGET_SECONDS = 10` | 比 Dart 的 20 s 更早放弃，`abandoned` 由内核先产生 |
| SpiderTaskScheduler | 超时只置 `abandoned` 布尔，key 直到 callable 返回才释放；无 taskId、无 interrupt、无统计 | 旧任务继续占用槽位；新请求命中 `abandonedKeys` 直接 busy |

## 2. 状态机

```
queued ──dispatch──▶ running ──callable 返回──▶ completed / failed
  │                     │
  │                     ├── cancel() ──▶ cancel-requested ──(真正返回)──▶ cancelled
  │                     └── 调用方超时 ──▶ abandoned（仍是 running，key 继续占用）
  └── cancel() / 超时（尚未 dispatch）──▶ cancelled / timed-out（不占线程）
```

- `abandoned` ≠ `cancelled`：前者只代表「调用方不等了」，线程与 key 都还在；
  后者必须等 callable 真正返回才写。
- `timed-out` 是新增态：排队期被放弃的任务**没有占用线程**，不能算进 `abandoned`。

## 3. 改动

Java `SpiderTaskScheduler.java`

- `Task` 增 `taskId / state / cancelRequested / cancelReason / thread / startAt / finishedAt`；
  新增 `live`（taskId → Task）与 `maxActive`。
- `call(taskId, key, foreground, callable, seconds)`；旧 4 参重载生成 `auto-N`。
- `cancel(taskId, reason)`：
  - 排队中 → 移出队列、`CancelledException`、`state=cancelled result=dropped-queued`，**不占槽位**；
  - 运行中 → `state=cancel-requested`、`interrupt()`、先放走调用方，**槽位与 key 继续占用**，
    直到 `execute()` 的 `finally` 才 `running.decrementAndGet()`、`live.remove`；
  - 重复取消 → `result=already`，幂等。
- 超时分支区分「排队期放弃（`timed-out`，未占资源）」与「运行中放弃（`abandoned`）」；
  `failQueuedLocked(key, excludeTaskId)` 不再误伤超时任务自己。
- `snapshot()` 输出 `active / queued / max_active / live`。

Java `CatVodEngine.java`：`search(..., taskId)`、`cancelTask(taskId, reason)`、`taskSnapshot()`；
`withTimeout` 增 taskId 重载，quick 与 quick=false 重试两段共用同一 taskId。

Kotlin `CatVodBridge.kt`：`search` 透传 `taskId`；新增 `cancelSearch`（主线程内联执行，
避免排到等待队列后面）；线程池 4 → 8 **只承载等待**，spider 并发仍由 scheduler 的 6 决定。

Dart：`CatVodApi.search(taskId)` / `cancelSearch`；`CatVodRepository.search(taskId)`；
`AggregateSearchCoordinator` 增 `searchTask`、`cancelSearch`、`_inflight`、`_sessionCancel`，
在超时（`dart-timeout`）、换关键词（`superseded`）、离开页面（`stream-cancelled`）、
预算到点（`budget-expired`）四条路径下传取消，并用 `_SessionAbandoned` 打断 worker 的等待。

## 4. 不变量（红线自查）

| 红线 | 实现 |
| --- | --- |
| 不删除 busy key 冒充释放 | `abandonedKeys` 只在 callable 真正返回的 `finally` 里移除 |
| 不提前减计数 | `running.decrementAndGet()` 仍在 `finally`，`cancel()` 里只置 `cancel-requested` |
| 并发不超 6 | `dispatchLocked` 仍以 `maxRunning=6` 为闸门；真机 `max_active=6` |
| 排队与运行分开 | 日志与 snapshot 分别给 `queued=` / `active=` |
| 不可中断任务 | 无法 interrupt 的调用继续占槽位，`state=cancel-requested pending=1`，不假装空闲 |

## 5. 与历史基线对照（非严格）

| 指标 | 历史（探测期） | 本轮 |
| --- | --- | --- |
| `SPIDER busy … abandoned-running` | 127 条 | **3 条**（仅测试 1） |
| `state=abandoned` | 未记录 | 4（测试 1/2 各 2） |
| 取消请求 / 真正终止 | 无通道 | 8 / 8（4+4，全部 `stopped=true` 且内核 `state=cancelled`） |
| 结束后仍存活任务 | 未统计 | 0（`cancel-requested` 无终态的行数为 0） |

口径差异必须写明：历史 127 条来自**后台探针 + 前台搜索**同时跑的一轮（1098 行 SPIDER 日志），
本轮是纯前台搜索、站点数 134（历史 152），且内核已加取消通道；因此这是**方向性对照，不是
同一条件下的严格复现**。

## 6. 已知限制

- `java.net` / OkHttp 的阻塞读不保证响应 `Thread.interrupt()`；这类任务会以
  `cancel-requested` 一直占着槽位，直到其自身超时。本轮 8 个取消任务全部在观察窗口内结束，
  但没有「一定能中断」的保证，也不做强制释放。
- 主 isolate 在搜索结果解析高峰期会出现 **~50 s 输入延迟**（真机实测：点击到 `AGG plan`
  相隔 52 s），这不是取消通道的问题，但会让「离开页面」看起来没有立刻生效。已记录，未在本轮修。
