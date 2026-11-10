# SOURCE-P2-05｜聚合搜索准入回归与来源上下文验收

本阶段为**有限范围回归 + 只读取证**：不扩白名单、不接 48 源、不重构搜索架构、不改生产代码。
所有数据来自真机（SM-W9025 / Android 15 / 内屏 1856×2160）实测日志与截图，原始日志见
`docs/evidence/source_p2_05/`。

---

## 1. 基线与范围核对

| 项目 | 期望（任务书） | 实测 | 结论 |
| --- | --- | --- | --- |
| 调度修复代码 | `a59f859` | 在当前链 | PASS |
| P2-03 文档 | `bacba34` | 在当前链 | PASS |
| P2-04 原审计 | `3c1a7e6` | 在当前链 | PASS |
| P2-04-R1 最终提交 | `9dbf3d1` | `HEAD=9dbf3d1180cf8deee68bd027260540691c1e4227` | PASS |
| 聚合搜索实现 | `d0655b4` | 在当前链（`lib/catvod/aggregate_*` 未改） | PASS |
| 工作区 | clean | `git status --porcelain` 空 | PASS |
| APK | 需核对 SHA256 | 17,013,535 B / `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85` | PASS（与 P2-03 同一包） |
| 设备 | — | `RFCX61NMQQM`，`versionName=0.1.0`，`lastUpdateTime=2026-11-09 22:20:41` | — |

**本阶段未重建 APK**（任务书要求未经批准不得重建），因此 APK 与 P2-03/P2-04 完全一致，
SHA256 无变化；下文所有回归数据即在该包上采集。

### 1.1 参与面事实（代码）

- 白名单 `kAggregateFirstBatch`（`lib/providers/catvod_providers.dart:234-247`）共 12 个 key：
  玩偶、Dm84、海绵、视界、新6V、多多、MTV1、吃瓜、AiDj、奶酪、光影、dr_兔小贝。
- `aggregateSourcesProvider`（同文件 `:250-260`）把它与 `searchableSitesProvider` 求交，
  实测参与 **8 源**：玩偶、Dm84、海绵、视界、新6V、AiDj、奶酪、光影
  （多多、MTV1、吃瓜、dr_兔小贝 不满足 `searchable=1` 或被禁用，未参与）。
- 搜索调用链：`AggregateSearchCoordinator` → `CatVodRepository.search(siteKey, keyword)`
  （`lib/catvod/catvod_repository.dart:766`）→ `MethodChannel.search(siteKey, keyword, quick)`。
  **`quick` 默认 `false`**，协调器未传该参数 → 本阶段全部为**全量（normal）搜索**，
  `quickSearch` 路径未被调用。原生侧 `CatVodEngine.search(key, keyword, false)`
  只调用一次 `searchContent(keyword, false)`，预算 25 s（`android/catvod/.../CatVodEngine.java`）。

---

## 2. 8 源准入状态表

| 站源 key | 名称 | searchable | 在白名单 | 参与聚合 | 本轮状态 | 依据 |
| --- | --- | --- | --- | --- | --- | --- |
| 玩偶 | 👽玩偶哥哥┃4K弹幕 | 1 | 是 | 是 | hasResults（4/4 轮有命中） | `AGG search ... dur=414~477ms status=hasResults n=1` |
| 视界 | 🌸茉莉┃多线 | 1 | 是 | 是 | hasResults（4/4 轮有命中） | `dur=347~504ms status=hasResults n=1~2` |
| 光影 | 🌞光影┃不卡 | 1 | 是 | 是 | hasResults / empty 交替 | `n=1 2296ms` vs `empty 1810~1902ms` |
| 奶酪 | 🧀奶酪┃秒播 | 1 | 是 | 是 | empty（3/3 轮 0 条） | `empty 306~467ms n=0` |
| Dm84 | 🚌巴士┃动漫 | 1 | 是 | 是 | hasResults（多轮命中，偶有 empty） | `n=1 466~486ms` |
| 海绵 | 🐬海绵┃不卡 | 1 | 是 | 是 | hasResults / empty 交替 | `n=1 625ms` / `empty 490~531ms` |
| 新6V | 🧲新6V┃磁力 | 1 | 是 | 是 | failed（PlatformException） | `failed 1613~1780ms err=PlatformException` |
| AiDj | ❤️AI剧┃弹幕 | 1 | 是 | 是 | failed（PlatformException） | `failed 171~203ms err=PlatformException` |

未参与（白名单内但不满足 `searchable=1`/被禁用）：多多、MTV1、吃瓜、dr_兔小贝 → 状态 `notParticipating`，
在 UI 上是「未参与」，不是「无结果」。

---

## 3. A 类 4 源完整搜索回归

**配置版本**：全部会话 `ver=497e334e`（见第 7 节，为 47 站有效集合）。

| 站源 | 关键词 | quick | normal | 返回条数 | 耗时 | 原始 vodId | sourceKey 正确 | 异常/空 | 点击回源 | 详情解析 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 玩偶 | 黑色五叶草 第二季 | 未调用 | 已调用 | 1 | 414 ms | `/voddetail/132147.html` | 是 | 无 | 是 | PASS（854 B，`vod_name=黑色五叶草 第二季`，`vod_remarks=更新至第6集`） |
| 玩偶 | 黑色五叶草（sid6/8/10） | 未调用 | 已调用 | 1 | 417 / 477 ms | `/voddetail/…` | 是 | 无 | 未逐轮点击 | 同上路径式 ID 原样 |
| 视界 | 黑色五叶草 第二季 | 未调用 | 已调用 | 2 | 504 ms | `93964` | 是 | 无 | 是（另一轮） | PASS（1,105 B，`vod_id=53693`、`vod_name=与弩哥同骑第二季`） |
| 视界 | 救下蛟龙我坐拥整片大海 | 未调用 | 已调用 | 1 | 347 ms | 数字 ID | 是 | 无 | 未点击 | — |
| 光影 | 救下蛟龙我坐拥整片大海 | 未调用 | 已调用 | 1 | 2,296 ms | 数字 ID | 是 | 慢（≈2.3 s） | 未点击 | — |
| 光影 | 黑色五叶草 第二季 | 未调用 | 已调用 | 0 | 1,837 ms | — | — | empty | — | — |
| 奶酪 | 黑色五叶草 第二季 / 救下蛟龙 | 未调用 | 已调用 | 0 | 306~467 ms | — | — | empty | — | — |

**玩偶播放阶段**：因夸克授权未确认（P2-04 记录 `GET /oauth/code http=400 errno=11003 用户未确认授权`），
本阶段**未尝试播放**，状态记为 **NOT_TESTED**，不得标 PASS。

---

## 4. B 类 4 源认证与参与状态

设备侧只读取证（不修改账号、不清理 Cookie、不重新授权）：

- `quark_tv_auth.xml` 仅含 `device_id` 一项，**没有 token / cookie 字段** → 夸克侧为**未登录**状态。
- UC / YpanSo / BpanSo / MDrive 均不在 `kAggregateFirstBatch` 白名单内，
  `aggregateSourcesProvider` 不会产出对应 `SourceDescriptor` → **未参与聚合搜索**
  （`AGG summary src=8` 每轮均只含 8 源，从未出现这四个 key）。

| 站源 | ext | 认证状态 | 搜索参与 | 结论 |
| --- | --- | --- | --- | --- |
| UC | `{Cloud-drive}` | 未登录（无夸克 token；仅 device_id） | 不参与（不在白名单） | 状态 1 + 状态 5 |
| YpanSo | `{Cloud-drive}` | 未登录 | 不参与 | 状态 1 + 状态 5 |
| BpanSo | `{Cloud-drive}` | 未登录 | 不参与 | 状态 1 + 状态 5 |
| MDrive | `{Cloud-drive}` | 未登录 | 不参与 | 状态 1 + 状态 5 |

补充说明：按 P2-04/P2-04-R1 的结论，这 4 个源 `homeContent` 返回「我的云盘」类空列表属设计行为，
**ext 存在 `Cloud-drive` 不等于认证成功**，本阶段也未把它当作「站源损坏」。
「已登录但认证失效 / 已登录且有效」两种状态本轮**无法观测**（无登录态），记 NOT_TESTED，不做推断。

---

## 5. 来源身份与详情回源证据

### 5.1 跨站同名分组（关键词一：黑色五叶草 第二季）

`sid=12/13`：`hit=3 empty=3 timeout=0 fail=2 n=4`，结果页首张海报角标 **「3 源」**（`results_black_clover.png`）。
点击后弹出「黑色五叶草 第二季 · 3 个来源」（`source_sheet.png`）：

| 顺序 | 来源 | 详情标识 | 说明 |
| --- | --- | --- | --- |
| 1 | 玩偶哥哥┃4K弹幕 | `动漫 · /voddetail/132147.html` | **路径式 vodId 原样保留** |
| 2 | 茉莉┃多线（视界） | `更新至06集 · 93964` | 数字 ID |
| 3 | 巴士┃动漫（Dm84） | `第6话 · 6287.html` | 带后缀的路径式 ID |

点击来源 1 后日志：`detail[玩偶] ids=[/voddetail/132147.html] -> 854B`，
返回 `vod_name=黑色五叶草 第二季`、`vod_remarks=更新至第6集`、`vod_year=2026`
→ **回源到正确的 Spider，且使用该来源自己的原始 vodId**（未被其它来源覆盖）。

### 5.2 跨站同名分组（关键词二：走马上任）

`sid=15`：`hit=5 empty=1 timeout=0 fail=2 n=11`，结果页（`results_zouma.png`）出现
「走马上任」角标 **3 源**、两个「奥德赛 HD中字」分别 **2 源 / 3 源**。

选中「走马上任」来源表第 2 项后日志：`detail[海绵] ids=[175331] -> 1624B`，
返回 `vod_name=走马上任`、`vod_pic=http://wim.xzjykj.com/...`、`vod_play_from=秒播`、
`vod_play_url=1$4662129@@@…` → 同一条聚合结果，换源即换 Spider 与 vodId。

### 5.3 不同源相同 vodId 不互相覆盖

- 身份定义为 `'$sourceKey|$vodId'`（`lib/catvod/aggregate_models.dart:31`），
  `identity` 天然带来源前缀，不同源的同名/同数字 ID 不会碰撞。
- 实证：同一作品三个来源分别落到 `/voddetail/132147.html`（玩偶）、`93964`（视界）、`6287.html`（Dm84），
  `detail[...]` 日志各按自己的 Spider 请求，未出现串源。

### 5.4 详情返回后上下文保持

从 `detail[海绵] ids=[175331]` 详情页按 BACK：结果页仍为「走马上任」，
来源筛选仍停在「茉莉｜多线 6」、统计行仍为「5 源有结果 · 1 无结果 · 2 失败」
（`back_to_results_context.png`）→ 关键词与来源上下文未丢失。

---

## 6. 去重与多来源保留

- 分组逻辑 `groupAggregateHits`（`lib/catvod/aggregate_search_coordinator.dart:191`）按
  「归一化标题|年份」归并（`normalizeTitleKey` `:179`），组内**保留全部来源**，仅影响展示。
- 实证：「黑色五叶草 第二季」4 条命中（视界 2 + 玩偶 1 + Dm84 1）合并为 **1 张海报 + 3 个来源**；
  「走马上任」11 条命中合并为多张海报，其中首张 3 源、其余 2~3 源。
- 未合并的反例（防御性）：`救下蛟龙我坐拥整片大海`（`sid=14`）三个来源各 1 条，
  结果页只有 1 张海报且**无「N 源」角标** → 说明三者标题/年份不完全一致，未强行合并（正确行为）。
- 观察到同一作品可能拆成两个分组：「奥德赛 HD中字」出现 2 源与 3 源两组（`results_zouma.png`），
  疑为年份/标题差异导致，未改动去重规则，仅记录（见第 9 节）。

---

## 7. 配置版本隔离

| 项 | 值 | 依据 |
| --- | --- | --- |
| 设备端 `configVersion` | `497e334e` | 15 次会话（sid=1~15）全部相同 |
| 宿主按 48 站复算 | `60775829` | `docs/evidence/source_p2_04_r1/config_version_inputs/trace.txt` |
| 差异根因 | 设备禁用了 `seed`（`flutter.site_disabled=["seed"]`），版本按**有效 47 站**计算 | `docs/SOURCE_P2_04_R1_REVIEW.md` §3 |
| 47 站复算 | `497e334e`（与设备一致） | 同上 |

结论：47 站与 48 站不会得到同一个版本号，配置集合不同即版本不同（本阶段未改动订阅，
因此版本在整个回归中保持恒定，符合预期）。

`isHitStale`（`lib/catvod/aggregate_search_coordinator.dart:213`）用 `configVersion != 当前` 判定陈旧；
本轮版本恒定，设备侧未触发 stale（不强制造配置变更）；该路径由单测覆盖
（`test/aggregate_search_coordinator_test.dart`「订阅版本失效」用例）。

### 7.1 旧会话不覆盖新会话

- 15 次搜索的 `sid` 严格递增（1→15），每次 `AGG summary` 只包含当前关键词，
  从未出现「上一关键词的结果被写进新会话」。
- 会话隔离实现：`searchSessionProvider` 为 `StreamProvider.autoDispose.family(keyword)`，
  关键词变化即新实例，旧会话流被丢弃（`lib/providers/catvod_providers.dart:271+`）。
- 连续快速提交验证：r1~r3 三条会话间隔约 21 s（含探针并行），`kw` 交替切换，
  每条 summary 的 `hit/empty/timeout/fail` 均只对应自己的关键词。

---

## 8. 十轮稳定性数据

10 轮真机回归（`docs/evidence/source_p2_05/rounds_10.log`，每轮 dump 后清空缓冲区）：

| 轮 | sid | 关键词 | 参与源 | 有结果 | 无结果 | 超时 | 失败 | 命中条数 | 会话耗时 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 1 | 救下蛟龙我坐拥整片大海 | 8 | 2 | 3 | 1 | 2 | 2 | 9,861 ms |
| 2 | 2 | 黑色五叶草 第二季 | 8 | 2 | 3 | 1 | 2 | 2 | 9,439 ms |
| 3 | 3 | 救下蛟龙我坐拥整片大海 | 8 | 2 | 3 | 1 | 2 | 2 | 9,496 ms |
| 4 | 4 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 2 | 4 | 6,703 ms |
| 5 | 5 | 救下蛟龙我坐拥整片大海 | 8 | 2 | 4 | 0 | 2 | 2 | 2,251 ms |
| 6 | 6 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 2 | 3 | 1,902 ms |
| 7 | 7 | 救下蛟龙我坐拥整片大海 | 8 | 3 | 3 | 0 | 2 | 11 | 2,150 ms |
| 8 | 8 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 2 | 3 | 1,766 ms |
| 9 | 9 | 救下蛟龙我坐拥整片大海 | 8 | 2 | 4 | 0 | 2 | 2 | 2,228 ms |
| 10 | 10 | 黑色五叶草 第二季 | 8 | 3 | 3 | 0 | 2 | 3 | 1,810 ms |

- 最大耗时 **9,861 ms**（r1）；探针并行期 r1~r3 均 ≈9.4~9.9 s 且有 1 源超时；
  探针结束后 r5~r10 稳定在 **1.77~2.25 s**，无超时源。
- 「失败」恒为 2 源（AiDj、新6V，`PlatformException`），与轮次/探针无关。
- 另有对照会话：`sid=11`（救下蛟龙，视界/玩偶/光影 命中）、`sid=12/13`（黑色五叶草，3 源）、
  `sid=14`（救下蛟龙，1 海报）、`sid=15`（走马上任，5 源有结果）。
- 逐源明细见 `rounds_per_source.csv`（每轮每源 status/dur_ms/n），会话汇总见 `rounds_summary.csv`。

### 8.1 调度器指标（同一窗口）

| 指标 | 值 |
| --- | --- |
| `SPIDER start` 总数 | 262（前台 161 / 后台 101） |
| `SPIDER yield` | 25（后台探针为前台让路） |
| `SPIDER timeout` | 16（后台 13 + 前台 3） |
| `orphan_done` | 16（与 timeout 一一对应） |
| 前台调用等待 | n=161，min 0 ms，avg 598 ms，max 28,813 ms |
| 后台调用等待 | n=101，min 0 ms，avg 4,491 ms，max 95,579 ms |
| 收尾快照 | `fg=0 bg=0 running=0 running_bg=0 bg_limit=1 keys=[] bg_cancelled=false` |

- 同 key 串行：日志中未出现同一 key 的并发 `start`。
- 前台 3 次超时全部是 **Dm84**（`fg wait≈25001ms budget=25`），对应 r1~r3 的 `timeout=1`；
  Dart 侧单源 9 s 预算先到期，故用户侧只看到「1 源超时」，而原生线程继续跑到 25 s 后放弃等待并置 `orphan=1`。
- 收尾 `keys=[]` 表示没有 key 被永久占用，调度器无遗留任务。

---

## 9. 失败、超时与未测试清单

| 类别 | 对象 | 说明 | 状态 |
| --- | --- | --- | --- |
| 持续失败 | AiDj | `PlatformException`，171~203 ms 即失败，10 轮无变化 | failed（未修，属缺陷候选） |
| 持续失败 | 新6V | `PlatformException`，1.6~1.8 s 失败 | failed（同上） |
| 探针期超时 | Dm84 | 仅当后台探针运行时有 3 次前台 25 s 超时；探针结束后 466~486 ms 正常 | PARTIAL |
| 慢源 | 光影 | 1.81~2.30 s，接近 Dart 9 s 预算的 1/4，仍可接受 | PASS（慢） |
| 零命中 | 奶酪 | 3 轮均 empty（0 条） | empty（不代表站源坏） |
| 未测试 | 玩偶播放 | 夸克授权未确认，按任务书不得标 PASS | NOT_TESTED |
| 未测试 | B 类已登录态 | 无登录凭证，无法观测「有效/失效」两态 | NOT_TESTED |
| 未测试 | 版本变更触发 stale | 未改订阅，设备侧未触发；仅单测覆盖 | NOT_TESTED（设备） |
| 待复核 | 奥德赛分组 | 「奥德赛 HD中字」出现 2 源 / 3 源两组，疑标题或年份差异 | 观察项 |
| 待复核 | Dm84 分类 | R1 判 C（`八仙！` 0 命中），本阶段多轮真实命中 | 证据冲突，见 §11 |

---

## 10. APK 与不可变项声明

| 项 | 状态 |
| --- | --- |
| APK | **未重建**，17,013,535 B / `BAC20F3622A351C3D2DC636FB5B3950533A529A1DAF73515DDBAE342CF535E85`（与 P2-03 相同） |
| 生产代码 | **0 改动**（本阶段仅新增 docs 与 evidence） |
| 聚合白名单 | **未变**（仍为 `kAggregateFirstBatch` 12 项、实际参与 8 源） |
| 站源 JAR / JS / ext / Cookie / 订阅 | 未改动 |
| QuarkTvAuth / 夸克 Token / `_playQuark*` / `pan_identity.dart` | 未改动 |
| 播放器 / 导航 / 折叠屏布局 / TMDB | 未改动 |
| `SpiderTaskScheduler` | 未改动 |
| 后台探针 | 随 App 启动自然结束，收尾快照 `keys=[]`，无遗留任务 |

---

## 11. 发现与建议（需人工决定）

1. **Dm84 分类证据冲突**：R1 据单次 `八仙！` 0 命中判 C；本阶段 10 轮中有 6 轮以上真实命中
   （466~486 ms、n=1，且能进入「3 源」分组、详情 `6287.html` 可取）。
   建议人工复核是否把 Dm84 恢复为 A 类；**本阶段未改白名单、未改分类文档**。
2. **两个源持续失败**（AiDj、新6V，`PlatformException`）：属聚合搜索的可用性缺陷（失败隔离正常，
   用户可见「2 失败」）。若需修复，应先按任务书提交缺陷证据与最小修复方案，等待批准。
3. **探针并行期 Dm84 前台 25 s 超时**：调度器已按 key 串行并让后台让路，但该源自身在探针期间
   仍可能超过 25 s；建议后续单独评估「探针期对 Dm84 的调用降级/跳过」是否值得做，
   本阶段不动调度器。
4. **可能的分组拆分**（奥德赛 2 源 / 3 源两组）：需确认是年份差异还是标题归一化不足，
   暂以观察项记录，不改去重规则。

---

## 12. 证据索引

目录：`docs/evidence/source_p2_05/`

| 文件 | 内容 |
| --- | --- |
| `rounds_10.log` | 10 轮原始 logcat（`M3CatVod:V` + `flutter:V`，含 AGG / SPIDER 行） |
| `rounds_summary.csv` | 每轮 sid/关键词/各状态计数/命中数/耗时 |
| `rounds_per_source.csv` | 每轮每源 status/dur_ms/n（8 源 × 10 轮） |
| `rounds_scheduler.txt` | 原始 `SPIDER` 行（starts/timeouts/orphan/yield 原文） |
| `scheduler_metrics.txt` | 调度器指标汇总（逐 key 超时、前后台等待统计、收尾快照） |
| `tools/parse_rounds.py` | 从 `rounds_10.log` 生成上述 CSV/TXT |
| `ui_search_chips.png` | 搜索页与「最近搜索」chip 位置 |
| `results_black_clover.png` | 「黑色五叶草 第二季」结果页（3 源角标） |
| `source_sheet.png` | 「3 个来源」来源表（玩偶路径式 / 视界数字 / 巴士路径式） |
| `detail_from_source_wogg.png` | 选玩偶后的详情页 |
| `results_zouma.png` | 「走马上任」结果页（3 源 / 2 源分组） |
| `source_sheet_zouma.png` | 「走马上任」来源表 |
| `detail_from_source_shijie.png` | 选海绵后的详情页（秒播线路） |
| `back_to_results_context.png` | 详情返回后关键词与来源筛选保持 |
| `results_jiaolong.png` | 单来源未合并样例（无「N 源」角标） |
| `detail_from_aggregate.png` | 聚合命中直接回源详情（与弩哥同骑第二季） |
| `results_multi_source.png` | 多来源结果页（茉莉 2 / 玩偶 1 / 光影 1） |
