# SOURCE-P2-05-R2｜搜索异常隔离与预算修复（实施记录）

- 基线 HEAD：`8e807acbf1c8fd0c82ef880eb4364ba8a1a08dc3`（P2-05-R1 交付提交）
- 基线 APK：`17,013,535 B / BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85`
- 本阶段 APK：`17,015,471 B / 993228BB3E178D8C3F256BBA0372FB033EAF9030E4C19F414CBC3E6D77D0DA2A`（2026-11-10 10:35:20 装机）
- 设备：SM-W9025 / Android 15 / `RFCX61NMQQM`，`versionName=0.1.0`
- 证据目录：`docs/evidence/source_p2_05_r2/`

本阶段只做四件事：核实 Dm84 统计口径、修 abandoned 同 key 排队、统一前台预算与五个时刻的日志、把两个 E1 源做质量隔离。**没有**扩白名单、没有改 JAR/JS/ext/Cookie/订阅、没有碰夸克授权与播放器。

---

## 1. Dm84 统计核对（先核实，后动代码）

### 1.1 核对方法

- 原始证据：`docs/evidence/source_p2_05_r1/dm84_evidence.csv`、`dm84_keywords.log`、`dm84_detail.log`（R1 归档，**未改动**）。
- 复核脚本：`docs/evidence/source_p2_05_r2/tools/recheck_dm84_stats.py`（只读，`ROOT = parents[4]`），输出 `dm84_stats_recheck.txt`。

### 1.2 结果

| 口径 | 尝试次数 | 命中 | 超时 | 空结果 | 命中率 |
| --- | --- | --- | --- | --- | --- |
| R1 归档（CSV + 分块日志） | 10（sid=16,17,18,19,20,21,22,24,25,26） | 2 | 6 | 2 | 20.0% |
| 含未归档 sid=23 | 11 | 2 | 7 | 2 | 18.2% |

- **没有重复记录**：CSV 每行一个 (sid, keyword)，sid 唯一。
- **不是一次测试产生多个状态**：每个 sid 只有一条 `AGG summary` 与一条 `src=Dm84` 记录。
- **分母来源**：R1 的「10 次尝试」是 CSV/分块日志口径；「7 次超时」多出的那一条来自 sid=23（`dur=9001ms status=timeout`，出现在当轮控制台输出，但那一轮没有把 logcat 落成分块文件，因此不在归档里）。
- **结论**：R1 文档把两个分母混写（10 次尝试 + 7 次超时 = 11 不成立）。归档口径 2/10、含 sid=23 口径 2/11，两种都不改变 Dm84 = **C** 的判定。
- R1 原文已在 `docs/SOURCE_P2_05_R1_REVIEW.md` 追加「§8 统计口径更正」小节，**原文保留不覆盖**。

---

## 2. 修改文件与代码行

| 文件 | 行 | 改动 |
| --- | --- | --- |
| `android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java` | :40 | 新增 `BUSY_MESSAGE = "源站忙：上一次请求仍在执行，请稍后重试"` |
| 同上 | :46 | 新增 `static final class BusyException extends Exception` |
| 同上 | :76 | 新增 `private final Set<String> abandonedKeys = ConcurrentHashMap.newKeySet();` |
| 同上 | :92-96 | `call(...)` 入口检测同 key 已 abandoned → 打 `SPIDER busy` 并抛 `BusyException`（不进队列） |
| 同上 | :106-112 | 超时分支：`abandonedKeys.add(key)` + `failQueuedLocked(key)` + `queued_dropped=N` 日志 |
| 同上 | :151 | 新增 `failQueuedLocked(String key)`：把两队列中同 key 的排队任务以 `BusyException` 失败返回 |
| 同上 | :159 | `execute(...)` 的 `finally` 中 `abandonedKeys.remove(task.key)` |
| 同上 | :224 | 新增 `SPIDER released key=… after_abandon=… run=…ms` 日志 |
| 同上 | :235-240 | `snapshot()` 末尾追加 ` abandoned=[…]` |
| 同上 | :314 | `debugQueues()` 保持原样（测试用） |
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java` | :82 | 新增 `FOREGROUND_BUDGET_SECONDS = 10`（注释说明「Dart 9 s 先到点，Java 晚 1 s 标 abandoned」） |
| 同上 | :738 / :769 / :782 / :912 / :916 / :954 | `home` / `category` / `detail` / `search`(quick) / `search`(retry) / `player` 前台预算由 `25` 改为该常量 |
| `lib/catvod/aggregate_search_coordinator.dart` | :27 / :32 | `SourceSearchStatus` 新增 `busy`、`qualityIsolated` |
| 同上 | :145-149 | `statusSummary` 新增「N 源忙」「N 质量隔离」 |
| 同上 | :185 / :194 / :196 | `SourceDescriptor` 新增 `isolatedReason`、`bool get isolated`；`groupAggregateHits` 不变 |
| 同上 | :321-323 | 初始状态：隔离源直接 `qualityIsolated`；参与队列 `sources.where((d) => !d.isolated)` |
| 同上 | :385 / :423-437 | `AGG request`（含 `budget_ms`）与 `AGG fg_wait`（Dart 9 s 到点）日志 |
| 同上 | :483-502 | busy 错误映射 `_isBusyError` → `status: busy, errorType: 'SourceBusy'`；`AGG summary` 增 `busy=… isolated=…` |
| `lib/providers/catvod_providers.dart` | :254 | 新增 `kAggregateQualityIsolated = {'新6V': …, 'AiDj': …}`（白名单 `kAggregateFirstBatch` **未改**） |
| 同上 | :268 | `aggregateSourcesProvider` 注入 `isolatedReason` |
| `lib/ui/search/search_view.dart` | :281-290 | 空态文案分列「超时或失败」「正忙」「质量隔离」，隔离源不计入「都没搜到」的分母 |
| `test/aggregate_search_coordinator_test.dart` | 新增 117 行 | 4 个新用例（busy 映射、质量隔离不发请求、全部隔离、1 s 预算） |
| `android/catvod/src/test/java/com/m3catvod/catvod/SpiderTaskSchedulerSelfTest.java` | 新增 114 行 | busy 快速返回、排队任务被丢弃、abandoned 清理后可重跑 |

改动统计：7 个文件，+383 / −26。

---

## 3. 修改前后调用链

### 3.1 修改前（P2-05-R1 实测）

```
SearchView → searchSessionProvider → AggregateSearchCoordinator.search
  └─ perSource: repo.search(key, kw).timeout(9s)          ← Dart 9 s 放弃，UI 拿 timeout
       └─ CatVodApi.search → CatVodBridge → CatVodEngine.search
            └─ withTimeout(key, true, …, 25s)
                 └─ SpiderTaskScheduler.call → future.get(25s)
                      ├─ 站点 30 s 才返回 → 25 s 到点 → IllegalStateException
                      └─ 任务继续跑（abandoned），key 被 runningKeys 占住
同 key 的下一次请求：进队列 → pollFrom 跳过该 key → 一直等旧任务真正结束（实测 12–29 s）
```

### 3.2 修改后（本阶段）

```
SearchView → searchSessionProvider → AggregateSearchCoordinator.search
  ├─ 质量隔离源：直接 qualityIsolated，不进队列、不发请求
  └─ 参与源：repo.search(key, kw).timeout(9s)
       └─ CatVodEngine.search → withTimeout(key, true, …, 10s)
            └─ SpiderTaskScheduler.call
                 ├─ abandonedKeys 命中 → 立即 BusyException（日志 SPIDER busy）
                 │     └─ Dart: status=busy / err=SourceBusy（不是 empty、不是 failed）
                 └─ 正常 → future.get(10s)
                      ├─ 10 s 到点 → abandonedKeys.add + 同 key 排队任务全部 BusyException
                      │              + 日志 SPIDER timeout … queued_dropped=N
                      └─ 任务真正结束 → finally: runningKeys.remove + abandonedKeys.remove
                                        + 日志 SPIDER done〔orphan=1〕+ SPIDER released
```

---

## 4. abandoned 生命周期（五个时刻分开记录）

| 时刻 | 日志锚点 | 含义 | 实测样例 |
| --- | --- | --- | --- |
| request_started | `AGG request sid=… src=… kw=… budget_ms=9000` | Dart 发起单源请求 | sid=3 视界 |
| foreground_wait_finished | `AGG fg_wait sid=… waited=9001ms result=timeout` / `AGG search … dur=…` | Dart 9 s 到点，UI 拿到明确状态 | sid=2 视界 9001 ms |
| java_wait_finished | `SPIDER timeout key=… wait=10001ms budget=10s queued_dropped=0` | Java 10 s 放弃等待，标记 abandoned | sid=2 视界 10001 ms |
| spider_task_finished | `SPIDER done key=… run=14328ms slot=118 result=ok orphan=1` | 任务真正结束 | 视界 14328 ms |
| site_key_released | `SPIDER released key=… after_abandon=1 run=14328ms` | key 与 abandoned 标记同时清除 | 视界 14328 ms |

关键点：**没有把这几个时刻合并成一个 timeout**。前端在 9 s 拿到状态，Java 在 10 s 标记 abandoned，任务在 14.3 s 真正结束，key 在 14.3 s 释放。

---

## 5. 同 key 互斥与 busy 证据

真机 `docs/evidence/source_p2_05_r2/A_try1.log`（关键词「黑色五叶草 第二季」，同一关键词连续搜两次）：

```
AGG request sid=2 src=视界 kw=黑色五叶草 第二季 budget_ms=9000
AGG fg_wait sid=2 src=视界 waited=9001ms budget_ms=9000 result=timeout
AGG search sid=2 src=视界(🌸茉莉┃多线) dur=9001ms status=timeout n=0
SPIDER timeout key=视界 prio=fg wait=10001ms budget=10s queued_dropped=0 (任务不会被强杀，key 保持占用直到真正结束)
AGG request sid=3 src=视界 kw=黑色五叶草 第二季 budget_ms=9000
SPIDER busy key=视界 prio=fg reason=abandoned-running since_abandon=286ms
AGG search sid=3 src=视界(🌸茉莉┃多线) dur=294ms status=busy n=0 err=SourceBusy
SPIDER done key=视界 prio=fg run=14328ms slot=118 result=ok orphan=1
SPIDER released key=视界 after_abandon=1 run=14328ms
```

- 同一 key 的第二次请求 **294 ms** 返回 `busy`（旧版要排 12–29 s）。
- busy 没有被伪装成 `empty`（`n=0 status=empty` 是另一种状态），也没有被伪装成普通异常（`err=SourceBusy` 与 `failed` 区分）。
- 旧任务没有被强杀：`run=14328ms` 走完 `result=ok` 才释放。

自动化断言（`SpiderTaskSchedulerSelfTest`，**27/27 通过**）：
`foregroundJumpsQueue` / `sameKeyRunsSerially` / `timeoutKeepsKeyBusy`（改为断言立即 busy） / `busyAfterAbandoned` / `queuedSameKeyDroppedOnAbandon` / `abandonedClearedAfterFinish` / `parallelAcrossKeys` / `cancelBackgroundDropsQueue` / `yieldWhenForegroundWaiting` 等。

---

## 6. 前台等待 / Java 完成 / key 释放（真机 9 个会话）

见 `docs/evidence/source_p2_05_r2/scenario_summary.csv`、`per_source.csv`、`concurrency_check.txt`、`scheduler_events` 相关日志。

| sid | 关键词 | src | hit | empty | timeout | fail | busy | isolated | n | ms | 日志 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 0 | 0 | 2 | 4 | 8647 | A_try1.log |
| 2 | 黑色五叶草 第二季 | 8 | 2 | 3 | 1 | 0 | 0 | 2 | 2 | 9002 | A_try1.log |
| 3 | 黑色五叶草 第二季 | 8 | 2 | 3 | 0 | 0 | 1 | 2 | 2 | 1961 | A_try1.log |
| 4 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 0 | 0 | 2 | 4 | 1991 | A_try2.log |
| 5 | 黑色五叶草 第二季 | 8 | — | — | — | — | — | — | — | — | A_try3.log（无 summary，点击未触发） |
| 6 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 0 | 0 | 2 | 3 | 1957 | B_reuse.log |
| 7 | 救下蛟龙我坐拥整片大海 | 8 | 3 | 3 | 0 | 0 | 0 | 2 | 3 | 2358 | F_rapid_switch.log |
| 8 | 救下蛟龙我坐拥整片大海 | 8 | 3 | 3 | 0 | 0 | 0 | 2 | 3 | 2267 | F_rapid_switch.log |
| 9 | 救下蛟龙我坐拥整片大海 | 8 | 2 | 4 | 0 | 0 | 0 | 2 | 2 | 2502 | H_isolated.log |

- 最大会话耗时 **9002 ms**（出现过一次单源 9 s 超时），其余 ≤ 2502 ms；全部 `< 15 s` 整体预算。
- `concurrency_check.txt`：扫描 11 个日志、9 个会话、54 条逐源记录；**同 key 并发 0 例**；跨 key 最大并发 **5**（上限 6）；`busy=1 timeout=1 released=1`；日志末尾 `keys still open = []`。
- 收尾快照（重启 App 后）：`SPIDER snapshot fg=0 bg=0 running=0 running_bg=0 bg_limit=1 keys=[] abandoned=[] bg_cancelled=false`（`tail_snapshot.log`）。

---

## 7. 质量准入名单

| 名单 | 内容 | 维护位置 |
| --- | --- | --- |
| 配置白名单 | 玩偶、Dm84、海绵、视界、新6V、多多、MTV1、吃瓜、AiDj、奶酪、光影、dr_兔小贝（12 key，与 `searchable` 求交后实测 8 源） | `lib/providers/catvod_providers.dart` `kAggregateFirstBatch`（**本阶段未改**） |
| 质量准入（隔离） | **新6V**（E1：搜索 `ArrayIndexOutOfBoundsException`）、**AiDj**（E1：搜索空响应 deviceId/installId） | `kAggregateQualityIsolated`（本阶段新增） |

- 隔离源不发请求、显示「质量隔离」而不是「无结果」；手动单源进入不受影响（订阅与站源配置未改）。
- Dm84、海绵维持 C 观察（本轮实测仍能命中，但不升 A）；奶酪保留 A 资格，本轮有 0 命中（属正常波动）。

---

## 8. 自动化测试

| 套件 | 结果 |
| --- | --- |
| `SpiderTaskSchedulerSelfTest`（Java，无 JUnit，javac+java 直跑） | **27/27 断言通过** |
| `test/aggregate_search_coordinator_test.dart` | **21/21 通过**（原 17 + 新增 4） |
| `test/vertical_dock_geometry_test.dart` | **37/37 通过**（合并运行 58 例全绿） |
| `flutter analyze lib` | 168 issues / 0 error / 0 warning（与基线一致） |

Java 自检运行命令：

```powershell
javac -encoding UTF-8 -d out `
  android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java `
  android/catvod/src/test/java/com/m3catvod/catvod/SpiderTaskSchedulerSelfTest.java
java "-Dfile.encoding=UTF-8" -cp out com.m3catvod.catvod.SpiderTaskSchedulerSelfTest
```

> PowerShell 里 `-Dfile.encoding=UTF-8` 必须加引号，否则会被拆成 `/encoding=UTF-8` 传给 java。

---

## 9. 真机 A–K 结果

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| A 同 key abandoned 后快速 busy | **PASS**（294 ms 返回 busy，旧版 12–29 s） | `A_try1.log` |
| B 旧任务结束后同 key 可重跑 | **PASS**（`released … run=14328ms` 后 sid=4/6 正常，Dm84 927/901 ms） | `A_try1.log`、`B_reuse.log` |
| C 不同 key 并行 | **PASS**（跨 key 最大并发 5） | `concurrency_check.txt` |
| D 无同 key 并发 | **PASS**（0 违例） | `concurrency_check.txt` |
| E orphan 完成后 key 释放 | **PASS**（`SPIDER released after_abandon=1`；末尾 `keys=[]`） | `A_try1.log`、`tail_snapshot.log` |
| F 连续关键词不覆盖 | **PASS**（sid=7/8 各自关键词，summary 只含当前关键词） | `F_rapid_switch.log` |
| G 15 s 整体预算 | **PASS**（最大会话 9002 ms） | `scenario_summary.csv` |
| H 新6V/AiDj 不入聚合 | **PASS**（所有 summary `src=8 isolated=2`，无两条源记录） | 全部日志 |
| I 玩偶/视界/光影正常 | **PASS（视界本轮 0 命中）**：玩偶 hasResults 438 ms n=1、光影 hasResults 2502 ms n=1、视界 empty 572 ms | `H_isolated.log` |
| J Dm84/海绵观察不被误判 | **PASS**（Dm84 empty 1325 ms、海绵 empty 590 ms，均正常状态、未标隔离） | `H_isolated.log` |
| K 夸克与玩偶播放链路 | **PASS**：`detail[玩偶] ids=[/voddetail/134272.html] -> 459B`、`PAN share found: https://pan.quark.cn/s/837282a2e849`、`QUARK share … files=75 first=6.mp4`，点「立即观看」仍弹夸克授权二维码（**未确认授权**） | `K_wogg_detail.log`、`K_wogg_player_entry.log`、`K_wogg_detail.png`、`K_wogg_source_sheet.png`、`K_wogg_player_entry.png` |

未测试/限制：

- `A_try3.log` 与早前 `H_isolated.log` 抓到 0 行（该轮点击未触发搜索），已丢弃并在本文说明，不当作结果。
- quickSearch 仍无法从 UI 触发（与 P2-05-R1 结论一致），本阶段不涉及。
- 探针与前台并行的完整矩阵（原 A–J 十场景里"搜索中探针进下一阶段"）沿用 P2-05 的 10 轮数据，本阶段未重跑全部十场景。

---

## 10. 保护范围声明

`git status` 显示本阶段只改 7 个文件（见 §2）。逐项对照禁用清单：

| 禁改项 | 状态 |
| --- | --- |
| QuarkTvAuth / `_playQuark*` / `pan_identity.dart` / Token 刷新 | **未改**（`git status` 无相关路径） |
| 网盘身份与历史键 | **未改** |
| FongMi 播放内核 / 播放器 UI | **未改** |
| 折叠屏导航 | **未改** |
| TMDB | **未改** |
| 站源 JAR / JS / ext / Cookie / 订阅内容 | **未改**（未写 assets、未改订阅 JSON） |
| `SpiderTaskScheduler` 结构 | **未重构**（只加 abandoned 状态与 busy 分支，仍单队列 + 按 key 串行 + 前后台优先级） |
| 聚合白名单 | **未改**（`kAggregateFirstBatch` 原样，隔离走独立 `kAggregateQualityIsolated`） |

---

## 11. 交付清单

- 代码：`SpiderTaskScheduler.java`、`CatVodEngine.java`、`aggregate_search_coordinator.dart`、`catvod_providers.dart`、`search_view.dart`、两个测试文件。
- 证据：`docs/evidence/source_p2_05_r2/`
  - 日志：`A_try1.log`、`A_try2.log`、`A_try3.log`、`B_reuse.log`、`F_rapid_switch.log`、`H_isolated.log`、`tail_snapshot.log`、`K_wogg_detail.log`、`K_wogg_player_entry.log`
  - 表格：`scenario_summary.csv`、`per_source.csv`、`concurrency_check.txt`、`dm84_stats_recheck.txt`
  - 截图：`ui_search.png`、`ui_cleared.png`、`ui_after_A2.png`、`ui_chips_ready.png`、`ui_nav_check.png`、`H_results.png`、`K_source_sheet.png`、`K_wogg_detail.png`、`K_wogg_player_entry.png`
  - 脚本：`tools/recheck_dm84_stats.py`、`tools/parse_r2_evidence.py`、`tools/run_device_r2.ps1`
- APK：`17,015,471 B / 993228BB3E178D8C3F256BBA0372FB033EAF9030E4C19F414CBC3E6D77D0DA2A`

完成后停止，不进入 P2-06，等待人工审核。
