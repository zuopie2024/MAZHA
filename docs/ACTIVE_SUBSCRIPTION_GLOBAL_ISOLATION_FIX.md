# 当前订阅源全局隔离：修复报告（B2 · P0）

- 基线：`092cebb`（B 阶段收口）· 审计见 `ACTIVE_SUBSCRIPTION_GLOBAL_ISOLATION_AUDIT.md`
- 修复后：`versionCode 2037`（首验）/ `2040`（含 ZXing 修复）· 设备 SM_W9025
- 一句话：**「当前源」从一个 UI 概念变成唯一的全局业务数据源**；启动只解析上一次使用的源，切源带版本号（generation）防迟到覆盖，失败停在 `failed` 不回退合并。

## 1. 改动清单

| 文件 | 改动 | 作用 |
|---|---|---|
| `lib/providers/catvod_providers.dart` | 新增 `ActiveSourcePhase{idle,switching,loading,ready,failed}`、`sourceKeyOf()`（FNV-1a 32 位，前缀 `src_`）、`ActiveSource`、`ActiveSourceController`；`parsedConfigProvider` 改为**只投影当前源**；`activeSubscriptionConfigProvider` = 同义别名 | 唯一 active 状态 + 单一数据源 |
| 同上 | `ActiveSourceController.build()` 只 `ref.read(subscriptionListProvider)` 取 activeUrl（不 watch，避免 `setActive` 自触发二次解析） | 启动不加载全部 |
| 同上 | `_activate()` 内 `PerfProbe.measure('parse.config')` → generation 校验 → `kernel.applyConfig` → `markHealth` → `setActive` → `lastParseProvider.set` → `SOURCE_02_ACTIVE ready key=… sites=… gen=…` | 原子切换 + 可观测 |
| 同上 | 失败路径置 `failed` 并记 `SOURCE_02_ACTIVE failed key=… gen=… err=…`，**不回退合并** | 失败语义正确 |
| 同上 | `aggregateCoordinatorProvider` 增 `ref.listen(activeSourceProvider.select(generation))` → 变化时 `coordinator.cancel()` | 切源取消旧任务 |
| `lib/diag/perf_probe.dart`（新增） | `PerfProbe.instance`：50 ms watchdog 采样事件循环滞后（`lag_max/lag_avg/late_ticks`）、`measure/measureSync/begin/flush(scene)` | 可量化主 isolate 阻塞 |
| `lib/diag/diag_log.dart` | 每行 `writeAsStringSync(flush:true)` → 内存缓冲 + 200 ms 批量落盘，新增 `sourceLogFlushNow()`，超 64 KB 单行立即写 | 去掉高频日志的同步 IO 抖动 |
| `lib/providers/history_providers.dart` | `WatchRecord` 增 `sourceKey`；`key` 规则：网盘 canonical 身份仍**全局唯一**，普通记录为 `sourceKey|siteKey|vodId|flag|episodeUrl`；`findEpisode()` 先 canonical 后字段比较 | 记录归属当前源且不破坏既有身份 |
| `lib/providers/history_scope.dart`（新增） | `visibleWatchHistoryProvider`（无 active 源返回空；有 sourceKey 只显示同源；旧记录按 siteKey 判定）、`latestRecordProvider` | 记录页按源隔离 |
| `lib/ui/history/history_view.dart`、`lib/ui/player/player_view.dart` | 前者改读 `visibleWatchHistoryProvider`；后者写入时带 `sourceKey` | 页面与写入两侧对齐 |
| `lib/ui/subscription/subscription_view.dart` | 4 处最小改动（`add`→`reloadCurrent()`；切换→`switchTo(url)`；删除→`reloadCurrent()`；「重新解析」→`reloadCurrent()`），diff **+4/−9** | 添加/切换/删除/重解析都走同一控制器 |
| `lib/catvod/catvod_repository.dart` | 搜索原始串 > 64 KB 走 `Isolate.run(decodeKernelJson)`，否则内联；`PerfProbe` 埋点 `search.decode.*` / `search.vodFromJson` | 大 JSON 解码离开主 isolate |
| `lib/catvod/aggregate_search_coordinator.dart` | 汇总行后 `PerfProbe.instance.flush('agg sid=…')` | 搜索期指标落盘 |
| `lib/main.dart` | `ensureInitialized()` 后 `PerfProbe.instance.startWatchdog()` | 启动即采样 |
| `test/active_source_isolation_test.dart`（新增） | 6 例：`sourceKeyOf` 稳定/区分/空串；启动只解析当前源；A→B→C 且 B 迟到被丢弃；失败停 `failed` 且不改写 activeUrl；记录按源过滤；无源返回空 | 隔离逻辑单测 |

**未改动**：`android/`、`spider/`、`pubspec.yaml`、`lib/ui/player/**` 布局与手势、`lib/ui/pan/pan_qr_login_*`、Spider 生命周期与并发 6。

## 2. 状态机

```
idle ──switchTo/reloadCurrent──► switching ──► loading ──► ready
                                              └──────────► failed（保留 url，不回退合并）
ready ──切源──► switching（generation+1，旧 generation 的返回被丢弃）
```

- **generation**：每次 `_activate` 自增；返回时 `gen != _generation` 直接丢弃，杜绝 A→B→C 的迟到覆盖。
- **失败**：`failed` + `error`，`config` 清空（防止旧站点冒充新源），`subscriptionList.activeUrl` 保持不变。
- **取消**：generation 变化 → `coordinator.cancel()`，与 B 阶段的 `AGG life … state=cancel-result stopped=true` 一致。

## 3. 真机证据（W25 · SM_W9025）

| 场景 | 日志 | 结论 |
|---|---|---|
| 冷启动（当前源 = 饭太硬 49 站） | `SOURCE_02_ACTIVE ready key=src_c60b454b sites=49 gen=1 parse=673ms total=1529ms` | 只解析 1 条，无 merge |
| 切到多仓（280 站） | `key=src_b7430506 sites=280 gen=2 parse=8121ms total=9616ms` | 切换后全站数据随之更换 |
| 再切回 49 站 | `key=src_c60b454b sites=49 gen=3 parse=611ms total=1113ms` | 可来回切 |
| 强杀重启（上次为 280 站） | `key=src_b7430506 sites=280 gen=1 parse=16387ms total=17503ms` | 恢复上次源，且 gen 归 1（新进程） |
| 连续 46 条启动/切换记录 | `docs/evidence/source_p7_b2_isolation/device_active_source.txt` | 每次启动只有 1 条 `gen=1` |
| 失败源（服务端 504） | `SOURCE_02_ACTIVE failed key=src_0f92a1bd gen=7 err=DioException`、`gen=8`；随后源恢复 `gen=9 ready` | 失败不回退合并；恢复后正常 |
| 搜索范围随源变化 | 280 站：`sid=1 kr=… src=107`；49 站：`sid=3 kw=solo src=31` | 搜索只覆盖当前源站点数（107/31 为该源可搜索子集） |
| 切源取消旧任务 | `AGG life sid=3 state=cancel reason=stream-cancelled tasks=6` → 6 条 `stopped=true` | 切源/离页均取消 |

## 4. 自动化与回归

| 项 | 结果 |
|---|---|
| B2 相关四套件（`active_source_isolation` / `aggregate_search_lifecycle` / `history_identity` / `source_sheet_phase`） | **20 passed** |
| 全量 `flutter test` | **564 passed / 16 failed** |
| 基线对照（`git worktree` @ `092cebb`） | **555 passed / 16 failed**，失败清单完全一致（`app_smoke`、`player_tracks` 的 `audioSummary`、`vertical_dock_geometry` ×2、`l10n_coverage`、`source_health_e2e` ×4、`source_health_persistence` ×3） |
| `flutter analyze lib --no-pub` | **243 issues / 0 error** |

## 5. 判定

| 分项 | 状态 | 说明 |
|---|---|---|
| 启动只加载当前源 | **PASS** | 46 条启动记录均单条 `gen=1` |
| 切源原子性与迟到丢弃 | **PASS** | 单测覆盖 A→B→C；真机 gen 递增 |
| 失败不回退 | **PASS** | 504 源 `failed` 后仍保持 activeUrl |
| 观看记录按源隔离 | **PASS** | 单测 4 条记录只显示 2 条；`history_identity` 4 passed |
| 搜索只搜当前源 + 取消旧任务 | **PASS** | `src=107` / `src=31` 随源变化；取消 6/6 |
| 记录随订阅地址迁移（origin） | **NOT STARTED** | 属阶段 A4-MODEL / D 的 `A4'`，本批未做 |
| 大 JSON 解码下沉 isolate | **NOT TESTED** | 本批真机样本单源结果均 < 64 KB，`search.decode.inline` 走了 42/60/22 次，isolate 分支未触发 |

**B2 整批：PARTIAL PASS**（P0 隔离全部达成；迁移与 isolate 分支未验证）。
