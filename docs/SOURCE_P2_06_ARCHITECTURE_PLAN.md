# SOURCE-P2-06｜全站源聚合搜索与 TMDB 内容融合规划

> 性质：**只读审计 + 架构设计 + 实施拆分**。本阶段不修改任何生产代码、测试、配置、订阅、白名单，不重建 APK，不进入实施批次。
> 证据标注约定：`[代码]` 已有代码证据 ｜ `[真机]` 已有真机日志/截图 ｜ `[静态]` 仅静态推断 ｜ `[未验证]` 尚未验证
> 基线：HEAD `8d98b17`（代码提交 `52f08fd`），工作区 clean。

---

## 0. 基线核对与证据索引

| 项 | 实测值 | 证据 |
| --- | --- | --- |
| HEAD | `8d98b17`（`docs(source): SOURCE-P2-05-R4 …`） | `[代码]` `git log --oneline -3` |
| 代码提交 | `52f08fd`（`feat(search): 隔离名单缺失告警与探针 BUSY 独立状态`） | `[代码]` |
| 工作区 | `git status --porcelain` 为空 | `[代码]` |
| 设备 | SM-W9025（`RFCX61NMQQM`）/ Android 15 / `versionName=0.1.0` | `[真机]` `dumpsys package` |
| 设备安装包 | 17,016,891 B / `6B8D52CC74C16D7403F2720F3069DF1B247C23BE1E5AE31C62D97899E6FCE1CA` | `[真机]` `/data/app/.../base.apk` 的 `sha256sum`，与 R4 交付值逐字节一致 |

本阶段引用的既有证据（均为历史阶段已提交文件）：

| 证据 | 位置 | 覆盖内容 |
| --- | --- | --- |
| P2-04 静态矩阵 | `docs/evidence/source_p2_04/static_sites.csv` | 48 站 key/name/type/api/searchable/quick/ext |
| P2-04 探针矩阵 | `docs/evidence/source_p2_04/live_sites.csv` | 48 站七阶段状态 |
| P2-04 准入分类 | `docs/evidence/source_p2_04/_classes.csv` | A–F 分类与理由 |
| R1 复测对照 | `docs/evidence/source_p2_04_r1/e1_e2_recheck.csv` | 旧/新两轮逐站对照（E1/E2 判定依据） |
| R2 调度与隔离 | `docs/evidence/source_p2_05_r2/*.log` | busy 快速返回、abandoned 生命周期、10 轮会话 |
| R3 差异核查 | `docs/evidence/source_p2_05_r3/probe_diff*.csv` | 48 站探针逐站差异、隔离身份审计 |
| R4 最新探针 | `docs/evidence/source_p2_05_r4/probe_busy_section.log` | `PROBE_SUMMARY tested=48 pass=20 partial=5 blocked=18 fail=5 busy=0 busy_stages=0 elapsed_ms=183014` |
| 本阶段生成 | `docs/evidence/source_p2_06/site_matrix_p2_06.{csv,md}` | 48 站 P2-06 能力矩阵（脚本合并上述来源） |

**重要前提**：本阶段**没有新的真机实验**（任务要求只读、不重建 APK）。凡涉及"当前上游是否可用"的判断，一律标注为「以 R4 那一次探针为准」或 `[未验证]`，不用推理顶替。

---

## 1. 结论摘要

1. 站点能力的天花板不在搜索层，而在**上游可用性**：48 站里只有 4 站（玩偶、视界、光影、奶酪）有「多次真机搜索命中」的充分证据，其中玩偶、视界另有详情回源成功的样本（光影/奶酪的详情样本与播放等级仍为 `[未验证]`）；20 站是特殊用途（直播/音乐/有声/教育/体育/推送），本来就不该进影视搜索。`[真机]`
2. 聚合搜索的**来源身份模型是可用的**：`sourceKey + vodId` 作为 `identity`，跨源同 vodId 不会互相覆盖，去重按「归一化标题 + 年份」分组但保留全部来源。`[代码]` `[真机]`（R2 的 3 源同名分组与逐源回源）
3. 当前真正缺的不是"更多源"，而是**准入机制**：白名单是硬编码 12 个 key，质量隔离是硬编码 2 个 key，没有任何"最近成功时间 / 连续失败 / 自动降级"的持久化状态。`[代码]`
4. TMDB 在这个仓库里**完全不存在**：`git ls-files` 无 `tmdb` 相关文件，`pubspec.yaml` 无 TMDB 依赖（只有 `dio` 可用于 HTTP）。因此 TMDB 是**从零接入**，不是改造。`[代码]`
5. 三个预算（Dart 9 s / 整体 15 s / Java 10 s）目前是**自洽**的：Dart 先到点给 UI 状态，Java 晚 1 s 标 abandoned，整体看门狗 15 s 兜底；但它们都假设"慢源最坏 30 s"，一旦接入更多源，**必须靠准入与并发控制，而不是继续调大预算**。`[代码]` `[真机]`
6. 建议的下一批不是"扩源"，而是 P2-06-1「站源能力模型与准入机制」——它同时解决扩源与降级两个问题，且不触碰播放与 UI。见 §9。

---

## 2. 模块 A：48 站源能力重新盘点

### 2.1 方法（可复现）

`docs/evidence/source_p2_06/tools/build_matrix.py` 只读合并：P2-04 静态配置 + P2-04 探针 + P2-04 分类 + R1 复测对照 + R4 最新探针，输出：

- `docs/evidence/source_p2_06/site_matrix_p2_06.csv`（48 行全字段）
- `docs/evidence/source_p2_06/site_matrix_p2_06.md`（人读表格）
- `docs/evidence/source_p2_06/matrix_summary.txt`（计数）

缺失值一律留空/`UNKNOWN`，不做补值。`[代码]`

### 2.2 层级分布（合计 48）

| 层级 | 数量 | 站点 |
| --- | --- | --- |
| **A 已验证可稳定参与聚合** | **4** | 玩偶、视界、光影、奶酪 |
| **B 需认证后参与** | **5** | UC、YpanSo、BpanSo、MDrive、立播 |
| **C 接口存在但证据不足（观察）** | **5** | Dm84、海绵、比特、荐片、风云 |
| **D 特殊用途，不作普通影视源** | **20** | 直播（alllive、斗鱼js、虎牙js）、体育（看球、吃瓜）、音乐（MTV、MTV1）、有声（有声小说）、教育（高中/小学/初中课堂、少儿教育）、合集（Bili、Biliych）、儿童（dr_兔小贝）、推送（push_agent）、教学（Aid）、回放（多多）、短剧与检索（瓜子、抠搜） |
| **E 运行异常，需修复或隔离** | **14** | YGP、剧圈、文采、厂长、奥特、ZPan、JPan、seed、新6V、点我切源、cc、热播、AiDj、糯米 |
| **F 暂不适配** | **0** | — |

> **为什么 F = 0**：本阶段只读、没有新实验，"永远不适配"需要反证（例如反编译确认没有搜索实现），而 P2-04 已明确"不反编译不确证"。因此不做无证据的 F 判定，全部留在 C/E 观察。`[静态]`

> **一个站点可以同时"有用途冲突"与"运行异常"**：矩阵里 `purpose` 与 `health` 是两列，层级只取一个主分类（优先级 `D > A > B > C > E > F`，见脚本注释），异常信息不会被抹掉。`[代码]`

### 2.3 判定规则（写进脚本，可审计）

| 层级 | 必要条件 | 反例（明确不算） |
| --- | --- | --- |
| A | 真机**多次**搜索命中（不是一次），且无运行异常；详情回源与播放等级作为独立字段记录（未验证要显式标注，不得默认为通过） | 只有一次空结果、只有首页有内容、只有探针 PASS |
| B | `ext` 含 `Cloud-drive` 或站点明确要求账号 | `searchable=1` 但首页是"我的云盘"空列表（属设计行为） |
| C | 能力链可达，但命中不稳定或缺搜索证据 | 一次 `BLOCKED` 不能定为 E（可能是 8 s 预算型超时/上游抖动） |
| D | 用途不是影视（直播/音乐/有声/教育/体育/合集/推送） | 动漫/短剧站（属影视）不能塞进 D 逃避评估 |
| E | 有可复现异常/不可用，且无任何成功证据 | 只有 `BUSY`、只有超时、只有未认证 |
| F | 反证"不该参与"（本阶段无） | — |

**必须遵守的四条口径**（来自任务书，已在本矩阵执行）：

1. `searchable=1` ≠ 可用（48 站里配置 `searchable=1` 的 24 个、`=0` 的 10 个、因 API 复用无法唯一归属而记 `?` 的 14 个；真正达 A 的只有 4 个）。
2. 一次空结果 ≠ 站点不可用（Dm84 在 R1 的 `八仙！` 0 命中，但 R2 十轮里 2 次命中并成功播放）。
3. `BLOCKED` / `BUSY` / 超时 / 认证缺失 / 真实 `FAIL` 必须分开：本阶段探针已能区分 `BLOCKED`（8 s 无响应）与 `FAIL`（真实异常），R4 又把 `BUSY` 单列成独立状态。`[代码]`
4. 不把 48 站全量塞进白名单（当前白名单仍为 12 个 key，实际参与 8 源）。`[代码]`

### 2.4 四个 A 类站点的证据边界（不夸大）

| 站点 | 搜索命中 | 详情回源 | 播放链路 | 结论 |
| --- | --- | --- | --- | --- |
| 玩偶 | R2 多轮命中（`n=1`，438 ms） | `detail[玩偶] ids=[/voddetail/134272.html] -> 459B`（路径式 vodId 原样） | 夸克分享可解析（`QUARK share … files=75`），起播需授权 → **未达 PLAYBACK_STARTED** | A（搜索/详情），播放 `[未验证]` |
| 视界 | R2 多轮命中（`n=1~2`） | `detail[视界] ids=[53693] -> 1105B` | 探针 player 仅 `PARTIAL` | A（搜索/详情），播放 `[未验证]` |
| 光影 | R2 命中（`n=1`，2.2 s） | 未单独抓详情样本 | 未测 | A（搜索），详情 `[未验证]` |
| 奶酪 | P2-04 命中 1 条，R2 起多轮 `empty` | 未单独抓详情样本 | 未测 | A（历史证据），当前命中率下降，需在 P2-06-3 复测 |

> 这说明 **A 也不是"全绿"**：A 只代表"可以作为默认聚合成员"，不代表播放可用。

---

## 3. 模块 B：聚合搜索架构审计

### 3.1 现行调用链（逐环，附代码位置）

```
SearchView 输入/热词(_search)
  └─ ref.watch(searchSessionProvider(keyword))        lib/ui/search/search_view.dart:260
      └─ searchSessionProvider                         lib/providers/catvod_providers.dart:346
          ├─ aggregateSourcesProvider（白名单 ∩ searchable） catvod_providers.dart:323
          └─ AggregateSearchCoordinator.search(...)     lib/catvod/aggregate_search_coordinator.dart:257
              ├─ per-source: repo.search(site, kw)      catvod_repository.dart:766
              │    └─ CatVodApi.search → MethodChannel  lib/catvod/catvod_api.dart
              │        └─ CatVodBridge → CatVodEngine.search  (前台预算 10 s)
              │            └─ SpiderTaskScheduler.call(key, true, …, 10)  按 siteKey 串行
              ├─ AggregateHit(site, vod, configVersion)  lib/catvod/aggregate_models.dart:15
              ├─ groupAggregateHits（标题+年份分组）      aggregate_search_coordinator.dart:218
              └─ SearchSession（流式，逐源完成即发一帧）  aggregate_search_coordinator.dart:73
  └─ 点击结果：isHitStale → detailArgsOf → DetailView   search_view.dart:118-194
      └─ detailProvider → repo.detail(siteKey, vodId)   catvod_repository.dart:681
```

`[代码]`

### 3.2 十个审计点逐条结论

| # | 审计点 | 结论 | 证据 |
| --- | --- | --- | --- |
| 1 | `AggregateHit` 的 `sourceKey/sourceName/vodId/configVersion` 是否可靠 | 可靠但**不完整**：`identity = sourceKey|vodId` 足以定位；缺"站源名称快照"以外的稳定标识（订阅改名后旧结果无法回溯），也缺 poster/年份的结构化字段（靠 `Vod` 原样携带） | `[代码]` models:15-32 |
| 2 | 同名、同 vodId、不同年份、不同海报如何处理 | 同 vodId 不同源**不冲突**（identity 带 sourceKey）；同名不同年份**不合并**（缺年份也不合并）；海报取组内首个命中源的图 | `[代码]` coordinator:206-238 `[真机]` R2 三源分组 |
| 3 | 去重是否丢来源 | 不丢。`SearchGroup.sources` 保留组内全部 `AggregateHit`，UI 用「N 源」角标 + 来源表切换 | `[代码]` `[真机]` R2 来源表截图 |
| 4 | 订阅更新/禁用站点/配置变化后旧结果 | 有 `isHitStale(hit, currentVersion)` 拦截（version 为空时放行以兼容旧数据） | `[代码]` coordinator:240 |
| 5 | 站源认证状态如何表达 | 只有 `needsAuth`（由 `ext` 含 `Cloud-drive` 推断）+ R4 的 `qualityIsolated`；**没有真实登录态探测** | `[代码]` catvod_providers.dart:331 |
| 6 | 失败/超时/BUSY/未参与/未认证/空结果区分 | 六态已在 R2/R4 分离：`empty / timeout / failed / busy / notParticipating / qualityIsolated / needsAuth`；空态文案会说明"几个源超时/忙/隔离" | `[代码]` `[真机]` R2 `AGG summary … busy=1` |
| 7 | 9 s / 15 s / 10 s 是否矛盾 | 自洽但有**单点风险**：Java 侧 10 s 只比 Dart 多 1 s，若 MethodChannel 往返或渲染抖动 >1 s，UI 会先拿到 timeout 而 Java 尚未标 abandoned；整体 15 s 对 8 源够用，对 20+ 源不够 | `[代码]` `[真机]` R2 实测 9,001 ms → 10,001 ms |
| 8 | abandoned 与 `queued_dropped` 可观测性 | 有 `SPIDER timeout/done/released` 三段日志与 `orphan=1` 标记；R4 追加 `queued_dropped=N`。**缺调用方身份**（不知道是谁被丢弃） | `[代码]` `[真机]` R4 施压日志 |
| 9 | 增量结果是否支持分批接入 | 支持。`search()` 返回 `Stream<SearchSession>`，每源完成即发帧；源集合由 provider 决定，扩源只需改数据不改流式机制 | `[代码]` |
| 10 | 退出/返回/切换来源是否保持上下文 | 保持。R2 实测 BACK 后关键词、筛选统计、来源角标不变 | `[真机]` `back_to_results_context.png` |

### 3.3 新发现的风险（本阶段静态审计，未验证）

| 编号 | 风险 | 说明 | 级别 |
| --- | --- | --- | --- |
| B-1 | `configVersion` 只哈希 `key|api|searchable` | `ext`、`type`、`quickSearch` 变化**不改变版本** → 站源换了 ext/接口后，旧 `AggregateHit` 不会被判 stale | 中 |
| B-2 | 无任何搜索结果缓存/索引 | 每次搜索全量打 8 源；同一关键词重复搜索成本相同；无"最近成功结果"可展示 | 中 |
| B-3 | 无健康度记忆 | 同一慢源每次搜索都重新等 9 s；没有"上次连续超时就降低优先级"的机制 | 高（扩源前必须解决） |
| B-4 | 认证状态是猜测 | `needsAuth` 由 ext 字符串推断，网盘未登录时表现为 `empty` 而不是 `needsAuth`（视觉上像"没搜到"） | 中 |
| B-5 | 详情回源无缓存 | 从详情返回再进同一条要重新请求；批量浏览时请求量线性增长 | 低 |
| B-6 | 播放链路等级未建模 | 现有日志有 `PLAY_URL_RETURNED / PLAY probe / PLAYER init`，但聚合层没有"这个源能否起播"的字段 | 中（模块 C 要补） |
| B-7 | 单一 `vodId` 语义不统一 | 玩偶是路径式 `/voddetail/134272.html`，视界是 `53693`，Dm84 是 `6287.html`；聚合层只当字符串透传（正确），但任何"按 ID 猜 URL"的设计都会踩雷 | 低 |

---

## 4. 模块 C：全站搜索准入策略设计

设计目标：**可解释、可审计、可回滚**，不是打分排名。

### 4.1 每条站源的准入档案（持久化，建议存 `SharedPreferences`/本地 JSON，按 `configVersion` 分桶）

| 字段 | 类型 | 来源 | 用途 |
| --- | --- | --- | --- |
| `sourceKey` | string | 订阅 | 身份主键（**只用 key，不用显示名**，R3 已证 `AiDj` 显示名是 `❤️AI剧》`） |
| `purpose` | enum(影视/直播/音乐/有声/教育/体育/合集/推送) | 订阅 + 人工标注 | D 类判定 |
| `authState` | enum(未知/未登录/已登录有效/已登录失效) | 手动探测 + 用户操作 | B 类判定 |
| `searchHealth` | enum(未知/正常/降级/隔离) | 连续结果统计 | 自动降级 |
| `lastSearchOkAt` | timestamp | 搜索成功时写 | 冷启动排序、"最近可用" |
| `consecutiveFail` | int | 每次 timeout/failed +1，成功清零 | 触发降级 |
| `detailOkRate` | (成功/尝试) | 详情回源统计 | 晋级证据 |
| `playLevel` | enum(未测/URL_RETURNED/URL_RESOLVED/PREPARED/PLAYING) | 播放日志 | 播放能力分级 |
| `isolation` | enum(无/人工隔离/质量隔离) | R4 的质量隔离表 | 人工与自动分离 |

### 4.2 五个准入等级（与模块 A 的 A–F 对应但含义不同：A–F 是"能力现状"，这里是"运行状态"）

| 运行状态 | 进入条件 | 是否参与聚合 | 优先级 |
| --- | --- | --- | --- |
| **已验证可用** | 近 14 天有 ≥2 次成功搜索 + ≥1 次详情回源成功 | 参与，正常优先级 | 1 |
| **已认证待验证** | `authState=已登录有效` 且未达"已验证" | 参与，标记"待验证"，结果单独分组 | 2 |
| **待验证** | 从未成功，或最近成功 >30 天 | 参与，低优先级（排在最后，仍受 9 s 预算） | 3 |
| **不健康** | `consecutiveFail ≥ 3` 或最近 24 h 全超时 | 不参与，UI 显示"暂时不可用" | — |
| **特殊用途** | `purpose != 影视` | 不参与影视搜索，可从"更多"入口直达 | — |

**晋级证据要求（缺一不可）**：

1. 至少 2 次不同关键词的真实命中（不是同一关键词重复）；
2. 至少 1 次详情回源成功（`detailArgsOf` 用的 `vodId` 原样被接受）；
3. 至少 1 次播放链路达到 `PLAY_URL_RETURNED`（网盘源可放宽到 `URL_RESOLVED`）；
4. 上述记录都带 `configVersion` 与时间戳。

**降级规则（自动）**：

- `consecutiveFail ≥ 3` → 降为「不健康」，**保留**历史证据，24 h 后允许一次半开试探（half-open），成功则恢复、失败则继续隔离。
- 单次 `timeout` 不降级（避免上游抖动误伤）；但同一源连续 3 次 `timeout` 且中间无成功 → 计入 `consecutiveFail`。
- `BUSY` **不计入**健康度（R4 语义：BUSY 是调度器占用，不是站点问题）。

**人工隔离与恢复**：

- 人工隔离（`isolation=人工隔离`）永远优先于自动判定，且不受"24 h 试探"影响，只能人工解除。
- 质量隔离（`kAggregateQualityIsolated`）保持现状：**代码内静态名单 + 启动时核对 key 是否存在**（R4 已实现告警）。

### 4.3 如何从当前 8 源扩到更多（分三步，每步都可回滚）

1. **先扩 C 类里有成功证据的**（Dm84、海绵）：以「待验证」优先级加入，最多 +2 源，观察 2 周。
2. **再扩 B 类授权站**（UC/YpanSo/BpanSo/MDrive）：仅在 `authState=已登录有效` 时参与；未登录时彻底不发起请求（不发空请求，避免"看起来像没搜到"）。
3. **D/E 类永不进普通搜索**：D 走"更多"入口，E 只做诊断（探针），不参与用户搜索。

### 4.4 如何避免单个慢站拖累整体

- 并发数保持 6–8，**每源 9 s 独立预算**不变；
- 新增「健康度排序」：优先级 1 的源先派发，3 的源后派发（`purpose` 与 `health` 决定队列顺序，不改预算）；
- 整体 15 s 预算不变；新增「预算到点即出结果页 + 顶部提示仍在搜索的源数」（当前已有 `done` 帧与状态行，只需把"仍在跑"的源计数暴露给 UI）；
- **不引入"同源多关键词并行"**，保持 siteKey 串行（R2 已验证该约束是必要的）。

### 4.5 如何保证来源身份与上下文不丢

- `identity = sourceKey|vodId` 已经足够，扩源时**禁止**改用"标题"或"显示名"做身份；
- 新增 `sourceKeyVersion`（见 B-1 风险修复）：`configVersion` 的哈希输入加入 `ext` 的短哈希，避免 ext 变化后旧结果判定为新鲜；
- 从聚合结果进详情时，必须**原样透传** `siteKey + vodId`，禁止"用标题重新搜一次"。

---

## 5. 模块 D：TMDB 内容资料融合规划

### 5.1 现状审计

| 项 | 结论 | 证据 |
| --- | --- | --- |
| 代码 | 仓库内**没有**任何 tmdb 相关文件（`git ls-files | grep -i tmdb` 为空） | `[代码]` |
| 依赖 | `pubspec.yaml` 无 TMDB SDK；已有 `dio ^5.11.1` 可直接做 HTTP | `[代码]` |
| 配置 | 无 API Key、无语言/地区配置项 | `[代码]` |
| 页面 | 无发现页、无影视资料详情页（当前 `home_view` 是**站源首页内容**，不是发现页） | `[代码]` |

结论：TMDB 属于**从零接入**（新服务层 + 新页面），不存在"改造已有 TMDB 代码"的工作量。`[代码]`

### 5.2 职责边界（硬约束）

| 能力 | TMDB | CatVod 站源 | 禁止 |
| --- | --- | --- | --- |
| 内容身份/消歧 | ✅ 主责 | — | 用站源标题反推身份 |
| 中文名/原名/别名/年份/类型/地区 | ✅ | — | 用 TMDB 数据覆盖站源 `vod_name` |
| 海报/背景/简介/演员/导演/编剧 | ✅ | 可读取站源自带图作补充 | 无来源时伪造海报 |
| 制作公司/播出平台/网络发行 | ✅（**资料事实**） | — | 断言"TMDB 平台 = 当前可看平台" |
| 真实搜索命中 | — | ✅ | 把 TMDB 搜索结果显示为"可播放资源" |
| 详情/线路/选集/播放地址 | — | ✅ | 用 TMDB ID 当 `vodId`；用 TMDB 覆盖 `vod_play_from` |

`[静态]`（设计约束，非既有实现）

### 5.3 统一内容关联模型（建议）

```text
TmdbTitle            # 资料身份
  tmdbId, mediaType(movie|tv), originalTitle, titleZh, year, region, genres[], runtime
  posterUrl, backdropUrl, overview, cast[], crew[], companies[], networks[]

SourceRef            # 站源身份（一条 = 一个站源的一次命中）
  sourceKey, sourceName, vodId, configVersion, vodNameRaw, yearRaw
  lastVerifiedAt, playLevel

ContentCluster       # 关联结果（UI 的一"部"作品）
  clusterId
  tmdb?: TmdbTitle
  sources: SourceRef[]
  matchMethod(auto|manual|none)
  confidence: 0..1
```

**匹配规则（保守优先，宁可分开也不合并）**：

| 场景 | 规则 |
| --- | --- |
| 同名电影（不同年份） | 年份差 ≥1 → **不合并**；`|Δyear| = 0` 才进入自动候选 |
| 翻拍/重启 | 同标题 + 年份不同 → 两个 cluster；除非人工确认 |
| 剧集 vs 电影 | `mediaType` 不同 → 永不自动合并（剧集还要求季数证据） |
| 地区版本（如日版/美版） | 同标题同年份但 `region` 不同 → 置信度上限 0.6，转人工 |
| 仅标题相同、无年份 | 置信度上限 0.5，**不自动合并**（与聚合层"缺年份不合并"保持一致） |
| 站源标题带季/集噪声（`第二季`、`第6话`） | 归一化后匹配，但季信息作为独立字段参与判定 |

**置信度分档**：

- `≥0.90`：自动关联，UI 直接展示"资料 + 播放来源"；
- `0.60–0.90`：展示资料，但播放来源区标"匹配待确认"，提供合并/拆分入口；
- `<0.60`：不合并，只显示站源结果（或只显示 TMDB 结果）。

**人工确认**：本地保存 `manual link`（`tmdbId ↔ sourceKey|vodId`），优先级最高，且随 `configVersion` 变化不失效（vodId 变了则失效并提示）。

---

## 6. 模块 E：统一详情页与发现页规划

> 原则：**规划而非重做**。播放器、折叠屏导航、既有 `DetailView` 布局与设计语言（Cinema × Expressive）不动。

### 6.1 现状（作为改造起点）

| 页面 | 现状 | 证据 |
| --- | --- | --- |
| 首页 `home_view` | 站源首页内容（分类 + 海报墙），带站点切换 `selectedSiteProvider` | `[代码]` home_view:31/122 |
| 详情 `detail_view` | 站源详情：海报/标题/年份/演员/简介 + 「播放线路」区 + 选集 + 立即观看；`detailProvider(query)` 按 `siteKey+vodId` 取 | `[代码]` detail_view:70-111, 563 |
| 搜索 `search_view` | 聚合结果 + 来源角标 + 来源表 + 状态行 | `[代码]` `[真机]` |
| 历史 `history_view` | 已有播放历史（`history_providers.dart`） | `[代码]` |

### 6.2 发现页（新增路由，不改首页）

- 数据：TMDB `trending / popular / top_rated / upcoming` + 类型/地区筛选；
- 结构：顶部大图轮播（沿用现有 `backdrop` 组件）→ 横向卡片行（沿用 `card/chip`）→ 详见页；
- 卡片角标：`有播放来源` / `仅资料`（来自 `ContentCluster.sources.isEmpty`）；
- 失败降级：TMDB 不可用时**隐藏发现页入口**，不显示空页面，不影响现有首页。

### 6.3 统一详情页（在既有 `DetailView` 上"加一层"，不新建页面）

分三个区块，顺序固定：

1. **资料区**（TMDB）：海报、背景、标题（中文 + 原名）、年份、类型、地区、简介、演员/导演（可点进人物页）、制作公司/播出平台；
2. **播放来源区**（CatVod）：按 `ContentCluster.sources` 列出「站源 · 线路 · 集数 · 上次验证时间 · 播放等级」；点击后**原样用该源 `siteKey+vodId`** 进现有详情/选集流程；
3. **状态区**：无来源时显式显示「暂无可用播放来源」，并提供「去站源搜索」；匹配待确认时显示「该资料与播放来源的关联待确认」。

**绝不做**：用 TMDB 字段覆盖站源 `vod_name`；把 TMDB 结果列表混进"可播放"结果；把 `tmdbId` 写入 `vodId`。

### 6.4 搜索页（最小改动）

- 结果分两组：「影视资料」（TMDB，可展开播放来源）与「站源命中」（现有聚合结果）；
- 默认仍展示站源命中（用户当下意图是"看片"），资料结果作为可折叠分组；
- 角标沿用「N 源」。

---

## 7. 模块 F：分阶段实施路线

> 每批都必须可独立验收、独立回滚；不允许把"TMDB 页面"与"站源准入"塞进同一批。

| 批次 | 目标 | 修改范围 | 依赖 | 测试方式 | 真机验收标准 | 回滚 | 不应提前做的事 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **P2-06-0**（本批） | 只读审计与规划 | 仅 docs + evidence | — | 脚本可复现矩阵；文档自洽 | 不涉及（只读） | `git revert` 文档提交 | 任何生产代码改动 |
| **P2-06-1** | 站源能力模型与准入机制 | `lib/catvod/`（新增 `source_health.dart`、`admission.dart`）、`lib/providers/catvod_providers.dart`、测试 | P2-06-0 | 单测：状态机迁移（成功/超时/BUSY/隔离）、晋级证据门槛、24 h 半开试探；`flutter analyze` 不新增 | 真机：8 源按优先级派发；某源连续 3 次超时后自动退出聚合并在来源表显示「暂时不可用」；恢复后自动回归 | 删除新文件 + 恢复 provider 一行引用 | 不改预算、不改 UI 结构、不扩白名单 |
| **P2-06-2** | 聚合可靠性补强（B-1/B-4/B-6） | `aggregate_models.dart`、`tvbox_config.dart`（版本输入）、协调器、来源表 UI 文案 | P2-06-1 | 单测：ext 变更使旧 hit stale；`needsAuth` 与 `empty` 分离；播放等级枚举 | 真机：改 ext 后旧结果被拦截；未登录网盘源显示「需登录」而非「无结果」 | 恢复哈希输入与状态映射 | 不动调度器互斥与预算 |
| **P2-06-3** | 逐批扩展准入（Dm84、海绵 → B 类授权站） | 仅数据（准入名单）+ 观测面板 | P2-06-1/2 | 灰度：每批 +2 源，跑 10 轮回归 | 每轮记录命中/超时/失败/总线时长；整批 15 s 预算不被击穿 | 名单回退到上一版 | 不加 D 类站、不加长预算 |
| **P2-06-4** | TMDB 内容身份与资料服务 | 新增 `lib/tmdb/`（client、model、cache）、配置项（Key/语言/地区）、设置页入口 | P2-06-3（可并行推进但上线前需要稳定来源） | 单测：匹配规则（同名不同年、剧集/电影、地区版本）、缓存与限流、离线降级 | 真机：断网时发现页隐藏且不崩；匹配结果带置信度 | 移除 TMDB 依赖开关（feature flag 关闭） | 不接详情页、不改聚合结果 |
| **P2-06-5** | 发现页与统一详情页融合 | 新增发现页路由 + `DetailView` 三区块改造 | P2-06-4 | Widget 测试：三区块顺序、无来源文案、匹配待确认文案 | 真机：资料 + 真实来源同屏；来源点击回到对应站源 vodId；无来源时不显示"立即观看" | feature flag 关闭，回退到当前详情页 | 不重做播放器、不动折叠屏导航 |

**批次间硬约束**：P2-06-3 未通过（扩源后 15 s 预算与命中率不退化），禁止进入 P2-06-4；P2-06-4 未通过（匹配规则单测 + 离线降级），禁止进入 P2-06-5。

---

## 8. 未解决问题与风险（按优先级）

| 优先级 | 编号 | 问题 | 现状证据 | 影响 | 建议处理批次 |
| --- | --- | --- | --- | --- | --- |
| P0 | R-1 | 没有健康度记忆，**扩源即放大慢源成本** | `[代码]` 每次搜索全量重试 8 源 | 扩到 20 源时整体 15 s 预算会被击穿 | P2-06-1 |
| P0 | R-2 | `configVersion` 不覆盖 `ext/type/quickSearch` | `[代码]` `tvbox_config.dart:40-61` | ext 变更后旧结果不判 stale，可能串源 | P2-06-2 |
| P1 | R-3 | 认证状态靠 ext 猜测，未登录显示为"无结果" | `[代码]` `catvod_providers.dart:331` | 用户误以为站源坏了 | P2-06-2 |
| P1 | R-4 | 播放能力未建模进聚合层 | `[代码]` 日志有 `PLAYER init ok`，模型无字段 | 无法回答"这个源能不能起播" | P2-06-2 |
| P1 | R-5 | `queued_dropped` 无调用方身份 | `[真机]` R4 施压日志只记数量 | 排障时无法定位是谁被丢弃 | P2-06-1（顺手加标记） |
| P2 | R-6 | 详情回源无缓存 | `[代码]` | 批量浏览请求放大 | P2-06-2 |
| P2 | R-7 | A 类 4 站的播放等级多为 `[未验证]` | `[真机]` 仅 Dm84 达 PLAYING（R1）、玩偶到克 share 解析 | "A 类"含播放能力时名不副实 | P2-06-3 复测 |
| P2 | R-8 | 48 站里 20 站是特殊用途，暂无直达入口 | `[代码]` 分类只在本文档 | 用户找不到直播/音乐内容 | 后续独立需求 |

---

## 9. 第一批实际实施任务建议（P2-06-1）

**目标**：把"准入"从硬编码名单变成可解释、可降级、可恢复的状态机，且**不改变任何预算与 UI 结构**。

**范围**（最小）：

1. 新增 `lib/catvod/source_health.dart`：`SourceHealth` 模型 + 持久化（本地 JSON，按 `configVersion` 分桶）+ `consecutiveFail/lastSearchOkAt/playLevel/isolation` 字段；
2. 新增 `lib/catvod/admission.dart`：`AdmissionTier { verified, authPending, probation, unhealthy, special }` 与纯函数 `tierOf(health, purpose, authState)`；
3. `aggregateSourcesProvider` 改为「白名单 ∩ searchable ∩ 准入」，并把 tier 作为 `SourceDescriptor` 字段（用于排序与文案）；
4. 协调器**只**按 tier 排序派发（`verified` 先，`probation` 后），不改并发与预算；
5. 来源表与状态行文案：`unhealthy → 「暂时不可用」`，`probation → 「待验证」`，`special → 不出现`；
6. 测试：状态迁移、晋级门槛（2 次命中 + 1 次详情回源 + 1 次 PLAY_URL_RETURNED）、连续 3 次超时降级、24 h 半开试探、BUSY 不计入失败；
7. 真机：跑 10 轮回归，确认 8 源行为不变（对照 R2/R4 的 `AGG summary` 口径）。

**明确不做**：不改 `perSourceTimeout/overallBudget/Java 前台预算`；不改 `SpiderTaskScheduler`；不扩白名单；不碰播放器/导航/TMDB。

---

## 10. 停止条件核对

- 生产代码 / 测试代码 / 配置 / 订阅 / 白名单：**均未修改**（本阶段只新增 `docs/` 下内容）。`[代码]`
- APK：未重建、未重装；设备安装包仍为 `6B8D52CC…FCE1CA`。`[真机]`
- 夸克授权 / 网盘账号：未触发。`[代码]`（无相关命令）
- 播放器 / 折叠屏导航 / 现有 UI：未修改。`[代码]`
- 未进入 P2-06-1 及之后任何实施批次。
