# SOURCE-P2-05-R1｜准入名单一致性与性能预算复核

**只读复核**：本阶段未改生产代码、未改白名单、未改任何站源配置、未重建 APK。
所有数字来自真机日志与代码静态审读，证据见 `docs/evidence/source_p2_05_r1/`。

---

## 0. 基线核对

| 项 | 期望 | 实测 | 结论 |
| --- | --- | --- | --- |
| P2-04-R1 提交 | `9dbf3d1` | 在当前链（`HEAD` 的父提交） | PASS |
| P2-05 提交 | `f1f520e` | `HEAD=f1f520ef02e4d73db383e4096f9578c8323301cb` | PASS |
| 工作区 | clean | `git status --porcelain` 空 | PASS |
| APK | `BAC20F36…5E85` | 17,013,535 B / `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85` | PASS（未重建） |
| 设备 | — | SM-W9025 / Android 15 / `0.1.0` / `lastUpdateTime=2026-11-09 22:20:41` | — |
| 证据文件 | P2-05 证据可用 | `docs/evidence/source_p2_05/rounds_10.log` 等 21 个文件齐全 | PASS |

---

## 1. 任务 1：配置白名单 vs 质量准入名单

### 1.1 名单 A：当前配置白名单（代码事实）

`lib/providers/catvod_providers.dart:234-247` 的 `kAggregateFirstBatch` 共 12 个 key，
与 `searchableSitesProvider` 求交后**实际参与 8 源**：
玩偶、视界、光影、奶酪、Dm84、海绵、新6V、AiDj。

### 1.2 名单 B：有充分证据支持的质量准入名单

只有同时满足「本轮真实命中 + 详情回源成功」的源才算：

**玩偶、视界、光影**（3 源）。奶酪按 P2-04-R1 仍是 A 类、P2-04 探针 search PASS，
但 P2-05 三轮 0 命中，本轮**不构成命中证据**，因此列为「A 类但本轮待补证」。

### 1.3 逐站对照

| 站源 | 在白名单 | searchable | 实际参与 | 搜索状态（P2-05/R1） | 真实命中 | 详情回源 | R1 质量分类 | 与质量名单的差距 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 玩偶 | 是 | 1 | 是 | hasResults | 4/4 轮 | PASS（`/voddetail/132147.html` 854 B） | A | 无 |
| 视界 | 是 | 1 | 是 | hasResults | 4/4 轮 | PASS（`53693` 1,105 B） | A | 无 |
| 光影 | 是 | 1 | 是 | mixed（1 命中 / 多轮 empty） | 部分 | NOT_TESTED | A | 慢源 1.8–2.3 s |
| 奶酪 | 是 | 1 | 是 | empty（3/3 轮 0 条） | 本轮 0 | P2-04 通过 | A | 本轮无命中证据 |
| **Dm84** | 是 | 1 | 是 | **mixed：2 次命中 / 6 次 9 s 超时 / 2 次 empty** | 黑叶 2 次 | PASS（`6287.html` 910 B，播放到 206） | **C** | **C 类仍在白名单** |
| **海绵** | 是 | 1 | 是 | mixed | 1 次 | PASS（`175331` 1,624 B） | **C** | **C 类仍在白名单** |
| **新6V** | 是 | 1 | 是 | **failed（PlatformException）** | 0 | NOT_TESTED | **E1** | **E1 类仍在白名单** |
| **AiDj** | 是 | 1 | 是 | **failed（PlatformException）** | 0 | NOT_TESTED | **E1** | **E1 类仍在白名单** |
| 多多 / MTV1 / 吃瓜 / dr_兔小贝 | 白名单内但 searchable=0 | 0 | 否 | notParticipating | — | — | F/C | 未参与（正确） |

### 1.4 差异与用户影响

- **差异：白名单 8 源中有 4 个（Dm84、海绵、新6V、AiDj）低于 A 类**，
  其中 2 个是 E1 确定性异常（新6V `ArrayIndexOutOfBoundsException length=1 index=1`、
  AiDj `Exception: 搜索空响应(检查 deviceId/installId)`，本轮表现为 `PlatformException`）。
- 用户可见影响：
  1. **每轮固定出现「2 失败」**（新6V、AiDj），占 UI 统计行的固定一栏；
  2. **Dm84 高频 9 s 超时**，让「1 超时」成为常态，且成功时又常常 3–6 s 才回；
  3. 海绵时好时坏，令「有结果源数」在 2–3 之间抖动，用户对"到底有没有"缺乏预期；
  4. 白名单把 12 个 key 写死、按 `searchable` 求交，**与 P2-04-R1 的质量分类脱钩**，
     任何新站只要 `searchable=1` 且写了 key 就自动进入（当前设计无质量闸门）。

> 本阶段**不修改白名单**，以上仅为复核结论。

---

## 2. 任务 2：Dm84 C→A 证据复核

### 2.1 调用方式（必须先说清）

- 设备端所有搜索均来自聚合适配器 → `CatVodRepository.search`（`lib/catvod/catvod_repository.dart:766`，`quick` 默认 `false`）
  → 原生 `CatVodEngine.search(key, keyword, false)`（`CatVodEngine.java:900-901`）
  → `spider(key).searchContent(keyword, false)`。
- **quickSearch 未被调用**：UI 无 quick 开关，生产代码只传 `false`。
  原生 `isEmptySearch(first) && quick` 的二次全量重试分支（`CatVodEngine.java:903-909`）在本阶段**不会触发**。
  因此下表的 `quickSearch` 一律 **NOT_TESTED**，`normalSearch` 全部**已调用**。
  把 `quick=false` 的结果写成「quickSearch 通过」是不成立的。

### 2.2 多关键词实测（10 次尝试，4 个不同关键词）

原始日志：`dm84_keywords.log`、`dm84_detail.log`；结构化数据：`dm84_evidence.csv`。

| # | 关键词 | quick | normal | 返回条数 | 耗时 | 状态 | sid |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 走马上任 | NOT_TESTED | 已调用 | 0 | 9,001 ms | timeout | 16 |
| 2 | 黑色五叶草 第二季 | NOT_TESTED | 已调用 | 0 | 9,001 ms | timeout | 17 |
| 3 | 新人教练金软景2 | NOT_TESTED | 已调用 | 0 | 9,000 ms | timeout | 18 |
| 4 | 新人教练金软景2 | NOT_TESTED | 已调用 | 0 | 9,001 ms | timeout | 19 |
| 5 | 黑色五叶草 第二季 | NOT_TESTED | 已调用 | **1** | 6,343 ms | hasResults | 20 |
| 6 | 救下蛟龙我坐拥整片大海 | NOT_TESTED | 已调用 | 0 | 895 ms | empty | 21 |
| 7 | 走马上任 | NOT_TESTED | 已调用 | 0 | 1,525 ms | empty | 22 |
| 8 | 黑色五叶草 第二季 | NOT_TESTED | 已调用 | 0 | 9,001 ms | timeout | 23（同轮截图 `dm84_results.png`，未落在分块日志内） |
| 9 | 救下蛟龙我坐拥整片大海 | NOT_TESTED | 已调用 | 0 | 9,001 ms | timeout | 24 |
| 10 | 走马上任 | NOT_TESTED | 已调用 | 0 | 9,001 ms | timeout | 25 |
| 11 | 黑色五叶草 第二季 | NOT_TESTED | 已调用 | **1** | 2,961 ms | hasResults | 26 |

统计（9 次计入 CSV + 1 次截图轮）：**命中 2 次 / 超时 7 次 / 空 2 次**，
命中率 ≈ 18%，命中只出现在 `黑色五叶草 第二季` 这一个关键词上。

### 2.3 命中轮的原始数据

- **sid=20**：`AGG search sid=20 src=Dm84 dur=6343ms status=hasResults n=1`
- **sid=26**：`AGG search sid=26 src=Dm84 dur=2961ms status=hasResults n=1`（该轮进入来源表并完成详情/播放取证）

### 2.4 详情回源

- 点击「3 个来源」中的第 3 项（巴士┃动漫）后：
  `detail[Dm84] ids=[6287.html] -> 910B`
- 返回字段：`type_name=奇幻,冒险,热血,战斗`、`vod_id=6287.html`（**路径式 ID 原样保留**）、
  `vod_name=黑色五叶草 第二季`、`vod_remarks=第6话`、`vod_year=2026`、`vod_area=日本`、15 位声优列表。
- 详情结构解析：**PASS**（`list[0]` 字段齐全，无空对象、无异常）。
- 返回值仅 910 B，且日志在 438 字符处被引擎截断，**`vod_play_from`/`vod_play_url` 未出现在日志里**，
  线路与选集改由播放页验证（下条）。

### 2.5 线路 / 选集 / 播放 URL（四级分开）

| 级别 | 结果 | 证据 |
| --- | --- | --- |
| 线路与选集存在 | **PASS** | `PLAYER page create site=Dm84 flag=线路1 vod.len=9 ep.len=1 id.len=16` —— 1 条线路（`线路1`）、1 集 |
| PLAY_URL_RETURNED | **PASS** | `player[Dm84] flag=线路1 id=/p/6287-1-6.html` → 473 B（含 header + url） |
| PLAY_URL_RESOLVED | **PASS** | `PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4`；`PLAYER flag=线路1 url.len=142 jx=0 parse=0` |
| PLAYER_PREPARED | **PASS** | `PLAYER init ok dur=0:23:49.828 size=1920x1080` |
| PLAYBACK_STARTED | **PASS** | `PLAYER state[t2s] pos=1616 … playing=true host=groupvideo.photo.qq.com`，截图 `dm84_player.png` 有画面与字幕 |

### 2.6 结论（三选一）

**C：搜索能力存在，但可靠性证据不足。**

理由（全部可复现）：
1. 能力已验证到播放：搜索 → 来源表 → 详情（`6287.html` 910 B）→ 线路1 → mp4（206，1920×1080）→ 实际播放。
2. 但命中率低（2/10 次尝试）、7 次 9 s 超时、且命中只对一个关键词成立；
   在**零后台任务**条件下仍有三次 30 s 级原生调用（`run=30595/33162/30892ms`）。
3. 不满足 A（可靠性证据充分）；也不是 E（没有可重复的确定性异常，全部是延迟/空结果）。
4. 因此**维持 C**，不建议仅凭历史偶发命中恢复 A。

---

## 3. 任务 3：25 秒超时调用链

完整逐行链路（含文件与行号）见 `timeout_callchain.txt`，此处给结论表：

| 环节 | 位置 | 关键值 |
| --- | --- | --- |
| Dart 入口 | `lib/ui/search/search_view.dart` `_submit` → `searchSessionProvider`（`lib/providers/catvod_providers.dart:272-276`） | — |
| 协调器 | `lib/catvod/aggregate_search_coordinator.dart:234` / `:235` / `:353` / `:318` | 单源 9 s、整体 15 s、`search(...).timeout(perSourceTimeout)` |
| 仓储 | `lib/catvod/catvod_repository.dart:766-772` | `quick = false` |
| 通道 | `lib/catvod/catvod_api.dart:84-89` | `invokeMethod('search')` |
| 桥 | `android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt:74-75` | `runAsync` 后台线程 |
| 引擎 | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:900-901`、`:713-716` | `withTimeout(key, true, …, 25)` |
| 调度器 | `android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java:71-81` | `future.get(25s)` → `TimeoutException` → `abandoned=true` → `IllegalStateException("源站 25 秒没有响应…")` |
| 串行约束 | 同文件 `:132-152` `pollRunnableLocked`/`pollFrom` | `runningKeys` 命中则跳过 ⇒ 同 key 下一次调用排队 |
| 完成与孤儿 | 同文件 `:154-179` `execute` | `SPIDER done … orphan=1`，`finally` 才释放 key |

**时间关系**：Dart 9 s 放弃 → 原生 25 s 放弃等待 → 任务 30–33 s 真正结束（`run=30595/33162/30892ms`）
→ 该 key 期间被占用，下一次 Dm84 调用排队 `15,622 / 28,813 / 12,239 ms`。

**预算**：突破 9 s 单源预算（是，原生继续跑）；突破 15 s 整体预算（是，排队时间落在 15 s 之外，
只是用户侧已被看门狗收尾）。

**orphan**：每次 25 s 超时都产生一条 `orphan=1` 记录；`timeouts=16` 与 `orphan_done=16` 完全对应。

**对其他站源的影响**：无。`runningKeys` 只锁同一 key、`backgroundLimit=1` 只限制后台；
实测 r3/r4 中其他源的 fg 等待都在 1 s 内（`SPIDER start key=… prio=fg wait=1ms`）。

---

## 4. 任务 4：探针并行的性能影响

数据：`rounds_performance.csv`、`perf_split.txt`（逐轮把 `rounds_10.log` 按 `### ROUND` 切分后统计）。

| 轮 | 探针 | 前台 n | 前台 avg | 前台 max | 后台 n | 后台 avg | 后台 max | 超时 | orphan |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 并行 | 17 | 289 ms | 833 ms | 2 | 0 ms | 0 ms | 3 | 0 |
| 2 | 空闲 | 15 | 240 ms | 587 ms | 0 | — | — | 3 | 0 |
| 3 | 空闲 | 16 | 1,191 ms | **15,622 ms** | 0 | — | — | 2 | 1 |
| 4 | 空闲 | 17 | 2,223 ms | **28,813 ms** | 0 | — | — | 2 | 2 |
| 5 | 并行 | 16 | 340 ms | 1,038 ms | 23 | 18,177 ms | 95,579 ms | 1 | 8 |
| 6 | 空闲 | 16 | 314 ms | 909 ms | 0 | — | — | 2 | 0 |
| 7 | 并行 | 16 | 331 ms | 865 ms | 9 | 3,140 ms | 14,004 ms | 2 | 4 |
| 8 | 并行 | 16 | 302 ms | 822 ms | 22 | 12 ms | 241 ms | 1 | 0 |
| 9 | 并行 | 16 | 341 ms | 1,015 ms | 45 | 156 ms | 6,998 ms | 0 | 1 |
| 10 | 空闲 | 16 | 306 ms | 842 ms | 0 | — | — | 0 | 0 |

### 4.1 结论

1. **并行期前台并不慢**：探针并行轮（1/5/7/8/9）前台 avg 289–341 ms，与空闲轮一致；
   后台 avg 最高 18,177 ms、max 95,579 ms（`playlist` 等长调用），说明**让路机制生效**
   （`cancelled` 未开、但 `yieldToForeground` + `backgroundLimit=1` 把后台压在一条线程）。
2. **真正拉高前台等待的不是探针**：r3/r4 是"空闲"轮，却出现 15.6 s / 28.8 s 的前台等待，
   原因是**上一轮 Dm84 的 orphan 还在跑**，下一次同 key 调用排队（见 §3）。
3. **前台优先级没有失效**：所有轮次的后台等待都远大于前台；`bg_limit=1` 时前台仍能插队（`yield` 25 次）。
4. **探针停止后性能恢复**：r10（纯空闲）前台 avg 306 ms、max 842 ms、0 超时、0 orphan。
5. **前台超时站源**：P2-05 的 3 次 fg 超时全部是 Dm84；本轮 sweep 在零后台条件下又复现 7 次 Dm84 9 s 超时。

### 4.2 建议（只建议，不改代码）

- **不需要**为了"用户搜索"而整体暂停探针：当前 `backgroundLimit=1 + yieldToForeground + 15 s 让路窗口`
  已把探针压到不干扰前台（并行轮前台 ≈0.3 s）。
- 若还要更保守，可考虑在**搜索会话进行中**调用已存在的 `scheduler.cancelBackground()`
  （只在队列层面取消未开始的探针阶段，不伪造取消已开始的调用），但这是产品取舍，需人工批准。
- 优先处理的不是探针，而是 **Dm84 级的长调用占 key**（见 §5-F1/F2）。

---

## 5. 需要修复的缺陷清单（最小修复建议，未实施）

| 编号 | 缺陷 | 影响 | 最小修复建议 |
| --- | --- | --- | --- |
| F1 | E1 站源仍在聚合白名单（新6V、AiDj） | 每轮固定「2 失败」，占 UI 统计与配额 | 从 `kAggregateFirstBatch` 移除这 2 个 key（改一行集合，不动协调器），或加"仅 A 类可入"的数据驱动闸门 |
| F2 | 同 key 长调用导致后续调用排队 15–29 s | 用户看到该源"超时"，实际是被前一次 orphan 堵住 | 在 `SpiderTaskScheduler.call` 里对"该 key 已有 abandoned 任务在跑"直接快速失败（返回明确错误，不再排队 25 s）；或前台预算从 25 s 降到 ~9 s，与 Dart 对齐 |
| F3 | Dart 9 s 与原生 25 s 不一致 | 原生白跑 16 s，key 被占用更久 | 统一预算（前台 9–10 s），或 Dart 侧把超时源标 `slow` 并在下一轮复用结果 |
| F4 | 白名单与质量分类脱钩 | C/E1 类长期参与，统计噪音 | 用 P2-04-R1 的 class 字段生成白名单（数据驱动），而不是手写 12 个 key |
| F5 | 光影慢（1.8–2.3 s）但可用 | 拉长会话尾延迟 | 观察即可，不建议改预算 |

以上均为**建议**，本阶段未改任何代码。

---

## 6. 停止条件核对

| 条件 | 状态 |
| --- | --- |
| 生产代码零改动 | PASS（`git diff 9dbf3d1..HEAD -- android lib pubspec.yaml test` 为空） |
| 白名单零改动 | PASS（`kAggregateFirstBatch` 未动） |
| 站源 JAR/JS/ext/Cookie/订阅零改动 | PASS |
| QuarkTvAuth / 播放器 / 导航 / 折叠屏 / TMDB 零改动 | PASS（仅观察播放一次，未改） |
| 不重建 APK | PASS（APK SHA 未变） |
| 停止全部后台探针 | PASS（两份 sweep 日志 `bg starts = 0`；最后一轮 `SPIDER done key=海绵 … result=ok`） |
| 调度器无遗留任务 | PASS（`SPIDER snapshot … running=0 keys=[]`；最近日志无 `start` 未配对 `done`） |
| 工作区 clean | PASS（提交后 `git status --porcelain` 空） |
| 只提交本阶段文档与证据 | PASS（提交仅含 `docs/SOURCE_P2_05_R1_REVIEW.md` 与 `docs/evidence/source_p2_05_r1/`） |
| 不进入 P2-06 | PASS（停止，等人工审核） |

---

## 7. 证据索引

目录：`docs/evidence/source_p2_05_r1/`

| 文件 | 内容 |
| --- | --- |
| `baseline.md` | 基线核对（HEAD / clean / APK SHA / 设备） |
| `whitelist_vs_quality.csv` | 8 源 + 4 个未参与源的逐站对照（含 R1 分类与差距） |
| `dm84_keywords.log` | 8 次关键词扫描原始日志（含 `AGG summary` / `SPIDER` 行） |
| `dm84_detail.log` | Dm84 搜索→来源表→详情→播放原始日志 |
| `dm84_evidence.csv` | 10 次尝试的结构化证据（关键词/quick/normal/耗时/状态/条数） |
| `timeout_callchain.txt` | 25 s 超时的完整调用链（Dart → 原生 → 调度器，含行号） |
| `perf_split.txt` / `rounds_performance.csv` | 10 轮逐轮前后台等待、超时、orphan、探针期标注 |
| `ui_chips.png` | 搜索页 chip 布局（用于复现关键词） |
| `dm84_results.png` | 黑色五叶草结果页（含巴士命中轮） |
| `dm84_source_sheet.png` | 「3 个来源」来源表（茉莉 / 玩偶 / 巴士 6287.html） |
| `dm84_detail.png` | 巴士来源详情页 |
| `dm84_player.png` | 播放画面（线路1，mp4 206，已起播） |
| `tools/build_r1_evidence.py` | 从原始日志生成 `dm84_evidence.csv` 与 `rounds_performance.csv` / `perf_split.txt` |

---

## 8. 统计口径更正（SOURCE-P2-05-R2 追加，原文保留）

P2-05-R2 复核原始证据后确认：§2 里「总尝试 10 次 / 命中 2 / 超时 7 / 空 2」把两个分母混写了。

| 口径 | 尝试次数 | 命中 | 超时 | 空结果 | 命中率 |
| --- | --- | --- | --- | --- | --- |
| 归档证据（`dm84_evidence.csv` + `dm84_keywords.log` + `dm84_detail.log`） | 10（sid=16,17,18,19,20,21,22,24,25,26） | 2 | 6 | 2 | 20.0% |
| 含未归档 sid=23（黑色五叶草 第二季，`dur=9001ms status=timeout`，只出现在当轮控制台输出） | 11 | 2 | 7 | 2 | 18.2% |

- 无重复记录：每个 sid 只有一条 `AGG summary` 与一条 `src=Dm84` 记录。
- 不是"一次测试产生多个状态"：sid=23 是另一轮，只是那轮没有把 logcat 落成分块文件。
- 结论不变：Dm84 仍判 **C**（有搜索结果能力但不稳，命中率约 20%）。

复核脚本与输出：`docs/evidence/source_p2_05_r2/tools/recheck_dm84_stats.py`、`docs/evidence/source_p2_05_r2/dm84_stats_recheck.txt`。
