# SOURCE-P2-08B1 — 播放诊断记录核心实现

> 范围：把 `docs/SOURCE_P2_08_PLAYBACK_OBSERVABILITY_PLAN.md` 的设计落成**可运行的本地诊断记录核心**。
> 本轮不做设置页、不做导出 UI、不做全站源兼容性治理，也不改代理/播放策略。
> 基线：`33b10f4`（`33b10f4565d1efca687c72d528901f5306735e8d`，代码 `af81522` + 文档 `33b10f4`）。

## 1. 结论（先给判定）

| 项 | 结果 |
| --- | --- |
| 13 类事件模型 | ✅ 全部定义，逐事件白名单 |
| 五态区分（success/failed/not_applicable/not_tested/unobserved） | ✅ 原样落盘，不归一 |
| 会话 `sid` 关联 | ✅ 页面进入即开会话；切集只 `ep+1` |
| 代理侧 3 事件（master/variant/segment） | ⛔ **NOT_WIRED**（本轮禁止改 Kotlin 代理），只能 `matchByTime` 近似 |
| 白名单隐私（不含 URL/path/查询值/凭据） | ✅ 字段级白名单 + 值级拒收 |
| 本地 JSONL / 1 MB / 两轮 / 7 天 / 内存 500 | ✅ 单元测试 T08–T11 覆盖 |
| 写失败不影响播放 | ✅ `writeFailures` 计数，异常全吞 |
| 新增测试 | ✅ 13/13 |
| 既有回归 | ✅ LogSafe 28 / SniffLog 60 / PanLog 84 / `flutter test` 263 通过（1 个既有失败） |
| 真机事件落盘 | ✅ 7 条真实事件（见 §7） |

## 2. 设计条目 ↔ 实际代码映射

| 设计条目（P2-08 §） | 实现位置 |
| --- | --- |
| §5.2 公共字段 `ts/sid/ep/evt/stage/outcome/site/flag/app/cfg` | `lib/diag/diag_event.dart` `DiagRecord.toJson()` |
| §5.3 13 类事件与专属字段 | `kDiagEventKeys`（逐事件白名单表） |
| §5.4 五态互斥 | `enum DiagOutcome`（`success/failed/notApplicable/notTested/unobserved`） |
| §6 字段白名单 + 派生规则 | `DiagUrlSummary.of()` / `registrableDomain()` / `redactText()` / `DiagErrorSummary.of()` |
| §6 禁写键 | `kDiagForbiddenKeys`（`url/uri/path/query/fragment/headers/cookie/authorization/pwd/pwdid/passcode/fid/token/share/shareid/...`） |
| §7 存储（JSONL 逐行、1 MB、两轮、7 天） | `lib/diag/diag_store.dart` `DiagFileStore` |
| §7 串行写入 / 写失败计数 | `DiagFileStore.append()` 的 `_queue` + `writeFailures` |
| §5.5 代理事件近似关联（`corr=time`） | `PlaybackDiag.matchByTime()`（±`correlationWindow`，返回副本并打 `corr=time`） |
| §7 内存最近 500 条 | `PlaybackDiag._recent` + `maxMemory` |

## 3. 13 类事件的实际触发位置

见证据 `p08b1_event_map.csv`（逐条给到文件:行号）。摘要：

| 事件 | 触发点 | 是否本轮接线 |
| --- | --- | --- |
| `source_selected` | `player_view.dart:185`（进入播放页） | ✅ |
| `detail_started` | `catvod_repository.dart:690` | ✅ |
| `detail_completed` | `catvod_repository.dart:724`（`finally`，抛错则 `failed`） | ✅ |
| `player_started` | `player_view.dart:191` | ✅ |
| `player_url_returned` | `catvod_providers.dart:528` | ✅ |
| `player_url_empty` | `catvod_providers.dart:510` | ✅ |
| `media_type_detected` | `player_facade.dart:144`（与 B2-1 的 `formatHint` 同一判据） | ✅ |
| `hls_master_received` | 代理层（Kotlin `HlsProxy`） | ⛔ NOT_WIRED |
| `hls_variant_received` | 代理层（Kotlin `HlsProxy`） | ⛔ NOT_WIRED |
| `hls_segment_received` | 代理层（Kotlin `MediaStreamProxy`） | ⛔ NOT_WIRED |
| `player_initialized` | `player_stage.dart:263`（`dur_ms/width/height` 真实值） | ✅ |
| `playback_error` | `catvod_providers.dart:559` / `player_facade.dart:173` / `player_stage.dart:296` | ✅ |
| `playback_released` | `player_view.dart:208`（`dispose`） | ✅ 已接线，真机未触发（R2） |

> 代理侧三事件本轮**不接线**：本轮硬性禁止修改 `ProxyServer`/`HlsProxy`/`MediaStreamProxy`。
> 设计里这三条本来就只能按 `host_domain + ±3 s` 近似归并（B1 URI 契约冻结、不得注入 `dsid`），
> 因此即使不接线，也不影响其余 10 条事件的真实关联。

## 4. 数据结构与存储路径

- 路径：`/storage/emulated/0/Android/data/com.m3catvod/files/playback_diag.jsonl`
  （`kDefaultDiagPath`；测试可注入任意路径）。
- 一行一条 JSON，字段顺序即白名单顺序：
  `ts, sid, ep, evt, stage, outcome, site, flag, app, cfg` + 本事件专属字段。
- `ts` 为 UTC ISO8601（`DateTime.toUtc().toIso8601String()`）。
- 轮转：`playback_diag.jsonl` → `.1`；只有两代（`maxRotations = 1`），最老一代删除。
- 保留：`open()` 时清理修改时间早于 7 天的诊断文件。
- 内存：`_recent` 环形保留最近 500 条（供未来的"诊断页"读取，本轮不接 UI）。

## 5. 隐私白名单

**允许的 URL 摘要**：`scheme` / `host_domain`（eTLD+1，内置多段后缀表 `com.cn/net.cn/.../co.uk`）/ `port` / `ext` / `len` / `qkey_count`（只给键的**个数**，不给键名，也不给值）。

**禁止落盘**：完整 URL、path、query（键名与值都不写）、fragment、Cookie、Authorization、pwd/pwdId/passcode、fid、分享 ID、token、sign、hash、原始请求/响应头、原始异常文本。

三道防线：
1. `kDiagEventKeys`：只允许白名单字段进入记录；
2. `kDiagForbiddenKeys`：即使调用方误传也会被丢弃并计入 `droppedKeys`；
3. `_sanitizeValue`：值里出现 `://`、`cookie`、`pwd=`、`fid=`、`token=`、`sign=`、`hash=` 一律丢弃；错误摘要走 `redactText()`（去 `https?://\S+`、32+ 位 hex、敏感键值）。

## 6. 测试：13 项新用例 + 既有回归

新增 `test/playback_diag_test.dart`（13 项，全部通过，见 `p08b1_flutter_tests.txt`）：

| 用例 | 断言要点 |
| --- | --- |
| T01 | 13 类事件都能构造，且序列化键集合 == 白名单 |
| T02 | 五态原样落盘，不归一成 success/failed |
| T03 | 每个会话独立 `sid`，`ep` 只在会话内递增、新会话归零 |
| T04 | ±3 s 边界命中，越界不命中，命中项带 `corr=time` |
| T05 | URL 只留 scheme/host_domain/port/ext/len/qkey_count |
| T06 | 分享 ID/pwd/fid/token/Cookie/Authorization 全局扫描 0 命中 |
| T07 | 50 条并发写后每行都是合法 JSON（串行化生效） |
| T08 | 单文件写满 1 MB 即轮转为 `.1` |
| T09 | 只保留当前文件 + 一代轮转，最老一代被删除 |
| T10 | 8 天前的诊断文件在 `open()` 时被清理 |
| T11 | 内存最多 500 条，超出丢最旧 |
| T12 | 写入失败只计数（`writeFailures`），不向调用方抛异常 |
| T13 | `dispose` 后不再写入，队列已排空 |

既有回归（同机实测，见 `p08b1_jdk_regressions.txt`）：`LogSafeSelfTest` 28 passed / `SniffLogSelfTest` 60 passed / `PanLogSelfTest` 84 passed，三个 `RESULT=PASS`。

`flutter test` 全量：**263 通过 / 1 失败**。唯一失败是既有 `test/app_smoke_test.dart: app shell renders with kernel-backed data`（`WebViewPlatform.instance` 未注入，本轮之前即失败；本轮 263 = 基线 250 + 13）。

`flutter analyze lib`：**168 issues / 0 error / 0 warning**（与 B2-1 基线同口径，全部为 info 级历史遗留）。

## 7. 真机：真实事件记录

- APK：`17,090,455 B` / `13A1D5195E3173F947E6CC18A4E7167B407C91602B77A1E7B6F657CEC0151AE0`
- 安装：`adb install -r` Success，`lastUpdateTime=2026-11-11 15:41:50`
- 场景：视界线路「黑色五叶草 第二季 第01集」真实起播
- 落盘：`playback_diag.jsonl` 1,996 B / 7 条（见 `p08b1_device_events.jsonl`）

实测序列（原文摘录）：

```json
{"ts":"2026-11-11T07:43:01.233793Z","sid":"-","ep":0,"evt":"detail_started","stage":"detail","outcome":"success","site":"视界","flag":"","app":"","cfg":"fp2:caa8f739...","id_kind":"vod","id_len":5,"ms":0}
{"ts":"2026-11-11T07:43:01.411758Z","sid":"-","ep":0,"evt":"detail_completed","stage":"detail","outcome":"success","site":"视界","flag":"","app":"","cfg":"fp2:caa8f739...","ms":178}
{"ts":"2026-11-11T07:43:15.390986Z","sid":"ffad15cf","ep":0,"evt":"source_selected","stage":"resolve","outcome":"success","site":"视界","flag":"FF有广","app":"","cfg":"fp2:caa8f739...","id_kind":"episode","id_len":80}
{"ts":"2026-11-11T07:43:15.391042Z","sid":"ffad15cf","ep":0,"evt":"player_started","stage":"playback","outcome":"success","site":"视界","flag":"FF有广","app":"","cfg":"fp2:caa8f739...","ep_len":4,"ms":0}
{"ts":"2026-11-11T07:43:16.151873Z","sid":"ffad15cf","ep":0,"evt":"player_url_returned","stage":"resolve","outcome":"success","site":"视界","flag":"FF有广","app":"","cfg":"fp2:caa8f739...","kind":"other","parse":0,"ms":710,"scheme":"http","host_domain":"127.0.0.1","port":9978,"ext":"-","qkey_count":3,"len":322}
{"ts":"2026-11-11T07:43:16.162209Z","sid":"ffad15cf","ep":0,"evt":"media_type_detected","stage":"playback","outcome":"success","site":"视界","flag":"FF有广","app":"","cfg":"fp2:caa8f739...","kind":"hls","by":"url","hint":"hls"}
{"ts":"2026-11-11T07:43:18.985638Z","sid":"ffad15cf","ep":0,"evt":"player_initialized","stage":"playback","outcome":"success","site":"视界","flag":"FF有广","app":"","cfg":"fp2:caa8f739...","ms":2823,"dur_ms":1449657,"width":1920,"height":1080}
```

要点：
- 没有出现任何完整 URL / path / 查询值；代理地址只留 `host_domain=127.0.0.1 / port=9978 / len=322 / qkey_count=3`。
- `detail_*` 的 `sid` 是 `-`（此时还没进播放页、没有会话），这是设计允许的"无会话"占位，不伪装成某个会话。
- `cfg` 与设备 `AGG config ver=` 同源（`fp2:caa8f739…`），证明记录对得上当前生效配置。
- `kind` 在 `player_url_returned` 是 `other`（URL 是本地代理、无扩展名），随后 `media_type_detected` 用与 B2-1 相同的判据纠正为 `hls` —— 两条事件合起来才是完整判断，**不合并、不猜**。

## 8. 写入失败处理

- `append()` 全程 `try/catch`：目录创建失败、`writeAsStringSync` 失败、轮转失败都只 `writeFailures++`，**绝不向调用方抛出**（T12）。
- 队列是 `Future` 串联，单条失败不会卡住后续写入。
- 诊断关闭（`enabled=false`）后 `emit` 直接返回并 `skippedWhenDisabled++`，不产生 I/O。

## 9. 资源占用与轮转

- 单元测试实测（Windows 宿主，临时目录）：写满 1 MB → 生成 `.1`，只保留两代（T08/T09）；8 天前文件被清理（T10）；内存 500 条上限（T11）。
- 真机单次播放场景：7 条事件 / 1,996 B，`/storage/emulated/0/Android/data/com.m3catvod/files/` 下只有一个文件、无 `.1`（远未到 1 MB）。
- 每条约 250–290 B，1 MB ≈ 3,700 条 ≈ 数百次播放。

## 10. 保护范围与未完成项

**改动文件（5 改 4 增）**

```
lib/diag/diag_event.dart            新增
lib/diag/diag_store.dart            新增
lib/diag/playback_diag.dart         新增
test/playback_diag_test.dart        新增
lib/catvod/catvod_repository.dart   +48/-19（detail 计时 + 两事件）
lib/providers/catvod_providers.dart +58/-0（URL 摘要事件 + 错误摘要 + cfg 注入）
lib/ui/player/player_view.dart      +33（会话开关 + 释放）
lib/ui/player/controller/player_facade.dart +25（媒体类型 + prepare 失败）
lib/ui/player/widgets/player_stage.dart     +24（初始化成功 + 失败）
```

未触碰：`android/**`（含代理、Media3、Sniffer）、`pubspec.yaml`、`spider/**`、TMDB、导航与主题、聚合白名单、健康度、Scheduler、Quark 链路。

**未完成项 / 风险**

- **R1（NOT_WIRED）**：`hls_master_received` / `hls_variant_received` / `hls_segment_received` 三条代理事件未接线（本轮禁止改 Kotlin）。影响：清单/分片层只能靠 `matchByTime` 近似，无法逐条归到某个 `sid`。
- **R2（真机未观测到 `playback_released`）**：代码已接线（`player_view.dart:208`），但该构建里从播放页返回后 `PLAYER page dispose` 未出现（页面未被销毁，沿用既有导航/keep-alive 行为），因此没有真机样本；释放路径由 T13 覆盖。**没有把它写成"已验证"**。
- **R3（`app` 字段为空）**：本轮没有可靠的 `versionName+versionCode` 注入点，宁可留空也不硬编码；`cfg` 已真实注入。
- **R4（`detail_completed` 不带 `ep_count/flag_count`）**：当前 `Vod` 结构在展开网盘分享前后不一致，先不写，避免用 0 冒充真实值。
- **R5（事件量）**：一次播放 7 条事件，1 MB 上限下约 3,700 条，够用；若将来接上代理三事件，量级会上升一个数量级，需要重新核对轮转频率。
- **R6（未做 UI）**：设置页开关与导出界面按本轮边界未做，开关目前只能代码内改 `PlaybackDiag.instance.enabled`。

## 11. 提交

- 代码提交：见本次 `git log` 的 `feat(diag): SOURCE-P2-08B1 播放诊断记录核心`。
- 文档与证据：`docs/SOURCE_P2_08B1_IMPLEMENTATION.md` + `docs/evidence/source_p2_08b1/`（`p08b1_baseline.txt`、`p08b1_event_map.csv`、`p08b1_flutter_tests.txt`、`p08b1_jdk_regressions.txt`、`p08b1_device_events.jsonl`）。
- 工作区在两次提交后应为 clean；`android/`、`pubspec.yaml`、`spider/` 的 diff 为空。
