# SOURCE-P3-1 全站源聚合搜索（实现报告）

- 日期：2026-11-11
- 基线：`main @ c9bf78e`（P2-10 文档提交，代码 `fc28d6a`）
- 产物：代码提交 + 文档提交 + 单测 + 真机证据 + APK SHA256；本报告只描述已落地实现，不含计划性内容。

---

## 1. 结论摘要

| 项 | 结果 |
| --- | --- |
| 聚合搜索入口 | 复用现有搜索页（`lib/ui/search/search_view.dart`），未新增页面 |
| 站源覆盖 | 配置 48 站 / 启用 47 站 → `searchable=1` 的 **30 站全部参与**（不再使用 8–10 站白名单） |
| 单次真实请求 | 冷启动首轮 `AGG plan src=30` 且 `AGG request` **30 条**（每个站源各一条，可核对） |
| 并发/预算 | 6 并发、单源 20 s、整体 45 s，对齐 Java `SpiderTaskScheduler(6,1)` 与 10 s×2 段前台预算 |
| 去重 | 保守：同名且年份相同才合并；缺年份仅在本源内合并，跨源保留；同名不同年份一律分开 |
| 部分结果 | `Stream<SearchSession>` 增量帧，先到先显示；状态行显示「已完成 x/y」与各态计数 |
| 详情/播放 | 点结果 → 选来源（多来源时）→ 原站源详情 → 选集 → 现有播放器链路，未改动播放器与代理 |
| 真机验收 | 3 个关键词（naruto / 黑色五叶草 第二季 / 尚公主（臻彩））+ 3 个不同站源详情 + 选集切集播放 |
| APK | `17,130,931 B` / `739FDB6D2C72951DFCB6559DF20B2B304CA17CD38C94BD6C19021D147EF133AB` |

---

## 2. 基线

- `git rev-parse HEAD` = `c9bf78e2d0197c80bf836a1b8623cb57e839ca65`，分支 `main`，`git status --porcelain` 为空。
- 装机基线 APK：`17,127,359 B / EF92640A…6267`（P2-10 最终版），设备 `lastUpdateTime=2026-11-11 19:30:04`。
- 设备：SM-W9025 / Android 15 / `versionName=0.1.0`。

---

## 3. 改动清单

| 文件 | 变更 | 说明 |
| --- | --- | --- |
| `lib/providers/catvod_providers.dart` | +18/−14 | `aggregateSourcesProvider` 改为「配置里所有 `canSearch` 站源」；`kAggregateFirstBatch`/`kAggregateQualityIsolated` 保留为历史对照常量，不再参与过滤；网盘类站源标记 `requiresLogin` |
| `lib/catvod/aggregate_search_coordinator.dart` | +34/−8 | 默认 `concurrency=6` / `perSourceTimeout=20s` / `overallBudget=45s`；新增 `settledCount`；`statusSummary` 未完成时前缀「已完成 x/y」；`groupAggregateHits` 保守去重；首帧打印 `AGG plan` |
| `lib/ui/search/search_view.dart` | +65/−15 | 默认「全部」视图（去重分组、`全部 N` chip、副标题显示年份+来源、多来源走来源选择）；分组按 `title`→`year` 稳定排序 |
| `test/aggregate_search_coordinator_test.dart` | +17/−2 | 补年份以匹配新去重规则；新增「缺年份跨站源不合并」用例 |
| `test/aggregate_search_coverage_test.dart`（新增） | +? | 5 例：30 站全参与、非 searchable 排除、质量隔离站恢复参与、网盘 requiresLogin、默认参数与「已完成 x/y」 |

未改动：`android/`（Java/Kotlin 站源运行时、调度器）、`pubspec.yaml`、`spider/`、健康度与配置指纹实现、播放器/代理、主题与导航。

---

## 4. 48 站 → 30 源接入

设备冷启动日志（20:13）：

```
AGG config ver=fp2:caa8f739… content=… enabled=… sites=48 enabled_sites=47 changed=initial
AGG plan   sid=1 kw=naruto src=30 conc=6 per_src_ms=20000 overall_ms=45000 ver=fp2:caa8f739…
AGG request sid=1 src=Dm84 kw=naruto budget_ms=20000   （同形共 30 条）
```

口径：

- **48**：订阅配置里的站源总数。
- **47**：`enabled` 站点数（1 站被配置停用，既有行为）。
- **30**：`searchable == 1`（`Site.canSearch`）的站源数，全部进入本轮聚合。
- **18**：`searchable != 1`，按站源自身声明不提供关键词搜索（直播/网盘/纯浏览类），**不是**本轮排除，也不是"不支持"结论。

健康度是既有逻辑，未改动：连续 3 次真实故障（超时/异常）后该源进入 `unhealthy`，在冷却窗口内不发请求，状态记为「暂时不可用」。真机连续多轮搜索后出现 `unhealthy=10`，属于该既有门控生效（见 §7 N2），与 P3-1 白名单无关。

---

## 5. 聚合流程

1. `searchSessionProvider(keyword)` → `aggregateSourcesProvider` 取 30 个源 → `AggregateSearchCoordinator.run()`。
2. worker 池 6 并发调用 `CatVodRepository.search(siteKey, keyword, quick:true)`（Java 侧 `CatVodEngine.search`，空结果且 quick 时会再试一次，单源最坏 ~20 s）。
3. 每源独立 `Completer` + `Future.timeout(20s)`：`TimeoutException` → `timeout`，`PlatformException` → `failed`，鉴权类 → `needsAuth`，空列表 → `empty`，有结果 → `hasResults`。
4. `overallBudget=45s` 到点即收口，未完成源标记 `timeout`，已到结果照常展示（部分结果先返回）。
5. 每次源状态变化都发一帧 `SearchSession`，UI 立刻刷新状态行与海报墙。

`AGG` 日志（可复现核对）：`AGG plan`（首帧计划）、`AGG request`（每源一条请求记录）、`AGG search`（每源耗时/状态/命中数）、`AGG summary`（收口汇总）、`AGG detail`（详情打开结果）、`AGG health`（健康度变更）。

---

## 6. 去重与来源展示

- 归一化：`normalizeTitleKey` 去空白/书名号并小写。
- 合并条件：**标题相同 且 年份相同**；年份缺失时只允许在本源内合并（同源同名片可能分季），跨源一律保留独立结果 → 满足「同名不同年份、不同版本不误合并；不确定时保留」。
- 「全部」视图：每个分组展示一次，角标 `N 源`；副标题为「年份 · 来源站源」（≤2 源全列，>2 源显示前两个 + `等 N 源`）；点击多来源先弹来源选择，单来源直接进详情。
- 分组按 `title` → `year` 排序，同名不同年份的条目相邻显示，避免看起来像重复卡。

真机样本（`ui_search_all_jiaolong.png`，关键词「黑色五叶草 第二季」）：同一部番在 3 个站源上给出不同年份/不同缺省，按上述规则呈现为 3 张同名卡（各带年份与来源）。这是**刻意保留**，不是去重失败；把它们合并才违反「不同年份不能误合并」。

---

## 7. 真机验收

设备：SM-W9025（1856×2160），APK `739FDB6D…F133AB`，装机 `lastUpdateTime=2026-11-11 20:12:32`。

### 7.1 三个关键词（每轮均为 30 源参与）

| 关键词 | sid | src | request | hit | empty | fail | busy | auth | unhealthy | 命中数 | 耗时 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| naruto | 1 | 30 | 30 | 4 | 11 | 14 | 0 | 1 | 0 | 25 | 33,136 ms |
| 黑色五叶草 第二季 | 2 | 30 | 30 | 4 | 12 | 9 | 2 | 3 | 0 | 13 | 19,143 ms |
| 尚公主（臻彩） | 3 | 30 | 30 | 1 | 12 | 11 | 1 | 5 | 0 | 1 | 22,108 ms |

- 「request=30」证明**多个站源确实收到搜索请求**，而不是只调一个源（`p31_logcat_kw_*.log` 内 `AGG request` 逐源可见）。
- 三个词分别覆盖：高命中、需要鉴权的源多、近乎空结果；空结果页会解释「几条源忙 / 几条暂时不可用 / 不代表这些源没有这部片」。

### 7.2 三个不同站源的真实详情

| 站源 | 结果 | 详情证据 |
| --- | --- | --- |
| 视界（界面标注「茉莉｜多线」） | `AGG detail sid=视界 vod=68133 ok=true` | 电影《火影忍者剧场版：忍者之路》2012，导演/主演/剧情齐全（`ui_detail_moli.png`） |
| 玩偶 | `AGG detail sid=玩偶 vod=/voddetail/95997.html ok=true` | 《火影忍者：忍者之路（普通话版）》，标注【玩偶哥哥】（`ui_detail_wanou.png`） |
| 巴士（Dm84） | `AGG detail sid=Dm84 vod=94.html ok=true` | 番剧《火影忍者》2002，播放线路 1/2/3（578/720/720 集）（`ui_detail_bus.png`） |

### 7.3 选集与真实播放

- 线路 1 共 578 集，剧集列表完整（`ui_episodes_bus.png`、`ui_detail_bus_episodes.png`）。
- 第 1 集：`PLAY probe ltshwy.gtimg.com status=206 type=video/mp4`，`PLAYER init ok dur=0:23:24.608 size=1280x720`（`ui_play_bus.png`）。
- 切到第 02 集：`PLAYER page create site=Dm84 flag=线路1`，`PLAY probe cibn-edge-5g.1ljx.com status=200`，`PLAYER init ok dur=0:23:28.149 size=1920x1080`（`ui_play_ep02.png`）。
- 播放链路未改动：详情 → 选集 → `PlayerView` → 现有代理/播放器。

---

## 8. 测试

| 命令 | 结果 |
| --- | --- |
| `flutter test test\aggregate_search_coverage_test.dart` | 5 passed |
| `flutter test test\aggregate_search_coordinator_test.dart test\isolation_guardrail_test.dart test\source_health_e2e_test.dart` | 全绿 |
| `flutter test`（全量） | **289 passed / 3 failed** |
| `flutter analyze lib test` | 172 issues，全部为既有 info/warning，**0 error** |
| `flutter analyze`（改动 4 文件 + 新测试） | No issues found |

3 个失败全部与本次改动无关：

1. `test/app_smoke_test.dart`：`WebViewPlatform.instance` 未注入（基线即失败）。
2. `test/source_health_test.dart`「连续 3 次真实超时」：`canParticipate` 走 `DateTime.now()`，测试固定基准 `2026-11-10T12:02Z`，本轮运行时已过 24 h 冷却窗口 → 断言 `canParticipate=false` 变成 `true`。
3. `test/source_health_persistence_test.dart` 26)：同一根因（`store.canParticipate('Dm84')` 用真实时钟）。

实测时钟证据：`2026-11-11T12:14:50Z − 2026-11-10T12:02:00Z = 24.21 h > kHealthHalfOpenAfter(24 h)`。属**既有测试的日期脆弱性**，非 P3-1 引入；未改动这些测试（超出本任务边界），列入 §9 N1。

---

## 9. 风险与未改动项

- **N1（既有）**：两个健康度测试依赖真实时钟，跨过 24 h 后会失败；建议后续给 `canParticipate` 注入 clock。
- **N2（既有）**：健康度门控在连续多轮全站搜索后会把 10 个源判为 `unhealthy` 并跳过请求（`AGG summary unhealthy=10`、`AGG request` 只剩 20 条）。这是既有降级策略，冷却后可恢复；P3-1 没有放宽它，也没有改动阈值。
- **N3（既有）**：多来源选择弹窗会显示网盘分享链接原文（`https://pan.quark.cn/s/…`）。P3-1 未改该弹窗；建议后续按 P2-08A4/A5 的口径改为「host + id.len」。
- **N4（既有）**：部分站源搜索返回 `PlatformException`（超时/解析失败），已按源隔离并计入 `failed`，不影响其他源。

---

## 10. 保护范围与状态

```
git diff --stat c9bf78e..HEAD -- android pubspec.yaml spider
（应为空）
```

- 生产站源配置、健康度、配置指纹、`SpiderTaskScheduler`、播放器与代理：零改动。
- 合入文件：`lib/providers/catvod_providers.dart`、`lib/catvod/aggregate_search_coordinator.dart`、`lib/ui/search/search_view.dart`、`test/aggregate_search_coordinator_test.dart`、`test/aggregate_search_coverage_test.dart`（新增）。

---

## 11. 证据清单（`docs/evidence/source_p3_1/`）

| 文件 | 内容 |
| --- | --- |
| `p31_run_summary.txt` | 三个关键词的 plan/summary 统计、三站详情、两段播放 |
| `p31_logcat_kw_naruto.log` | 冷启动首轮全量 `AGG` 日志（30 条 request） |
| `p31_logcat_kw_jiaolong.log` | 「黑色五叶草 第二季」运行日志 |
| `p31_logcat_kw_shanggongzhu.log` | 「尚公主（臻彩）」运行日志 |
| `p31_logcat_final_naruto.log` | 最终构建复验（含 `AGG config sites=48`） |
| `ui_search_all_naruto.png` / `ui_search_all_naruto2.png` | 「全部」去重视图 + 源 chip |
| `ui_search_all_jiaolong.png` | 同名不同年份的三个分组（保守去重示例） |
| `ui_search_all_shanggongzhu.png` | 近空结果视图 |
| `ui_search_final_naruto.png` | 最终构建复验截图 |
| `ui_detail_moli.png` / `ui_detail_wanou.png` / `ui_detail_bus.png` | 三个不同站源的真实详情 |
| `ui_detail_bus_episodes.png` / `ui_episodes_bus.png` | 线路 1 剧集列表（578 集） |
| `ui_play_bus.png` / `ui_play_ep02.png` | 第 1 集与第 02 集真实播放 |

日志与截图均未包含 Cookie、Authorization、分享码、签名参数与完整播放 URL。
