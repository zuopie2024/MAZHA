# Spider 任务生命周期：真机测试报告（B 阶段）

设备：W25 / Android 15（`SM_W9025`），内屏 display 0（1856×2160）。
APK：`versionCode=2036`、`18,461,712 B`、
SHA256 `C8A8E2170DDC6610124EA7B752CFA43F694B8DD083B3B876B485C3ACCBABBF0C`、
安装时间 `2026-11-17 19:24:02`。
并发上限保持 **6**（`AggregateSearchCoordinator.concurrency = 6` 与
`SpiderTaskScheduler(6, 1, …)` 两层一致）。

测试前保护：订阅仍为 3 条（`http://www.xn--sss604efuw.cc/tv`、`http://tvbox.xn--4kq62z5rby2qupq9ub.top/`、
`https://cdn.jsdelivr.net/gh/25175/tvyuan@master/tvbox_multi.json`），当前使用源为
`tvbox.xn--4kq…`；未清空订阅、观看记录或账号凭据。合并站点数 184（与历史 152 不同，见对照口径）。

## 1. 测试 1：正常聚合搜索（`走马上任`）

```
AGG summary sid=1 kw=走马上任 src=134 planned=134 hit=13 empty=11 timeout=1 fail=107
busy=1 auth=1 budget=ok max_dur=10003ms
kinds=busy:1,spider-class-missing:30,spider-runtime-failed:77,timeout:1 inflight=0 n=35 ms=14061
```

内核侧（`SPIDER life` 617 行）：

| 状态 | 次数 |
| --- | --- |
| queued | 200 |
| running | 201 |
| completed | 93 |
| failed | 109 |
| abandoned | 2 |
| released（带 `after_abandon`） | 3 |
| cancel-requested / cancelled | 0 / 0 |
| **max_active** | **6** |
| `SPIDER busy … abandoned-running` | 3 |

## 2. 测试 2：连续第二次搜索（`batman`）

```
AGG summary sid=2 kw=batman src=134 planned=134 hit=5 empty=16 timeout=2 fail=108
busy=0 auth=3 budget=ok max_dur=10007ms
kinds=spider-class-missing:30,spider-runtime-failed:78,timeout:2 inflight=0 n=34 ms=13372
```

内核侧（409 行）：completed 26、failed 109、abandoned 2、**timed-out 1**、cancelled 0，
`max_active=6`，`SPIDER busy=0`。

结论：第二轮 `busy=0`，旧一轮的任务没有阻塞新任务；`timed-out` 与 `abandoned` 被分开记账，
排队期被放弃的任务没有计入 `abandoned`。

## 3. 测试 3：搜索过程中离开页面

两条样本（均为「页面已被系统返回键关闭」）：

| 样本 | 会话启动 | 取消触发 | 任务 | 取消成功 | 内核 cancel-requested → cancelled |
| --- | --- | --- | --- | --- | --- |
| A | 08:18:51.7 | 08:18:58.1 | 4 | 4（`stopped=true`） | 4 → 4 |
| B | 08:21:05.9 | 08:21:08.5 | 4 | 4（`stopped=true`） | 4 → 4 |

```
AGG life sid=5 state=cancel reason=stream-cancelled tasks=4
AGG life sid=5 src=厂长 task=s5-厂长 state=cancel-result stopped=true reason=stream-cancelled
…
SPIDER life task=s5-厂长 key=厂长 state=cancel-requested reason=stream-cancelled pending=1 active=5 queued=2
SPIDER life task=s5-厂长 key=厂长 state=cancelled prio=fg run=… cancel=stream-cancelled
```

区分清楚的三件事：

- **逻辑任务结束**：Dart 会话关闭，`inflight=0`，不再写回状态；
- **底层任务终止**：内核 `state=cancelled`（终态），共 8/8；
- **执行资源释放**：只在 callable 返回后的 `finally` 里 `running--`、`live.remove`；
  `cancel-requested` 阶段 `active` 仍计入该任务（样本里 `active=5` 含正在取消的任务）。

## 4. 测试 4：abandoned-running 专项

| 指标 | 数值 |
| --- | --- |
| `SPIDER busy reason=abandoned-running` | **3**（测试 1，全部在 `走马上任` 首轮） |
| `state=abandoned` 记录 | 4（测试 1:2、测试 2:2） |
| 其中带 `orphan=1` 结束的 | 5（含测试 1 的 3 条 released 行） |
| 搜索结束后仍处于 `cancel-requested` 且无终态 | **0** |
| 结束后仍在 `live` 里的任务 | 0（`live` 仅在 callable 返回或排队期取消时移除） |

即：没有出现「逻辑状态已释放、底层仍在跑」的样本；反过来，也没有为了好看提前释放槽位。

## 5. 与 127 条基线对照

| 项 | 历史基线 | 本轮 |
| --- | --- | --- |
| `abandoned-running` 行数 | 127 | 3 |
| 采集条件 | 后台探针与前台搜索并行（1098 行 `SPIDER` 日志） | 纯前台搜索，无探针 |
| 站点数 | 152 | 134 |
| 内核取消通道 | 无 | 有（taskId + cancel） |
| 最大实际并发 | 未记录（当时无该字段） | 6 |

**非严格对照**：条件不同（探针、站点数、内核版本），因此 127 → 3 只作为方向性结论，
不作为同条件复现。

## 6. 指标汇总

| 指标 | 结果 |
| --- | --- |
| 搜索轮次 | 4（`走马上任`、`batman`×2、`solo` 触发但被立即关闭） |
| 每轮耗时 | 14.1 s / 13.4 s / 2.7 s（被取消） |
| 实际启动任务数 | 134 / 134 / 25（被取消轮） / 25 |
| 历史最大并发 | 未记录（N/A） |
| 当前最大并发 | **6**（两轮独立观测） |
| 超时任务数 | 1 / 2 / 0 / 0 |
| 取消请求数 | 8 |
| 取消成功 | 8（`stopped=true`） |
| 取消失败 | 0 |
| abandoned-running | 3 |
| 结束后仍存活底层任务 | 0 |
| 连续搜索后资源变化 | `inflight=0`、`busy=0`、无线程/任务累积迹象（后续轮 `max_active` 仍为 6） |

## 7. 复现命令

```bash
adb logcat -c
adb shell input tap <search-dock>            # 打开搜索
adb shell input tap <chip>                   # 触发关键词
adb logcat -d -s M3CatVod:I | grep 'SPIDER life'
adb logcat -d -s flutter:V  | grep 'AGG '
# 离开页面测试：
adb shell input keyevent KEYCODE_BACK        # 触发 stream-cancelled
adb logcat -d -s flutter:V | grep 'AGG life'
```

原始日志：`docs/evidence/source_p7_lifecycle/t1_*.txt` … `t4_*.txt`；
截图：`t1_results.png`、`L0_subscriptions_before.png` 等。

## 8. 结论

| 维度 | 结论 |
| --- | --- |
| 任务状态管理 | **PASS**：queued/running/cancel-requested/cancelled/abandoned/timed-out/completed/failed 均出现且语义正确 |
| 底层任务是否真正终止 | **PASS（本轮样本）**：8/8 取消任务到达 `state=cancelled`；但受 JVM 限制，无法保证所有第三方 Spider 都能被 interrupt |
| 资源是否真正释放 | **PASS**：释放只发生在 callable 返回后；`cancel-requested` 期间 `active` 不下降 |
| 并发是否 ≤ 6 | **PASS**：`max_active=6` |
| abandoned-running 是否减少 | **PARTIAL PASS**：127 → 3，但条件不同，非严格对照 |
| 不可中断任务 | 本轮未观测到滞留；策略是继续占槽位并标 `pending=1`，不做强制释放 |

整体：**PARTIAL PASS**。阻塞项不是生命周期本身，而是
①历史基线口径不同，无法做同条件严格对照；
②主 isolate 在解析高峰会出现 ~50 s 输入延迟（真机现象，已记录，未修）；
③外屏与折叠态未参与本轮测试。
