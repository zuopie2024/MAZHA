# SOURCE-P2-06-1 实施报告：站源配置版本指纹与旧搜索结果失效保护

- 阶段：`SOURCE-P2-06-1`（P2-06 系列第一批实施，前置基础）
- 基线：规划 `6562d5e`、代码 `52f08fd`（P2-05-R4）；本次提交见 §11
- 范围：只改「配置指纹」这一层。调度器、白名单、隔离名单、预算、状态语义、播放器、导航、TMDB、页面结构全部未动。
- 本文所有结论都标了证据来源：`[代码]` 静态审计、`[单测]` 自动化、`[真机]` adb 现场日志/截图。

---

## 1. 基线核对

| 项 | 实测 | 证据 |
| --- | --- | --- |
| HEAD | `6562d5e`（docs）/ 代码 `52f08fd` | `git log --oneline` |
| 工作区 | `git status --porcelain` 空 | 同上 |
| 设备 | `RFCX61NMQQM`，`versionName=0.1.0` | `adb shell dumpsys package` |
| 装机 APK（改动前） | 17,016,891 B / `6b8d52cc…fce1ca`（与 R4 一致） | `pm path` + `sha256sum` |
| 装机 APK（改动后） | 17,020,899 B / `e5083c13579316635069e38b33a8ef13f26d460c42c101944b3731eae01eecc0` | 同上 |

---

## 2. 审计：旧版本号是怎么算的、用在哪

### 2.1 输入（旧算法）

`lib/config/tvbox_config.dart:40-52`（改动前）：

```dart
String get configVersion {
  final buffer = StringBuffer();
  for (final site in sites) {
    buffer..write(site.key)..write('|')..write(site.api ?? '')..write('|')
          ..write(site.searchable)..write(';');
  }
  return _fnv1a32(buffer.toString());
}
```

**只有三个字段**：`key | api | searchable`。FNV-1a 32、`init=0x811c9dc5`、`prime=0x01000193`、`codeUnits`、`mask=0xffffffff`。

模型里实际存在、且会被内核使用的字段（`lib/config/tvbox_config.dart:112-172`）：
`key / name / type / api / ext / searchable / quickSearch / filterable / playerType`。
其中 `type`（0 xml、1 json、3 内置 spider、4 js）、`ext`（网盘 cookie/线路参数/`{"json":…}`）、`quickSearch`、`playerType` 都直接改变**初始化、搜索、详情回源、播放上下文**，但旧哈希一个都没纳入。`[代码]`

### 2.2 计算位置

- 唯一实现：`TvBoxConfig.configVersion`（getter，纯函数，无缓存）。
- 有效配置的构造：`lib/providers/catvod_providers.dart:135-179`（`subscriptionProvider`）——先按本机停用集合 `disabledSites` 过滤站点，再 `TvBoxConfig(sites: kept, …)` 重建。所以「一份配置的版本」= **启用站点集合**的版本。47 站（禁用 seed）与 48 站在旧算法下就靠这一层区分。

### 2.3 使用位置（改动前，共 4 处）

| 位置 | 用途 |
| --- | --- |
| `lib/providers/catvod_providers.dart:234`（`aggregateSearchProvider`） | 传给协调器 `run(configVersion: …)` |
| `lib/providers/catvod_providers.dart:349`（`searchSessionProvider`） | 同上（搜索页增量流） |
| `lib/ui/search/search_view.dart:119`（`_openHit`） | `isHitStale(hit, 当前版本)`，不一致就拦下并提示 |
| `auditIsolationKeys(configVersion: …)`（护栏 A，R4） | 仅用于日志去重签名 |

### 2.4 `AggregateHit` 生命周期（改动前）

1. 协调器为每条结果写入 `configVersion`（`lib/catvod/aggregate_search_coordinator.dart:407`）；
2. 结果挂在 `SearchSession.hits` 里，随会话流式更新；
3. 用户点海报 → `_openHit` 比较 `hit.configVersion` 与「当前版本」；
4. 不一致 → SnackBar「订阅已更新，这条结果已失效，请重新搜索」，不进入详情。

`identity => '$sourceKey|$vodId'`（`lib/catvod/aggregate_models.dart:31`）与版本号无关：`vodId` 原样保留（玩偶的 `/voddetail/134272.html` 也是原样），不同源同 `vodId` 天然不冲突。

**结论（缺陷确认）**：`ext` 变了（例如网盘线路/授权参数换了）或 `type` 从 3 变 4，`key/api/searchable` 可能一字不变 → 版本号不变 → 旧 hit 仍被当成有效，点开会拿旧 `vodId` 去请求已经变形的站源。`[代码]`

---

## 3. 新指纹设计

### 3.1 纳入字段

**站点段**（每个站点一条记录）：`key`、`type`、`api`、`searchable`、`quickSearch`、`filterable`、`playerType`、`ext`。

**共用段**（整份配置一条）：`spider`（jar/js 入口，决定所有 `csp_*`/js 站的行为）、`hosts`（域名热替换，直接影响抓取）、`parses`（播放解析器，按顺序尝试）。

**明确排除**：

| 字段 | 为什么排除 |
| --- | --- |
| `name` | 仅用于展示；内核按 `key` 找站。改显示名（例如 `AiDj` 的实际名是「❤️AI剧┃弹幕」）不该让所有结果失效 |
| `lives` | 直播列表不影响点播搜索/详情/播放上下文 |
| `wallpaper` / `logo` | 纯 UI |
| TMDB 任何标识 | 本阶段未接入；且身份体系（TMDB id / CatVod `vodId` / `siteKey`）保持三者分离 |
| 用户停用集合本身 | 见 §3.3 的双分量：集合变化体现在 `enabled` 段，而不是混进内容段 |

### 3.2 规范化

1. **站点排序**：按 `key` 升序后再入哈希 → 订阅里换书写顺序不产生新版本。
2. **字段带标签**：每条记录是 `k=…\u0000t=…\u0000a=…\u0000s=…\u0000q=…\u0000f=…\u0000p=…\u0000e=…`，避免「字段挪位」造成假一致。
3. **ext 规范化**：`ext` 是文本（`TvBoxSite.ext` 已由 `_extToText` 把对象 `jsonEncode` 成字符串）。指纹阶段再做一次：若文本以 `{`/`[` 开头且能被 `jsonDecode`，则用**递归键排序的紧凑 JSON** 重新序列化；解析失败或非 JSON 则按原文本（去首尾空白）。→ `{"a":1,"b":2}` 与 `{"b":2,"a":1}` 同版本；嵌套对象同理。
4. **hosts 排序**；`parses` 保留原顺序（解析器按顺序尝试，顺序影响结果）。
5. **流式哈希**：不把整份配置拼成一个长字符串（`ext` 里可能有凭据），而是逐段喂 FNV-1a 32；对外只暴露 8 位十六进制摘要。

### 3.3 双分量与版本串

| 分量 | 覆盖 | 用途 |
| --- | --- | --- |
| `content` | 共用段 + **全量**站点（含被停用） | 识别「订阅内容变了」 |
| `enabled` | 共用段 + **启用**站点 | 识别「用户停用/启用」以及实际参与运行的集合 |

- `version`：没有停用站点时 = `content`（短）；有停用时 = `content.enabled`（两段都参与 stale 比较）。
- 因此：
  - 内容改了 → `content` 变 → `version` 变 → 旧结果 stale；
  - 只停用了某站 → 只有 `enabled` 变 → `version` 也变（有效配置确实变了）→ 旧结果同样 stale；
  - 但日志能区分：`changed=content` / `changed=enabled` / `changed=both` / `changed=none` / `changed=initial`。
- 「47 站（订阅本身没有 seed）」与「48 站但本机停用 seed」：`enabled` 段相同、`content` 段不同 → 版本不同。符合 P2-05 任务 4 的「47 与 48 站不能混同」。`[单测]`

### 3.4 秘密处理

- `ext` **只**作为哈希输入，不进入任何日志/诊断字符串；`ConfigFingerprint.describe()` 只输出 `ver/content/enabled/sites/enabled_sites` 五个字段。
- 单测用 `quark_token_SUPER_SECRET_123` 断言 `describe()` 不含该串、也不含站名。`[单测]`
- 说明：哈希是不可逆摘要，但仍按「不落明文」处理；诊断日志里没有任何 `ext` 片段。

---

## 4. 代码变更位置

| 文件 | 变更 |
| --- | --- |
| `lib/config/config_fingerprint.dart`（新增，~230 行） | `class ConfigFingerprint`（`:28`，`version` `:51`、`describe` `:54`、`changeKindFrom` `:62`）；`fingerprintOf(config, disabledSites:)` `:84`；`_feedShared` `:114`；`_siteBytes` `:135`；`canonicalExt` `:159`；`canonicalJson` `:175`；`_Fnv1a32` 流式哈希 `:217` |
| `lib/config/tvbox_config.dart` | `configVersion` 改为 `fingerprintOf(this).version`（`:44`）；删除旧 `_fnv1a32`（不再有第二套实现） |
| `lib/providers/catvod_providers.dart` | `subscriptionProvider` 内计算一次指纹并写日志（`:144-145`），护栏 A 的审计签名改用新版本（`:148/:169`）；新增 `configFingerprintProvider`（`:181`）与 `configVersionProvider`（`:191`）；`_logFingerprintIfChanged`（`:198`，同版本只打一次）与 `resetFingerprintLogForTest`（`:209`）；两处 `run(configVersion:)` 改读 `configVersionProvider`（`:275/:390`） |
| `lib/ui/search/search_view.dart` | `_openHit` 改读 `configVersionProvider`（`:119`）；stale 时多打一行 `AGG stale hit=… ver_hit=… ver_now=…`（`:123`）——只有日志，不改任何 UI 行为 |
| `test/config_fingerprint_test.dart`（新增） | 21 例，覆盖 §5 全部矩阵 |

调用链（改动后）：

```
订阅解析 parsedConfigProvider
   └─ subscriptionProvider ──(过滤停用站点)──> 有效 TvBoxConfig（列表/首页/搜索派生自它）
   └─ configFingerprintProvider ──> ConfigFingerprint{content, enabled}
          └─ configVersionProvider ──┬─> searchSessionProvider.run(configVersion:)
                                     ├─> aggregateSearchProvider.run(configVersion:)
                                     └─> search_view._openHit → isHitStale
```

---

## 5. 回归矩阵（`[单测]` 全部来自 `test/config_fingerprint_test.dart`）

| # | 场景 | 期望 | 结果 |
| --- | --- | --- | --- |
| 1 | `ext` 改变 | 版本变 | PASS |
| 2 | `type` 3→4 | 版本变 | PASS |
| 3 | `api` 改变 | 版本变 | PASS |
| 4 | `searchable` 1→0 | 版本变 | PASS |
| 5 | `quickSearch` / `filterable` / `playerType` 各自改变 | 四个版本互不相同 | PASS |
| 6 | `spider` / `hosts` / `parses` 改变 | 版本变 | PASS |
| 7 | `parses` 顺序调换 | 版本变（顺序语义） | PASS |
| 8 | 显示名改变（`AiDj` → `❤️AI剧┃弹幕`） | 版本**不变**（内核按 key 找站，name 只做展示） | PASS |
| 9 | `ext` JSON 键顺序不同 | 不变 | PASS |
| 10 | 嵌套 `ext` 键顺序不同 | 不变 | PASS |
| 11 | 站点书写顺序不同 | 不变（按 key 排序） | PASS |
| 12 | `hosts` 顺序不同 | 不变 | PASS |
| 13 | `lives` 变化 | 不变（不影响点播） | PASS |
| 14 | 同一配置重复计算 5 次 | 稳定 | PASS |
| 15 | 停用 seed | 版本变，`changeKindFrom = enabled`，`enabledCount=2/3` | PASS |
| 16 | 「停用 seed」 vs 「订阅里本就没有 seed」 | `enabled` 段相同、`content` 段不同 → 版本不同 | PASS |
| 17 | 内容字段变化 | `content` 变，`changeKindFrom ≠ enabled` | PASS |
| 18 | 完全相同 | `changed=none`；无停用时 `version == content` 且不含 `.` | PASS |
| 19 | `describe()` 与秘密 | 不含 token、不含站名 | PASS |
| 20 | `isHitStale`：不同版本 true / 相同 false / 空版本 false | 与改动前语义一致 | PASS |
| 21 | 玩偶路径式 `vodId` + 跨源同 `vodId` | 原样保留；`identity` 不同 | PASS |

聚合/调度回归：`flutter test test/config_fingerprint_test.dart test/aggregate_search_coordinator_test.dart test/isolation_guardrail_test.dart test/vertical_dock_geometry_test.dart` → **85 passed**（21 + 21 + 6 + 37）。`flutter analyze lib` → **168 issues / 0 error**（与基线同数，无新增）。`[单测]`

---

## 6. 真机证据

设备竖屏 1856×2160，release APK `e5083c13…eecc0`。

### 6.1 冷启动：指纹格式与双分量（`docs/evidence/source_p2_06_1/config_fingerprint_boot.log`）

```
AGG config ver=3f2d72b0.c22a73a8 content=3f2d72b0 enabled=c22a73a8 sites=48 enabled_sites=47 changed=initial
AGG isolate ok ver=3f2d72b0.c22a73a8 known=新6V,AiDj
```

- `sites=48 / enabled_sites=47`：与设备上 `site_disabled=["seed"]` 一致；
- `content` 与 `enabled` 是**两个不同的摘要**，说明双分量确实分开算；
- 护栏 A（R4）的 `AGG isolate` 也跟着用新版本串，去重签名没有失效。`[真机]`

### 6.2 配置不变：搜索上下文保持（`search_ver_v1.log`、`same_config_detail_ok.log`、`ui_detail_same_config.png`）

```
AGG summary sid=1 kw=救下蛟龙我坐拥整片大海 ver=3f2d72b0.c22a73a8 src=8 hit=1 empty=5 … n=1 ms=3961
（点海报）detail[玩偶] ids=[/voddetail/134272.html] -> 459B
```

同一会话内点结果 → 正常进入玩偶详情（路径式 `vodId` 原样传给内核），日志里**没有** `AGG stale`。即：配置没变，结果不会被误判失效。`[真机]`

### 6.3 配置变化：指纹按 `enabled` 分量变化（`config_change_enabled.log`、`ui_site_disabled.png`）

在「切换播放源」面板里长按一个站点（本机开关，不改订阅内容）停用它：

```
AGG config ver=3f2d72b0.bd0d14bf content=3f2d72b0 enabled=bd0d14bf sites=48 enabled_sites=46 changed=enabled
AGG isolate ok ver=3f2d72b0.bd0d14bf known=新6V,AiDj
```

- `content` 段**逐字未变**（`3f2d72b0`）→ 内容没动；
- `enabled` 段变化（`c22a73a8` → `bd0d14bf`）、`enabled_sites` 47→46；
- `changed=enabled` 明确区分「用户停用」与「内容变化」。恢复启用后回到 `c22a73a8`（`restore_and_research.log`）。`[真机]`

### 6.4 配置变化后旧结果的处置（`ui_results_after_change.png`、`restore_and_research.log`）

真机实测结论与设计预期一致、但**比 stale 拦截更早**：

- 配置一变，`searchSessionProvider` 立刻重建 → 页面进入重新搜索态（截图 `ui_stale_attempt.png` 显示骨架屏「正在 8 个源搜索中」）；
- 因此在旧列表上再点同一坐标，打开的是**新会话**里的另一条结果（`detail[视界] ids=[84157] -> 9449B`，飞虎之壮志英雄粤语），不是旧 hit —— 文件名如实写作 `tap_after_change_new_session.log` / `ui_tap_after_change_new_hit.png`；
- 恢复配置后 `sid=5` 的 summary 版本回到 `3f2d72b0.c22a73a8`，与新指纹一致。`[真机]`

**诚实标注（NOT_TRIGGERED_ON_DEVICE）**：SnackBar「订阅已更新…」这条分支在本机型上没能现场触发，原因是**旧 hit 在 UI 层已被会话重建丢弃**，用户点不到它们。该分支的行为由 3 条单测（`isHitStale`）保证，且 P2-06-2 引入持久化结果后会成为主路径（那时没有会话重建这一层保护）。这条不写成 PASS。

---

## 7. 修改前后行为对照

| 场景 | 改动前 | 改动后 |
| --- | --- | --- |
| `ext` 改了（线路/网盘参数） | 版本不变 → 旧 hit 仍"有效" | 版本变 → 旧 hit stale / 会话重建 |
| `type` 3→4、`quickSearch`、`playerType` 改了 | 版本不变 | 版本变 |
| `spider`/`hosts`/`parses` 改了 | 版本不变 | 版本变 |
| 显示名改了 | 版本不变 | 版本不变（明确不纳入） |
| 站点在订阅里的书写顺序变了 | **版本变**（旧算法按列表顺序拼串） | 版本不变（按 `key` 排序） |
| `ext` 里的 JSON 键顺序变了 | 版本不变（旧算法根本没纳入 `ext`） | 版本不变（规范化后仍然等价） |
| 用户停用某站 | 版本变（但无法区分原因） | 版本变，日志 `changed=enabled` 可区分 |
| 47 站 vs 48 站 | 版本不同 | 版本不同（`content` 段不同） |
| 日志里的诊断信息 | 只有 8 位版本号 | `ver/content/enabled/sites/enabled_sites/changed`，无任何 `ext` 明文 |
| 调度/预算/隔离/状态语义 | — | **逐字未改** |

---

## 8. 保护范围核实

`git diff --stat` 本阶段只涉及上述 5 个文件（4 改 1 增 + 1 个新增测试）。以下路径**零改动**（命令输出为空）：

```
git diff <base>..HEAD -- android/ lib/catvod/aggregate_search_coordinator.dart \
  lib/catvod/aggregate_models.dart lib/catvod/catvod_repository.dart \
  lib/providers/subscription_providers.dart lib/ui/detail lib/ui/player lib/ui/shell \
  test/aggregate_search_coordinator_test.dart test/isolation_guardrail_test.dart
```

即：`SpiderTaskScheduler`、`CatVodEngine`、`ProbeAnalysis`（Java 侧一行未动）、`kAggregateFirstBatch`、`kAggregateQualityIsolated` 及其行为、9 s/15 s/10 s 预算、BUSY/TIMEOUT/EMPTY/FAILED 语义、QuarkTvAuth / `_playQuark*` / `pan_identity.dart`、播放器、导航、TMDB、详情 UI 全部保持不变。

---

## 9. 未完成 / 遗留

| 项 | 状态 | 说明 |
| --- | --- | --- |
| stale SnackBar 真机触发 | NOT_TRIGGERED_ON_DEVICE | 见 §6.4：配置变化即重建会话，旧 hit 不可达；单测覆盖该分支 |
| 订阅「内容变化」（ext/type/api）真机证据 | 未做 | 需要改远端订阅内容；本阶段只在单测里覆盖，避免改动用户订阅 |
| 指纹碰撞 | 未评估 | FNV-1a 32 与旧实现同族；如需更强可换 SHA-256（本阶段不做，避免引入依赖） |

---

## 10. 结论

1. 旧 `configVersion` 只覆盖 `key|api|searchable` 是真实缺陷：`ext/type/quickSearch/playerType/spider/hosts/parses` 变了都不会让结果失效。`[代码]`
2. 新指纹把上述字段全部纳入，用「站点按 key 排序 + ext 递归键排序 + 字段标签」做规范化，做到「实质变化必变、顺序变化不变」。`[单测]`
3. 双分量（`content` / `enabled`）既能区分「内容变了」和「用户停用」，又保证两种变化都会让旧结果失效；47 站与 48 站不会被混同。`[单测][真机]`
4. 秘密（ext 里的 token/cookie）只进哈希、不进日志。`[单测]`
5. 真机验证：冷启动指纹格式正确、配置不变时上下文保持、停用站点时 `changed=enabled` 且 `content` 不变、恢复后版本回到原值。`[真机]`

---

## 11. 交付清单

| 项 | 值 |
| --- | --- |
| 代码提交 | 见 `git log`（本报告与代码分开提交） |
| 报告提交 | 本文件 + `docs/evidence/source_p2_06_1/` |
| APK | 17,020,899 B / `e5083c13579316635069e38b33a8ef13f26d460c42c101944b3731eae01eecc0` |
| 装机校验 | `pm path` → `sha256sum` 与宿主一致；`lastUpdateTime=2026-11-10 12:17:33` |
| 证据目录 | `config_fingerprint_boot.log`、`search_ver_v1.log`、`same_config_detail_ok.log`、`config_change_enabled.log`、`restore_and_research.log`、`tap_after_change_new_session.log`、`ui_search_page.png`、`ui_results_v1.png`、`ui_detail_same_config.png`、`ui_source_sheet.png`、`ui_site_disabled.png`、`ui_results_after_change.png`、`ui_tap_after_change_new_hit.png`、`ui_stale_attempt.png` |
| 工作区 | 提交后 `git status --porcelain` 为空 |
