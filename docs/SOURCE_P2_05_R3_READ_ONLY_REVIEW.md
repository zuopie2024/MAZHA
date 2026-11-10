# SOURCE-P2-05-R3｜R2 遗留观察项只读核查

- 阶段性质：**只读审计**。本阶段没有修改任何生产代码、测试代码、配置、白名单、订阅或 APK。
- 基线 HEAD：`e0c4ce8618243a6a720bf9bc7324ec860deb2fdd`（简写 `e0c4ce8`，`docs(source): SOURCE-P2-05-R2 …`）
- 代码提交：`80d3735`（`fix(agg): abandoned 同 key 立即 busy、前台预算统一 10s、E1 两源质量隔离`）
- 设备：SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-10 10:35:20`
- 安装 APK：`17,015,471 B / 993228BB3E178D8C3F256BBA0372FB033EAF9030E4C19F414CBC3E6D77D0DA2A`（本阶段未重建、未重装）
- 工作区：`git status --porcelain` 为空（审计开始时）；本阶段只新增 `docs/SOURCE_P2_05_R3_READ_ONLY_REVIEW.md` 与 `docs/evidence/source_p2_05_r3/`

---

## 1. 基线与工作区核验

| 项目 | 实测 | 结论 |
| --- | --- | --- |
| 分支 | `main` | — |
| HEAD | `e0c4ce8`（文档） / `80d3735`（代码） | 与 R2 交付一致 |
| 工作区 | `git status --porcelain` 无输出 | clean |
| 设备连接 | `adb devices` 可见 `RFCX61NMQQM` | 在线 |
| 安装包 | `lastUpdateTime=2026-11-10 10:35:20`、`versionName=0.1.0` | 与 R2 装机一致 |
| 宿主 APK | 17,015,471 B / `993228BB…DA2A` | 与 R2 记录一致（未重建） |

R2 的三项改动（busy/预算/隔离）在设备上生效：本轮探针日志里可见 `SPIDER busy`（2 次）与 `budget=10s`（前台）／`budget=8s`（探针）。

---

## 2. 核查项 A：质量隔离是否绑定稳定 siteKey

### 2.1 调用链（代码位置）

```
subscription（订阅 JSON sites[].key）
  └─ lib/providers/catvod_providers.dart:261  searchableSitesProvider
       └─ :264  if (kAggregateFirstBatch.contains(site.key))
            └─ :268  isolatedReason: kAggregateQualityIsolated[site.key]     ← 按 **key** 查表
                 └─ SourceDescriptor.isolated (:194-196)
                      └─ lib/catvod/aggregate_search_coordinator.dart:321  status = qualityIsolated
                           └─ :323  queue = sources.where((d) => !d.isolated)  ← 不发请求
```

隔离判定发生在**构造 SourceDescriptor 时按 `site.key` 查表**，`kAggregateQualityIsolated` 的键是 `'新6V'`、`'AiDj'`——这两个值都是配置里的 `key`，不是 `name`。

### 2.2 48 站配置证据（`quality_isolation_identity.csv`、`identity_stats.txt`）

- `sites total: 48`；`unique keys: 48`；`duplicate keys: none`；`unique names: 48`；`duplicate names: none`。
- **48 站的 `key` 与 `name` 全部不同**（key 是短标识，name 是带 emoji 的展示名）。典型对照：
  - `key=新6V` → `name=🧲新6V┃磁力`
  - `key=AiDj` → `name=❤️AI剧┃弹幕`（**展示名里根本没有 "AiDj"**）
  - `key=视界` → `name=🌸茉莉┃多线`
  - `key=Dm84` → `name=🚌巴士┃动漫`
- 配置中名称包含「新6V」或「AI剧」的站点各只有 1 个，与上述 key 一一对应，**无重名、无别名冲突**。

结论性事实：如果隔离按显示名匹配，`AiDj` 这一条会**直接失效**（显示名是 `❤️AI剧┃弹幕`）；实际按 key 匹配，所以两条都生效。本轮真机所有会话的 `AGG summary` 都是 `isolated=2`，且日志中不存在 `src=新6V` / `src=AiDj` 的请求行，可交叉验证隔离确实按 key 命中。

### 2.3 稳定性风险

- **没有**任何断言/日志校验「隔离名单里的 key 是否仍存在于当前配置」：`kAggregateQualityIsolated[site.key]` 查不到就返回 `null`，源会**静默回到聚合**，不报错、不告警。
- 站点 key 由订阅方维护；订阅侧若把 `新6V` 改名为 `new6v` 之类，隔离会无声失效。
- 反过来，`site.key` 在配置内唯一，且全链路（`spider(key)`、`disabledSites`、`configVersion` 输入）都用 key 作身份，因此 key 本身是当前系统里**最稳定**的标识。

### 2.4 判定

**PARTIAL** —— 当前实现确实绑定稳定身份（siteKey），实测生效；但缺少"名单 key 不在配置中"的校验，上游改名会导致隔离静默失效。

建议（留给 P2-06 决定，本阶段不实施）：构造 SourceDescriptor 时对 `kAggregateQualityIsolated.keys - 配置 keys` 求差集，非空就打一条 `AGG isolate missing key=…` 警告；或在设置页把隔离项按 key 显示并标注来源。

---

## 3. 核查项 B：六处 25 s → 10 s 的影响面

### 3.1 六处逐项

| # | 位置 | 入口 / 场景 | 是否前台 Spider 请求 | 超时后状态处理 | 用户可见结果 |
| --- | --- | --- | --- | --- | --- |
| 1 | `CatVodEngine.java:738` | `home(key)` → 源首页 / 站点主页 | 是（`foreground=true`） | `withTimeout` 抛 `IllegalStateException("源站 10 秒没有响应…")`，key 标 abandoned | 该源首页加载失败提示；不影响其它源 |
| 2 | `:767-769` | `category(key, tid, page, quick, filters)` → 分类浏览 / 翻页 | 是 | 同上 | 分类页加载失败；已加载页保留 |
| 3 | `:782` | `detail(key, ids)` → 详情页 | 是（**只包住 `detailContent`**） | 同上 | 详情页报错；`fillMissingPlayUrl` 在超时之外（见 3.3） |
| 4 | `:911-912` | `search(key, kw, true)` → 聚合搜索 first pass（quick） | 是 | 同上；Dart 侧 9 s 先给 `timeout` | 该源计为超时，其余源照常 |
| 5 | `:915-916` | `search(key, kw, false)` → quick 空结果时的全量重试 | 是 | 同上（**两次调用各自 10 s**） | 最坏 2×10 s，但 Dart 9 s 已放弃首轮；重试仅在首轮空时触发 |
| 6 | `:951-954` | `player(key, flag, id, vipFlags)` → 播放地址解析 / 线路解析 | 是 | 同上；异常链与 4 条栈帧写入日志 | 播放页提示源站无响应，无法起播 |

核对：全文再无 `25` 秒调用（`withTimeout(..., 25)` 检索为空）；探针的 5 处后台调用仍为 `8 / 8 / 8 / 8 / 10` 秒（`:408 / :452 / :488 / :520 / :553`），**未被本阶段改动**。

### 3.2 实测耗时（`budget_impact.txt`，来自 14 个历史日志的 532 条 `SPIDER done`）

| 入口 | 样本 | min | p50 | max | ≥9 s |
| --- | --- | --- | --- | --- | --- |
| `category` | 101 | 203 ms | 275 ms | 755 ms | 0 |
| `home` | 3 | 1136 ms | 1337 ms | 1357 ms | 0 |
| `detail` | 2 | 522 ms | 1051 ms | 1051 ms | 0 |
| `player` | 3（人工核对） | 230 ms（海绵） | — | **6 197 ms（Dm84）** | 0 |
| 搜索（含未标注） | 426 | 0 ms | 375 ms | 103 903 ms（剧圈 bg） | 14 |

`player` 三个样本来自：`player[海绵] 230 ms`、`player[视界] 4 196 ms`（21:55:06.350→21:55:10.546）、`player[Dm84] 6 197 ms`（09:55:46.759→09:55:52.956，即预算的 62%）。

### 3.3 两个结构性事实

1. **`detail` 的网盘补全不受 10 s 约束**：`detail` 在 `:782` 用 10 s 完成 `detailContent`，返回后才在 `:783` 调 `fillMissingPlayUrl(...)`（`:857`），后者内部 `panShareOf(siteRoot, firstId)` 会抓取网盘分享页（实测玩偶 `PAN share found … (page 41015B)`）。这段**完全在超时窗口之外**，既不会被 10 s 截断，也**没有任何超时**。
2. **玩偶播放路径无法用现有环境量化**：点「立即观看」先弹夸克授权二维码（未授权），`playerContent` 未被调用，因此"网盘类 player 是否 >10 s"在本阶段 **NOT_MEASURED**。

### 3.4 是否存在误伤

- 观测层面：本轮 R2/R3 设备日志里**所有前台超时只有 1 次**（`SPIDER timeout key=视界 prio=fg … budget=10s`，属搜索），**没有**任何 `detail` / `player` / `home` / `category` 被 10 s 截断的记录。
- 结构层面：`player` 的实测上限已到 6.2 s（余量 3.8 s），且网盘源的真实解析未测得；`home` 在 P2-04 曾出现 `7 933 ms`（Dm84）——**首页/播放这两类非搜索业务确实存在接近预算的样本**。

### 3.5 判定

**PARTIAL** —— 六处改动**全部是前台 Spider 调用**，没有误改后台探针预算；搜索路径与 Dart 9 s 语义对齐，实测无截断；但 `player`（尤其网盘类）与 `home` 存在接近 10 s 的真实样本，且网盘 player 无法验证，属于"可能被截断"的未证伪风险。

---

## 4. 核查项 C：48 站探针状态逐站对比

### 4.1 两轮口径

| 轮次 | 日志 | PROBE_SUMMARY |
| --- | --- | --- |
| 旧（P2-03） | `docs/evidence/source_p1_02/probe_run_2026-11-09.log` | `tested=48 pass=25 partial=13 blocked=5 fail=5 elapsed_ms=283090` |
| 新（P2-05-R2） | `docs/evidence/source_p2_05_r3/probe_run_p2_05_r2.log` | `tested=48 pass=25 partial=11 blocked=8 fail=4 elapsed_ms=124681` |

两轮**探针阶段预算相同**（8/8/8/8/10 s），差异来自调度策略（P2-03 引入后台限流）与上游响应，不是本阶段预算改动。

### 4.2 变化站点（5 个）

| siteKey | 显示名 | 旧 | 新 | home 耗时（旧→新） | 新状态原因 | 判定 |
| --- | --- | --- | --- | --- | --- | --- |
| `MTV` | 🎶明星┃MV | PARTIAL | BLOCKED | 3 ms（返回空容器）→ 8002 ms | 8 s 后台预算到点（`IllegalStateException`） | 预算型超时，非功能退化 |
| `UC` | 🌈优汐┃搜搜 | PARTIAL | BLOCKED | 9 ms（仅 1 个分类）→ 8001 ms | 同上 | 预算型超时，非功能退化 |
| `厂长` | 📔厂长┃不卡 | FAIL | BLOCKED | 3837 ms（返回为空）→ 8002 ms | 同上 | 都是失败，只是失败形态变化 |
| `吃瓜` | 🏐吃瓜┃看球 | PASS | BLOCKED | 4961 ms（20 条）→ 8002 ms | 同上 | **本轮唯一"曾真实有数据、这次超时"的站** → 上游波动/UNKNOWN |
| `剧圈` | 🐻剧圈┃多线 | BLOCKED | PASS | 8001 ms → 2921 ms（139 条） | home 恢复；但 category BLOCKED 8002 ms、search/detail 均 FAIL 0 ms | 仅 home 恢复，下游仍失败 |

### 4.3 重点问题逐条回答

1. **哪些站从 PARTIAL 变成 BLOCKED？** `MTV`、`UC`（2 个），原因均为 8 s 后台预算到点。
2. **哪些站从 FAIL 变成 BLOCKED 或其他状态？** `厂长`（FAIL → BLOCKED，仍是失败，形态从"返回为空"变成"8 s 无响应"）。
3. **是否存在只是探针预算变化造成的假性退化？** 是。上述 4 个站的 home 新耗时都精确落在 8000–8002 ms，错误信息统一为「源站 8 秒没有响应」——典型的**预算型超时**，不是功能退化。注意：探针预算本轮**没有改动**，只是同一预算下上游这次更慢。
4. **是否存在真实功能退化？** 现有证据**不支持**"真实退化"：5 个变化站里，4 个是超时形态差异，1 个（剧圈）是从失败变成部分恢复。没有任何站在两轮之间出现"原来能用、现在确定性报错"的证据。
5. **无法确认原因的必须标 UNKNOWN**：`吃瓜`（曾 PASS 20 条 → 本轮 8 s 超时，无法区分"上游变慢"与"源站故障"）= **UNKNOWN**；`MTV` / `UC` / `厂长` 的**当前可用性**同样未验证（只知本轮超时）= **UNKNOWN**。

### 4.4 额外发现：R2 的 busy 语义传导进了探针

本轮探针日志里 `剧圈` 的 `search`、`detail` 两个阶段都是 **0 ms FAIL，异常类型 `SpiderTaskScheduler$BusyException`**：

```
剧圈 category BLOCKED 8002ms  → key 被 abandoned 任务占用
剧圈 search  FAIL     0ms     → BusyException
剧圈 detail  FAIL     0ms     → BusyException
```

- 旧轮（P2-03）这类记录 **0 次**；新轮 **2 次**。
- 原因：`call()` 的 abandoned 检查不区分前台/后台，探针阶段串行推进时会立即拿到 busy，而不是排队等旧任务结束。
- 影响：探针统计里会多出 `FAIL(BusyException)` 这种"非站点缺陷"的记录，让人误以为站点搜索实现坏了。这对**用户侧搜索无影响**（Dart 已把 busy 映射成独立状态），但**污染诊断口径**。
- 建议（留待 P2-06）：探针阶段遇 busy 时，要么按"等待旧任务后再跑"处理，要么在 PROBE 记录里把 `status` 标成 `BUSY` 而不是 `FAIL`。

### 4.5 48 站逐站对比表

| # | siteKey | 显示名 | 旧(P2-03) | 新(P2-05-R2) | 变化 | 判定 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | `AiDj` | ❤️AI剧┃弹幕 | PASS | PASS | — | 无变化 |
| 2 | `Aid` | 🚑急救┃教学 | PARTIAL | PARTIAL | — | 无变化 |
| 3 | `Bili` | 🅱哔哔合集┃弹幕 | PARTIAL | PARTIAL | — | 无变化 |
| 4 | `Biliych` | 🅱哔哔演唱会┃弹幕 | PARTIAL | PARTIAL | — | 无变化 |
| 5 | `BpanSo` | 🐞盘他┃嘟嘟 | PARTIAL | PARTIAL | — | 无变化 |
| 6 | `Dm84` | 🚌巴士┃动漫 | PASS | PASS | — | 无变化 |
| 7 | `JPan` | 🦋易搜┃四盘 | PASS | PASS | — | 无变化 |
| 8 | `MDrive` | 🗂我的云盘┃配置 | BLOCKED | BLOCKED | — | 无变化 |
| 9 | `MTV` | 🎶明星┃MV | PARTIAL | BLOCKED | **变化** | 预算型超时（8 s bg），非功能退化 |
| 10 | `MTV1` | 🎙️易听┃音乐 | PASS | PASS | — | 无变化 |
| 11 | `UC` | 🌈优汐┃搜搜 | PARTIAL | BLOCKED | **变化** | 预算型超时（8 s bg），非功能退化 |
| 12 | `YGP` | 🚀荐影┃预告片 | FAIL | FAIL | — | 无变化 |
| 13 | `YpanSo` | 🐌盘她┃夸父 | PARTIAL | PARTIAL | — | 无变化 |
| 14 | `ZPan` | 🎈盘搜┃四盘 | PASS | PASS | — | 无变化 |
| 15 | `alllive` | 🎮一直播┃直播 | PASS | PASS | — | 无变化 |
| 16 | `cc` | 请勿信视频中任何广告 | FAIL | FAIL | — | 无变化 |
| 17 | `dr_兔小贝` | 📚儿童┃启蒙 | PASS | PASS | — | 无变化 |
| 18 | `push_agent` | 🛴手机┃推送 | PASS | PASS | — | 无变化 |
| 19 | `seed` | 💡聚剧┃四盘 | PASS | PASS | — | 无变化 |
| 20 | `光影` | 🌞光影┃不卡 | PASS | PASS | — | 无变化 |
| 21 | `初中课堂` | 📚初中┃课堂 | PARTIAL | PARTIAL | — | 无变化 |
| 22 | `剧圈` | 🐻剧圈┃多线 | BLOCKED | PASS | **变化** | 本轮 home 恢复，但下游阶段仍失败 |
| 23 | `厂长` | 📔厂长┃不卡 | FAIL | BLOCKED | **变化** | 预算型超时（8 s bg），非功能退化 |
| 24 | `吃瓜` | 🏐吃瓜┃看球 | PASS | BLOCKED | **变化** | 预算型超时（8 s bg）→ 上游波动，UNKNOWN |
| 25 | `多多` | 🏀多多┃回放 | PASS | PASS | — | 无变化 |
| 26 | `奥特` | 🏝奥特┃多线 | BLOCKED | BLOCKED | — | 无变化 |
| 27 | `奶酪` | 🧀奶酪┃秒播 | PASS | PASS | — | 无变化 |
| 28 | `小学课堂` | 📚小学┃课堂 | PARTIAL | PARTIAL | — | 无变化 |
| 29 | `少儿教育` | 📚少儿┃教育 | PARTIAL | PARTIAL | — | 无变化 |
| 30 | `抠搜` | 🌶️抠抠┃搜搜 | PASS | PASS | — | 无变化 |
| 31 | `文采` | 💮文采┃秒播 | BLOCKED | BLOCKED | — | 无变化 |
| 32 | `斗鱼js` | 🐟斗鱼┃直播 | PASS | PASS | — | 无变化 |
| 33 | `新6V` | 🧲新6V┃磁力 | PASS | PASS | — | 无变化（聚合中已质量隔离） |
| 34 | `有声小说` | 🎧有声┃小说 | PASS | PASS | — | 无变化 |
| 35 | `比特` | 🍄比特┃不卡 | PARTIAL | PARTIAL | — | 无变化 |
| 36 | `海绵` | 🐬海绵┃不卡 | PASS | PASS | — | 无变化 |
| 37 | `点我切源` | 豆豆┃片单 <兼容安卓4> | PASS | PASS | — | 无变化 |
| 38 | `热播` | 📺热播┃多线 | FAIL | FAIL | — | 无变化 |
| 39 | `玩偶` | 👽玩偶哥哥┃4K弹幕 | PASS | PASS | — | 无变化 |
| 40 | `瓜子` | 👀瓜子┃不卡 | PASS | PASS | — | 无变化 |
| 41 | `看球` | ⚽八八┃看球 | PASS | PASS | — | 无变化 |
| 42 | `立播` | 🌟立播┃不卡 | BLOCKED | BLOCKED | — | 无变化 |
| 43 | `糯米` | 🍓糯米┃秒播 | FAIL | FAIL | — | 无变化 |
| 44 | `荐片` | 🥝荐片┃多线 | PASS | PASS | — | 无变化 |
| 45 | `虎牙js` | 🐯虎牙┃直播 | PASS | PASS | — | 无变化 |
| 46 | `视界` | 🌸茉莉┃多线 | PASS | PASS | — | 无变化 |
| 47 | `风云` | ☁️风云┃多线 | PARTIAL | PARTIAL | — | 无变化 |
| 48 | `高中教育` | 📚高中┃课堂 | PARTIAL | PARTIAL | — | 无变化 |

统计核对：旧 25/13/5/5 = 48；新 25/11/8/4 = 48；变化 5 站；其余 43 站状态完全一致。

### 4.6 判定

**PARTIAL** —— 状态变化均可解释为预算型超时或上游波动，**没有真实功能退化的证据**；但 4 个变化站的当前可用性无法确认（UNKNOWN），且 R2 的 busy 语义让探针出现 2 条非缺陷型 `FAIL`。

---

## 5. 证据索引

| 文件 | 内容 |
| --- | --- |
| `probe_run_p2_05_r2.log` | 本轮探针原始 logcat（337 条 PROBE / 48 站，`PROBE_SUMMARY pass=25 partial=11 blocked=8 fail=4`） |
| `probe_diff.csv` | 48 站旧/新状态、home 状态、异常原文 |
| `probe_diff_table.md` | 上表 Markdown 版（由脚本生成） |
| `probe_diff_detail.csv` | 5 个变化站的逐阶段状态与耗时对照 |
| `probe_diff_summary.txt` | 变化计数、PARTIAL→BLOCKED、FAIL→其他、预算型超时识别 |
| `quality_isolation_identity.csv` | 隔离名单 key 与配置站点的对照（key_hit / name_only / none） |
| `identity_stats.txt` | 48 站 key/name 唯一性统计、key≠name 清单 |
| `budget_impact.txt` | 各入口 `SPIDER done run=` 的 min/p50/max 与 ≥9 s 样本 |
| `player_timing_wogg.log` | 玩偶 搜索/详情/网盘补全的时间戳（player 未调用，授权阻断） |
| `ui_state_r3.png` | 玩偶详情页 + 夸克授权二维码（说明 player 未执行） |
| `tools/audit_identity.py` | 核查 A 脚本（只读） |
| `tools/audit_budget_impact.py` | 核查 B 脚本（只读，按时间戳把 `SPIDER done` 归到业务入口） |
| `tools/audit_probe_diff.py` | 核查 C 脚本（只读，两轮 PROBE 记录对比） |
| `tools/audit_probe_detail.py` | 变化站逐阶段明细脚本 |
| `tools/gen_probe_table.py` | 48 站表生成脚本 |

关键代码位置：`lib/providers/catvod_providers.dart:254/261-271`、`lib/catvod/aggregate_search_coordinator.dart:194-196/321-323`、`android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:82/738/767-769/782-783/857/911-916/951-954`、`android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java:92-96/106-112/151/159/224`。

---

## 6. 未解决风险

| 编号 | 风险 | 影响范围 | 证据 |
| --- | --- | --- | --- |
| R3-1 | 隔离名单按 key 匹配，但无「key 不存在」告警；上游改名后隔离静默失效 | 聚合质量（新6V/AiDj 会重新进入聚合） | `identity_stats.txt`、代码 `:268` |
| R3-2 | `player` 前台预算 10 s，实测 Dm84 已用 6.2 s；网盘类（玩偶）因授权阻断未测得 | 播放/线路解析，可能被截断 | `budget_impact.txt`、`player_timing_wogg.log` |
| R3-3 | `home` 前台预算 10 s，历史样本 Dm84 7 933 ms | 慢源首页加载 | P2-04-R1 `dm84_*` 日志 |
| R3-4 | 探针阶段遇 abandoned 会返回 `BusyException` 并记为 FAIL（0 ms），污染站点诊断 | 探针统计与分类（非用户可见） | `probe_run_p2_05_r2.log` 剧圈 search/detail |
| R3-5 | 4 个变化站当前可用性未知（吃瓜/MTV/UC/厂长） | 站源准入判断 | `probe_diff_summary.txt` |

---

## 7. 对 P2-06 的准入建议

1. **可以进入 P2-06**：R2 的三项修复在只读核查下没有发现真实功能退化；搜索路径的 busy/预算/隔离行为与设计一致。
2. **建议先补两个"低成本护栏"再做新功能**：
   - R3-1：隔离名单与配置做差集，缺 key 时打告警（不自动修复）。
   - R3-4：探针遇 busy 时记录为 `BUSY` 而不是 `FAIL`，避免误导后续审计。
3. **P2-06 若涉及播放入口**，需要先解决 R3-2 的验证前提（夸克授权），否则 10 s 预算对网盘播放的影响始终是未证伪风险。
4. **不建议**在本阶段结论基础上调整任何白名单或预算数值——现有证据只能说明"没有观察到截断"，不能说明"不会截断"。
5. `吃瓜`/`MTV`/`UC`/`厂长` 的当前可用性建议在下一阶段用一次真实搜索（非探针）验证，而不是靠探针预算结论。

---

本阶段到此停止：未进入 P2-06，未修改任何生产代码、配置、白名单、订阅或 APK。
