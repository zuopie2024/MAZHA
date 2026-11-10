# SOURCE-P2-06-2｜站源健康度与动态准入状态机

> 阶段口径：只做「配置指纹算法评估 + 站源健康度状态机 + 聚合准入接入」。
> 不扩充白名单、不接 TMDB、不改播放器/导航/详情 UI、不改调度器与预算、不进入 P2-06-3。

## 1. 基线与环境

| 项 | 值 |
| --- | --- |
| 阶段基线（用户指定） | R3 `3c712ac`；P2-06-1 代码 `7bd98bb`、报告 `229fa47` |
| 本阶段前置提交 | `ad29e3c`（配置指纹改用 SHA-256，独立可测） |
| 工作区（开工） | clean |
| 设备 | SM-W9025 / Android 15 / `RFCX61NMQQM` |
| 开工时 APK | 17,020,899 B / `e5083c13579316635069e38b33a8ef13f26d460c42c101944b3731eae01eecc0` |
| 本阶段 APK | 17,034,407 B / `32fcf79eab4241504c64d66c055aa67f2e3bcc93f2eb0898f98621e1d6b8f364`（`lastUpdateTime=2026-11-10 12:43:13`） |
| Flutter / adb | `D:\dev\flutter\bin\flutter.bat` / `D:\dev\android-sdk\platform-tools\adb.exe` |

## 2. 首个任务：FNV-1a 32 指纹风险与升级决策

### 2.1 五个问题的结论

1. **碰撞风险**：`content` 与 `enabled` 各只有 **32 bit**（8 hex）。当用户没有停用任何站点时，`version` 就是单个 32 位串；48 站规模的配置集合，生日碰撞门槛约 2^16 次配置变更量级；而 `ext` 文本可由上游订阅控制，构造同哈希输入在算力上完全可行。风险不只是「偶然碰撞」，还包括**上游可控的人为碰撞**。
2. **是否已有 SHA-256 实现**：有。`M3CatVod/pubspec.lock` 里 `crypto 3.0.8` 已是 **transitive** 依赖（dio 5.11.1 引入），本地 pub cache 同时存在 `crypto-3.0.7` / `crypto-3.0.8`，因此把它提为直接依赖 `crypto: ^3.0.7` 后 `flutter pub get --offline` 直接通过，**不需要联网、不引入新包、不增大依赖面**。
3. **升级成本与必要性**：成本≈0（依赖已在树内；改动集中在一个文件 + 22 个单测）；必要性=高（32 bit 既不够抗碰撞，也不足以承载「配置变了旧结果必须失效」这条硬约束）。结论：**升级**。
4. **是否需要算法版本前缀**：需要。加 `fp2:` 前缀后，新旧指纹串永不可能相等 —— 算法升级本身就等价于「所有旧 `AggregateHit` 作废」，无需迁移分支，也不会出现「新算法算出的串恰好等于旧串」而被误判有效。前缀同时让日志一眼可辨算法代次。
5. **升级后如何避免旧结果被误判有效**：靠前缀隔离（旧串无 `fp2:`，`isHitStale` 必然判 stale），而不是靠把新算法硬凑成旧格式 —— 后者正是本阶段明确禁止的「新旧算法混用」。

### 2.2 指纹 v2 实现（提交 `ad29e3c`）

- `lib/config/config_fingerprint.dart`
  - 新增 `const String kConfigFingerprintPrefix = 'fp2';`、`const int kFingerprintHexLength = 32;`（SHA-256 截断 128 bit）。
  - `fingerprintOf` 的哈希后端由 `_Fnv1a32` 换成 `_Sha256Builder`：`sha256.startChunkedConversion(_sink)`，`addField/addText/absorbBytes/absorb` 流式写入（不物化长串），`digest` 惰性关闭输入后取前 32 个 hex。
  - `ConfigFingerprint.version` = `'fp2:<content>'`（无停用）或 `'fp2:<content>.<enabled>'`（有停用）。
- 语义不变的部分（沿用 P2-06-1）：`content` 覆盖 `spider/hosts/parses` + 每站 `key/type/api/ext/searchable/quickSearch/filterable/playerType`；`enabled` 只覆盖「哪些 key 被启用」；`name` 与 `lives` 不进指纹；`ext` 是 JSON 时按键递归排序后再哈希，非 JSON 时按 trim 后原文。

## 3. 健康度数据模型（`lib/catvod/source_health.dart`）

纯 Dart，无 Flutter/UI/内核依赖，可单测。

- `enum SourceHealthState { verified, authRequired, candidate, unhealthy, special }`
- `enum PlaybackLevel { notTested, playUrlReturned, playUrlResolved, playerPrepared, playbackStarted }`
- `enum HealthOutcome { hasResults, empty, timeout, failed, busy, needsAuth, notParticipating, qualityIsolated }`
- 阈值：`kHealthTimeoutThreshold = 3`、`kHealthFailureThreshold = 3`、`kHealthRecoveryPromotions = 2`、`kHealthHalfOpenAfter = Duration(hours: 24)`
- `SourceHealthRecord` 字段：`siteKey`、`configVersion`、`state`、`manualIsolated`、`manualReason`、`lastSearchSuccessAt`、`lastDetailSuccessAt`、`lastEmptyAt`、`lastBusyAt`、`lastNeedsAuthAt`、`unhealthySince`、`updatedAt`、`consecutiveTimeouts`、`consecutiveFailures`、`consecutiveFaults`、`consecutiveSuccesses`、`searchSuccessCount`、`detailSuccessCount`、`playback`、`lastChangeReason`
- `canParticipateAt(now)`：人工隔离 → 不参与；`unhealthy` → 不参与，但**降级满 24 h 放行一次半开试探**；其余状态参与。
- `SourceHealthStore`：`bindConfigVersion`、`recordOf`、`canParticipate/canParticipateAt`、`rank`、`recordSearch`、`recordDetail`、`recordPlayback`、`isolateManually`、`releaseManualIsolation`、`canHalfOpen`、`displayReason`。

### 3.1 一个必须记住的设计教训

若只用「连续超时」与「连续异常」两个独立计数器，**超时/异常交替出现的站点永远不会降级**（每次交替都把对方的连续计数清零）。因此补充 `consecutiveFaults`（两类之和）作为降级阈值，`lastChangeReason` 仍区分 `consecutive_timeouts(n)` / `consecutive_failures(n)` / `consecutive_faults(n)`，保证「可解释」。

## 4. 状态转移

| 起点 | 事件 | 终点 | `lastChangeReason` |
| --- | --- | --- | --- |
| candidate | 搜索有结果（第 1 次） | candidate | `candidate_success(1)` |
| candidate | 搜索有结果（连续第 2 次） | **verified** | `verified_by_success` |
| verified | 搜索有结果 | verified | `search_ok` |
| 任意（非隔离） | 超时 / 异常累计到阈值 | **unhealthy** | `consecutive_timeouts(n)` / `consecutive_failures(n)` / `consecutive_faults(n)` |
| unhealthy | 未满 24 h 又成功 | unhealthy | `success_while_unhealthy`（不解锁） |
| unhealthy | 满 24 h 后成功（半开） | **candidate** | `half_open_success` |
| candidate | 半开后连续第 2 次成功 | **verified** | `verified_by_success` |
| unhealthy | 满 24 h 后再次超时/异常 | unhealthy | 重新计时并回到隔离 |
| 任意 | 需要认证（NEEDS_AUTH） | **authRequired** | `needs_auth`（仍可参与，不当作故障） |
| 任意 | 人工隔离 | **special**（人工列表命中时） | `manual_isolated`（自动恢复不得解除） |
| 任意 | 配置指纹变化 | **candidate** | `config_changed`（计数清零；人工隔离保留） |

## 5. 统计规则（严格按任务书）

| 结果 | 是否计入失败 | 说明 |
| --- | --- | --- |
| `hasResults` | 否 | 累计成功；candidate→verified |
| `empty` | **否** | 只记 `lastEmptyAt`，并清零连续计数 |
| `busy` | **否** | 只记 `lastBusyAt`，不动连续计数（调度器占用不等于站点坏） |
| `notParticipating` | **否** | `recordSearch` 最前面直接 return，连 `updatedAt` 都不写 |
| `qualityIsolated` | **否** | 同上，静态隔离不产生健康度噪声 |
| `needsAuth` | **否（不计运行故障）** | 转 `authRequired`，仍参与 |
| `timeout` | 是 | `consecutiveTimeouts++`、`consecutiveFaults++` |
| `failed` | 是 | `consecutiveFailures++`、`consecutiveFaults++` |

人工隔离优先级最高：`manualIsolated` 为真时 `canParticipateAt` 恒为 false，且 `bindConfigVersion` 不清除它。

## 6. 播放能力分级

`playback` 只升不降，且**不影响搜索成功计数**：`notTested < playUrlReturned < playUrlResolved < playerPrepared < playbackStarted`。

玩偶的夸克链路仍然需要真实授权 + 实际起播作为证据；目前授权未确认，因此**不得**升级到 `playbackStarted`（报告与单测都保留这条约束）。

## 7. 聚合准入接入

- `lib/catvod/aggregate_search_coordinator.dart`
  - `SourceSearchStatus` 新增 `unhealthy`（「健康度自动降级，本次不发请求」），与静态的 `qualityIsolated` 明确区分。
  - 构造参数新增 `SourceHealthStore? health`；为 `null` 时行为与 P2-06-1 完全一致（可回退）。
  - 每源初始状态三态：`qualityIsolated` / `unhealthy`（`errorType` = `displayReason`）/ `searching`。
  - 队列 `eligible` 先排除隔离与健康度降级，再按 `health.rank(...)` 排序（verified 先跑）。
  - 每源结束调用 `_recordHealth(sessionId, key, status)`，状态变化时打 `AGG health sid=… src=… state=… reason=… timeouts=… fails=… faults=…`。
  - `AGG summary` 增加 `unhealthy=N`。
- `lib/providers/catvod_providers.dart`
  - `sourceHealthProvider` 是**单实例**（不随配置重建丢记录），内部 `ref.listen(configVersionProvider, …, fireImmediately: true)` 调 `store.bindConfigVersion(next)`；版本变化时打 `AGG health rebind from=… to=… records=N (degraded to candidate)`。
  - `aggregateCoordinatorProvider` 传入 `health: ref.watch(sourceHealthProvider)`。
- `lib/ui/search/search_view.dart`
  - 空态提示增加「N 个源暂时不可用（最近连续超时或异常，已自动降级）」，分母扣掉 `unhealthy`，避免把降级源说成「都没搜到」。

## 8. 代码改动清单

| 文件 | 改动 |
| --- | --- |
| `lib/config/config_fingerprint.dart` | SHA-256 + `fp2:` 前缀（`ad29e3c`） |
| `lib/catvod/source_health.dart` | **新增**：健康度模型与状态机 |
| `lib/catvod/aggregate_search_coordinator.dart` | `unhealthy` 状态、健康度准入与排序、`AGG health`/`unhealthy=` 日志 |
| `lib/providers/catvod_providers.dart` | `sourceHealthProvider`（单实例 + 配置绑定 + rebind 日志）、协调器接线 |
| `lib/ui/search/search_view.dart` | 空态「暂时不可用」提示与分母修正 |
| `test/source_health_test.dart` | **新增** 22 例 |
| `test/aggregate_search_coordinator_test.dart` | 新增 4 例健康度相关（该文件共 25 例） |
| `pubspec.yaml` / `pubspec.lock` | `crypto: ^3.0.7` 提为直接依赖（离线可解析） |

改动**不涉及**：`SpiderTaskScheduler`、`CatVodEngine` 的预算与并发、`kAggregateFirstBatch`、`kAggregateQualityIsolated`、QuarkTvAuth / `_playQuark*` / `pan_identity.dart`、播放器、导航、详情 UI、TMDB。

## 9. 测试

- `flutter test test/source_health_test.dart` → **22/22**（3 次超时降级、3 次异常降级、超时/异常交替降级、成功清零、EMPTY 不清降、BUSY 不动计数、未参与/质量隔离不写 `updatedAt`、NEEDS_AUTH、24 h 半开窗口、半开成功→candidate、再次成功→verified、未满 24 h 成功不解锁、半开失败重置、人工隔离优先、解除人工隔离→candidate、配置变化降级且保留人工隔离、同配置重复绑定不动、不同 key 互不污染、播放等级只升、玩偶未授权不得 `playbackStarted`、排序、身份两层）
- `flutter test test/config_fingerprint_test.dart` → **22/22**（含 `fp2:` 前缀与「v1 串不相等」）
- `flutter test test/aggregate_search_coordinator_test.dart` → **25/25**（原 21 + 健康度 4）
- 合跑 5 个测试文件（含 `vertical_dock_geometry_test.dart` 37、`isolation_guardrail_test.dart` 6）→ **112 passed**
- `flutter analyze lib` → **168 issues / 0 error**（与基线同数，无新增）

## 10. 真机结果

证据目录：`docs/evidence/source_p2_06_2/`

### 10.1 指纹 v2 生效（`boot.log`）

```
AGG config ver=fp2:caa8f73927f82eec8974a3ad47428ecd.9032d8ac0dc3b8187ef620096ed412b0
           content=caa8f73927f82eec8974a3ad47428ecd enabled=9032d8ac0dc3b8187ef620096ed412b0
           sites=48 enabled_sites=47 changed=initial
AGG isolate ok ver=fp2:... known=新6V,AiDj
```

`enabled_sites=47` 与设备上「仅停用 seed」一致，说明指纹取的是**过滤禁用以后的有效配置**。

### 10.2 健康度状态推进（`round_1..4.log`、`online_round_1..7.log`）

```
AGG health sid=1 src=玩偶 state=candidate reason=candidate_success(1) timeouts=0 fails=0 faults=0
AGG health sid=2 src=玩偶 state=verified  reason=verified_by_success    timeouts=0 fails=0 faults=0
AGG search  sid=2 src=Dm84 … dur=456ms status=empty n=0
AGG summary sid=2 … hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 n=3 ms=2244
```

- 连续两次有结果 → `verified`；Dm84 一次 `empty` **没有**触发降级（EMPTY 口径正确）。
- 7 轮在线搜索，`timeout=0 fail=0 unhealthy=0`，无一次降级。

### 10.3 配置变化失效旧健康记录（`config_change_rebind.log`）

```
AGG health rebind from=fp2:…9032d8ac… to=fp2:…9500b149… records=6 (degraded to candidate)
AGG config ver=fp2:…9500b149… content=…9032d8ac… enabled=…9500b149… sites=48 enabled_sites=46 changed=enabled
AGG health sid=9 src=视界 state=candidate reason=candidate_success(1) …
```

- 只改了「启用集合」，`content` 片段**逐字未变**，`version` 变 —— 说明内容/启用两分量拆分有效。
- 重新绑定后原有 6 条记录全部降为 `candidate`，旧配置下的 `verified` 没有被沿用。
- 恢复现场：`config_restore_final.log` 显示重新启用 MTV1 后版本回到 `…9032d8ac…`（`enabled_sites=47`），设备 `FlutterSharedPreferences.xml` 的 `site_disabled` 恢复为 `["seed"]`。

### 10.4 降级（unhealthy）真机未触发 — NOT_TRIGGERED

两次尝试都未能造出「连续 3 次真实超时 / 真实异常」：

1. **在线 7 轮**（`online_round_1..7.log`）：`timeout=0 fail=0`，全部站点响应正常（1.5–3.4 s 会话）。
2. **断网 3 轮**（`offline_round_1..3.log`，`svc wifi disable` + `svc data disable`）：结果是 `empty=5 … auth=1 … ms=14/19/23`，**fail=0** —— 站点的网络失败被 Spider 吞成空结果，玩偶则转 `authRequired reason=needs_auth`。也就是说断网只能演示 EMPTY / NEEDS_AUTH 口径，不能制造 FAILED。

结论：设备侧无法在不改代码、不改站源的前提下稳定复现降级；**降级路径以 22 例状态机单测 + 4 例协调器测试为准**，本报告不把未触发说成 PASS。断网期间设备曾被置于无网状态，已 `svc wifi enable` + `svc data enable` 恢复并复测（`online_round_1` 起恢复 `hit=3`）。

## 11. 旧功能回归与保护范围

- 聚合搜索：8 源参与不变、`isolated=2` 不变、`busy` 快速返回路径未改、`AGG summary` 只是新增 `unhealthy=`。
- 调度器与预算：`SpiderTaskScheduler` / `CatVodEngine` 本阶段零改动（`git diff 52f08fd..HEAD -- android` 为空）。
- 白名单与隔离名单：`kAggregateFirstBatch`、`kAggregateQualityIsolated` 未改。
- `git diff --stat 52f08fd..HEAD -- android lib/playback lib/ui/player lib/ui/shell lib/ui/detail lib/ui/navigation_dock.dart lib/features` → **仅 `lib/config/tvbox_config.dart`**（把 `configVersion` 指向新指纹，属本阶段/上一阶段指纹链路），其余为空。

## 12. APK / 提交 / 工作区

| 项 | 值 |
| --- | --- |
| APK | 17,034,407 B / `32fcf79eab4241504c64d66c055aa67f2e3bcc93f2eb0898f98621e1d6b8f364` |
| 安装 | `adb install -r` Success，`lastUpdateTime=2026-11-10 12:43:13` |
| 前置提交 | `ad29e3c`（SHA-256 指纹） |
| 代码提交 | 见 `git log`（`feat(health): 站源健康度状态机与聚合准入`） |
| 报告提交 | 见 `git log`（`docs(source): SOURCE-P2-06-2 健康度状态机实施报告`） |

## 13. 未完成与风险

1. **降级未在真机触发**（NOT_TRIGGERED）：需要「站点连续 3 次真实超时/异常」才可复现，当前上游状态良好，断网又只能产生 EMPTY/NEEDS_AUTH。若要真机验收该分支，需要一个可控的慢源（例如临时把某源 api 指向一个只接受连接不回包的地址），但这属于修改订阅/站源，本阶段不允许。
2. **半开恢复（24 h）无法在单次会话内验证**：只能靠单测；真机需要等一天或注入时钟（未做）。
3. **健康度记录不持久化**：目前存在内存（`sourceHealthProvider` 单实例），进程重启后归零。是否需要落盘（例如 `shared_preferences`）留待 P2-06-3 决定 —— 落盘会引入「旧配置健康记录」的清理策略，正好与配置指纹耦合。
4. **人工隔离仍是配置层**（`kAggregateQualityIsolated`），`SourceHealthStore.isolateManually` 已具备但尚无入口；两者合并需要一次专门设计。
5. `crypto` 依赖虽已在树内，但把它提为直接依赖后 APK 体积变化可忽略（+0.1 KB 级别），未做专门体积对比。
