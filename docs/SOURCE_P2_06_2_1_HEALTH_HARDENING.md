# SOURCE-P2-06-2.1｜健康度语义与故障分类补强

> 阶段：SOURCE-P2-06-2.1（P2-06-2 的补强，不进入 P2-06-3）
> 基线：`89ad882`（代码 `a8ec1ec`，指纹前置 `ad29e3c`）
> 结论一句话：**把"搜索命中两次 = 站点可用"改成"搜索能力 + 详情能力分别验证"，
> 并让网络故障与"内核吞异常"各归其位；降级/恢复的判定全部由可注入时钟驱动，
> 端到端 15 例可复现。**

---

## 0. 基线与范围

开工前核验（全部通过）：

| 项 | 实际值 |
| --- | --- |
| HEAD | `89ad882`（`ad29e3c` → `a8ec1ec` → `89ad882` 均在链上） |
| 分支 / 工作区 | `main` / `git status --porcelain` 为空 |
| 设备 APK SHA-256 | `32fcf79eab4241504c64d66c055aa67f2e3bcc93f2eb0898f98621e1d6b8f364` |
| 安装时间 | `2026-11-10 12:43:13` |

本阶段**只**处理四件事（用户任务书 §二…§五）：

1. 健康度语义拆分（搜索 / 详情 / 播放分开验证）；
2. 网络异常与 EMPTY 的归因审计与最小分类修正；
3. 人工隔离的唯一事实来源；
4. 可注入时钟 + 假 Spider 的端到端测试。

不改白名单、不改调度器、不改并发与预算、不改夸克链路与播放器 UI。
`git diff --stat -- android lib/catvod/aggregate_models.dart lib/ui/detail lib/ui/player
lib/ui/shell lib/ui/navigation_dock.dart pubspec.yaml lib/catvod/catvod_api.dart
lib/catvod/catvod_repository.dart` 输出为空 → 保护范围零改动（§8 复核）。

---

## 1. 审计发现（改动前）

### 1.1 语义缺陷：`verified` 只证明"搜到过"

`lib/catvod/source_health.dart` 里五个方法**没有任何调用方**（`grep` 只命中定义与自身）：

```
recordDetail / recordPlayback / isolateManually / releaseManualIsolation / canHalfOpen
```

协调器只调 `recordSearch`，于是 `candidate --两次命中--> verified` 就成立了。
换句话说：**一个站源"详情永远解析失败"，只要搜索能返回列表，也会被标成 verified。**
这正是本阶段要修的核心问题。

### 1.2 异常吞没链：JS 源的异常在原生侧消失

`android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:694-702`：

```java
private <T> T onJsThread(Callable<T> task, T fallback) {
    try {
        return worker.submit(task).get();
    } catch (Throwable t) {
        Log.w(TAG, "js task failed", t);
        return fallback;      // ← 任何异常都变成 fallback
    }
}
```

`call(...)`（`:704-716`）与 `categoryContent`（`:735-748`）传的 fallback 都是 `"{}"`，
而 `homeContent / detailContent / searchContent / playerContent` 全走 `call(...)`。

→ **type=4（JS）站源的任何异常，在 Dart 侧看起来都只是"空结果"。**

Dart 侧还有一层：`lib/catvod/catvod_repository.dart:766-782` 的 `search()` 在
`json['list'] is! List` 时直接 `return const <Vod>[]`——把"解析不到"和"站点说没这部片"
合并成同一个返回值。

### 1.3 网络错误无法识别

改动前协调器的异常分支只记 `errorType = error.runtimeType.toString()`，
`SocketException("Connection refused")` 与业务异常在日志里长得一模一样。

---

## 2. 能力分层与语义修正

### 2.1 四层能力（本阶段实现前三层的一半）

| 能力 | 判定依据 | 本阶段 |
| --- | --- | --- |
| SEARCH_VERIFIED | **两个不同关键词**命中（`kSearchDistinctKeywords = 2`，最多记 8 个关键词） | 已接入协调器 |
| DETAIL_VERIFIED | 至少一次 `detailProvider` 真实回源成功 | 已接入 `detailProvider` |
| PLAY_URL_RETURNED | `playerProvider` 返回非空 `url` | 已接入 `playerProvider` |
| PLAYBACK_STARTED | 播放器真正进入播放态 | **未接线**（播放器 UI 属保护范围，见 §7） |

### 2.2 升级门槛（`_promoteAfterSuccess`）

```
candidate + 一次成功
  ├─ 未满 kSearchDistinctKeywords 种关键词 → reason=search_hits_incomplete(n)
  ├─ 关键词够了但没回过详情            → reason=awaiting_detail_verified
  └─ 两者都满足且连续成功 ≥ 2          → verified（reason=verified_by_success）
```

旧口径兼容：`applyLegacyCompatibility()` 把「已是 verified 但两个能力标记都为假」的
历史记录降回 `candidate`，并置 `legacyVerified = true` /
`lastChangeReason = 'legacy_verified_needs_detail'`——旧记录不会被当作"已验证"继续放行。

配置指纹变化（`bindConfigVersion`）额外清空 `searchVerified / detailVerified /
searchHitKeywords / consecutiveFaults`：`ext`、`type` 变了，"上次能搜到"就不再可信。

### 2.3 播放等级不反向污染搜索

`recordPlayback` 只升不降，且完全不触碰搜索计数与 `state`。真机上 Dm84 播放画面已经出来，
健康度仍只记 `playUrlReturned`——**不因为"画面上有图"就写 `playbackStarted`**。

---

## 3. 异常分类矩阵

### 3.1 八类状态与归因

| 状态 | 触发条件 | 健康度记账 | 计入故障 |
| --- | --- | --- | --- |
| EMPTY | Java 源正常返回空列表（`type != 4` 且非网盘） | `recordSearch(empty)` | 否（并清连续计数） |
| UNKNOWN | **JS 源**（`type == 4`）返回空 → 内核可能吞了异常 | `unknownCount++`，只留痕 | 否 |
| TIMEOUT | Dart 侧 9 s 预算到点 | `consecutiveTimeouts/Faults++` | 是 |
| FAILED | 其它异常且判不出网络原因 | `consecutiveFailures/Faults++` | 是 |
| NETWORK_ERROR | 异常文本命中 `SocketException / Connection refused / Failed host lookup / ENETUNREACH …` | `networkErrorCount++` 且计入故障 | 是 |
| NEEDS_AUTH | 网盘类（`ext` 带 `Cloud-drive`）空结果，或原生明确 `needs_auth` | `state = authRequired`，仍可参与 | 否 |
| BUSY | 原生 `源站忙：上一次请求仍在执行` | 只写 `lastBusyAt` | 否 |
| NOT_PARTICIPATING / QUALITY_ISOLATED | 未进本批 / 质量隔离 | **连 `updatedAt` 都不写** | 否 |

判定顺序：`busy → networkError → failed`；空结果：`requiresLogin → needsAuth`，
`type == 4 → unknown`，其余 `empty`。

### 3.2 只读发现：为什么本阶段不改内核

`JsSpider.onJsThread` 的兜底是**有意的**（加固壳/JS 源普遍会抛，吞掉才能让其它阶段继续），
真要区分"吞了什么"需要把异常回传成结构化错误码，涉及 `CatVodEngine` ↔ `CatVodBridge` ↔
`catvod_api` 三层的协议变更——**超出"最小改动"的范围**，且会动到 `catvod_api.dart`
（本阶段保护范围内）。

最小可行方案（建议下一阶段单独立项）：

1. `JsSpider.onJsThread` 记录 `lastErrorType` 到实例字段，成功时清空；
2. `CatVodEngine` 在 `search/detail` 返回空时把 `spider.lastErrorType` 附在结果 envelope 里；
3. `CatVodBridge` 透传一个可选字段 `error_type`；
4. Dart 侧把 `error_type != null && list.isEmpty` 判为 `unknown`（现在只能靠 `type == 4` 推断）。

现状的代价：JS 源的"真空结果"会被记成 `unknown`（不计故障），**不会**误判成 EMPTY，
也**不会**误判成 FAILED——符合"判不出就别猜"的要求。

---

## 4. 人工隔离：唯一事实来源

| 层 | 位置 | 作用 | 本阶段处理 |
| --- | --- | --- | --- |
| 配置层（权威） | `kAggregateQualityIsolated`（`lib/providers/catvod_providers.dart`） | 静态名单：新6V、AiDj | **不改**，仍由配置驱动，进 `SourceDescriptor.isolatedReason` → `qualityIsolated` |
| 运行期层 | `SourceHealthStore.isolateManually` | 临时人工观察（目前无 UI 入口） | 保留，优先级最高 |

优先级（单测 13 + 15 覆盖）：`manualIsolated` → 不参与、`_promoteAfterSuccess` 直接 return、
`bindConfigVersion` 不清除 → **自动恢复不可能解除人工隔离**。

**没有做双向同步**：配置层是声明式的（订阅一变就重算），运行期层是内存态；
把两者强行合并会引入"谁是真相"的循环依赖。因此文档口径定为：
*配置隔离是权威；运行期隔离是补充，二者取并集（任一命中即不参与）。*

---

## 5. 端到端测试（假 Spider + 可注入时钟）

文件：`test/source_health_e2e_test.dart`（15 例，全部通过）。

`AggregateSearchCoordinator` 新增可选 `DateTime Function()? clock`（默认 `DateTime.now`），
测试用一个变量推进"24 小时"，不 sleep。假 Spider 按 siteKey 编排行为并统计调用次数，
用来证明**降级后真的不再发请求**。

| # | 场景 | 断言要点 |
| --- | --- | --- |
| 1 | 连续 3 次 TIMEOUT | 第 3 次后 `unhealthy`；第 4 次调用次数不增、状态 `unhealthy`、摘要含「暂时不可用」 |
| 2 | 连续 3 次 FAILED | `unhealthy` / `consecutive_failures(3)` |
| 3 | TIMEOUT 与 FAILED 交替 3 次 | `unhealthy` / `consecutive_faults(3)` |
| 4 | 连续 5 次 EMPTY | 仍 `candidate`，`consecutiveFaults == 0` |
| 5 | 连续 4 次 BUSY | 仍 `candidate`，`searchSuccessCount == 0` |
| 6 | 连续 3 次 NETWORK_ERROR | `unhealthy` / `consecutive_network_errors(3)`，`networkErrorCount == 3` |
| 7 | JS 源（type=4）返回空 | 状态 `unknown`，`unknownCount==1`，`lastEmptyAt == null` |
| 8 | 网盘源空结果 | `needsAuth` → `authRequired`，仍 `canParticipate` |
| 9 | 未满 24 h 的成功 | 仍 `unhealthy`、`canParticipateAt == false` |
| 10 | 满 25 h 后成功 | 进 `candidate` / `half_open_success` |
| 11 | 半开后补齐详情 + 第二关键词 | 升到 `verified` |
| 12 | 半开再次失败 | 仍 `unhealthy`，`unhealthySince` 重置，1 h 内不放行 |
| 13 | 人工隔离 + 3 天后成功 | 仍 `unhealthy`（人工优先）、`manualIsolated == true`、未发请求 |
| 14 | 配置指纹变化 | 自动健康回 `candidate`、计数清零；人工隔离保留 |
| 15 | 不同 siteKey | A `unhealthy`、B 仍 `candidate` 且可参与 |

补充：`test/source_health_test.dart` 29 例（含 7 个新增能力分层用例）、
`test/aggregate_search_coordinator_test.dart` 25 例（2 例按新语义重写）。

---

## 6. 测试与静态检查

```
flutter test test/config_fingerprint_test.dart test/aggregate_search_coordinator_test.dart \
  test/isolation_guardrail_test.dart test/vertical_dock_geometry_test.dart \
  test/source_health_test.dart test/source_health_e2e_test.dart
→ +134: All tests passed!

flutter analyze lib   → 168 issues (0 error / 0 warning，与基线同数)
flutter analyze test  → 3 issues（均为既有：unnecessary_import / prefer_const / unused_local_variable）
```

---

## 7. 真机证据

设备：SM-W9025（`RFCX61NMQQM`），APK `966b2a66…c72e`，安装 `2026-11-10 13:26:09`。

### 7.1 冷启动（`boot.log`）

```
AGG config ver=fp2:caa8f739…28ecd.9032d8ac…12b0 content=caa8f739…28ecd enabled=9032d8ac…12b0 sites=48 enabled_sites=47 changed=initial
AGG isolate ok ver=fp2:caa8f739…28ecd.9032d8ac…12b0 known=新6V,AiDj
```

### 7.2 一次命中≠可用（`round_search_1.log`）

```
AGG health sid=1 src=玩偶 state=candidate reason=search_hits_incomplete(1) timeouts=0 fails=0 faults=0 search_ok=false detail_ok=false unknown=0 net=0
AGG summary sid=1 … src=8 hit=1 empty=5 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 n=1 ms=3315
```

### 7.3 详情能力独立记账（`round_detail_1.log`）

```
detail[玩偶] ids=[/voddetail/134272.html] -> 459B
AGG detail sid=玩偶 vod=/voddetail/134272.html ok=true detail_ok=true detail_fails=0 state=candidate reason=search_hits_incomplete(1)
```

### 7.4 第二个关键词后升级（`round_search_2.log`）

```
AGG health sid=2 src=玩偶 state=verified reason=verified_by_success timeouts=0 fails=0 faults=0 search_ok=true detail_ok=true unknown=0 net=0
AGG summary sid=2 … src=8 hit=3 empty=3 timeout=0 fail=0 busy=0 isolated=2 unhealthy=0 auth=0 n=3 ms=2085
```

### 7.5 播放只记到 PLAY_URL_RETURNED（`round_playback_dm84.log`）

```
AGG detail sid=Dm84 vod=6287.html ok=true detail_ok=true detail_fails=0 state=candidate reason=search_hits_incomplete(1)
player[Dm84] -> 473B: {"header":"{\"Accept\":…
PLAY probe groupvideo.photo.qq.com status=206 type=video/mp4
PLAYER flag=线路1 url.len=142 jx=0 parse=0
AGG playback sid=Dm84 level=playUrlReturned state=candidate
PLAYER init ok dur=0:23:49.828000 size=1920x1080 aspect=1.777…
```

画面已出（`ui_player_dm84.png`），但健康度只记 `playUrlReturned`：
`PLAYER_PREPARED / PLAYBACK_STARTED` 需要播放器侧上报，属保护范围，本阶段不改。

### 7.6 真机未触发项（如实标注）

| 项 | 结论 | 原因 |
| --- | --- | --- |
| 自动降级（`unhealthy`） | **NOT_TRIGGERED** | 8 源里没有稳定失败的源：Dm84 现在多为短超时后回 `empty`，视界/奶酪/海绵正常；断网实验只产生 `empty + needsAuth`（P2-06-2 已记录）。状态机由 15 例 E2E + 29 例单测覆盖 |
| `NETWORK_ERROR` | **NOT_TRIGGERED**（真机） | 同上：网络错误被内核吞掉后表现为空/需授权 |
| `UNKNOWN` | **NOT_TRIGGERED**（真机） | 当前 8 源里没有 `type == 4` 的 JS 源参与（新6V/AiDj 已被质量隔离） |
| 人工隔离运行期入口 | 仅单测 | 无 UI 入口（按任务要求不新增界面） |

> 这一栏是本来就要写在报告里的"缺口"，不是失败的遮羞布：**任何一项都不靠单测冒充真机 PASS**。

---

## 8. 改动清单

| 文件 | 改动 |
| --- | --- |
| `lib/catvod/source_health.dart` | `HealthOutcome` +`networkError`/`unknown`；`kSearchDistinctKeywords=2`、`kSearchHitKeywordMemory=8`；`SourceHealthRecord` +`searchHitKeywords/searchVerified/detailVerified/legacyVerified/unknownCount/networkErrorCount/detailFailureCount/lastUnknownAt/lastNetworkErrorAt`；`recordSearch(..., keyword)` 新增网络/未知分支与关键词记忆；`recordDetail(..., vodId)` 置 `detailVerified`；`bindConfigVersion` 清能力证据；新增 `applyLegacyCompatibility()`；`_promoteAfterSuccess` 三段门槛 |
| `lib/catvod/aggregate_search_coordinator.dart` | `SourceSearchStatus` +`networkError`/`unknown`；`statusSummary` 两段；`SourceDescriptor.type`；`_emptyStatusOf()`；异常三分类与 `_isNetworkError()`；`_recordHealth(..., keyword)`；构造器 +`clock` |
| `lib/providers/catvod_providers.dart` | `detailProvider` 记录 `recordDetail`（日志 `AGG detail …`）；`playerProvider` 记录 `recordPlayback(playUrlReturned)`（日志 `AGG playback …`） |
| `lib/ui/search/search_view.dart` | 空态 notes 增「网络异常」「结果无法判定」 |
| `test/source_health_test.dart` | 29 例（新增能力分层 7 例，修正 verified 语义） |
| `test/aggregate_search_coordinator_test.dart` | 25 例（2 例按新语义重写） |
| `test/source_health_e2e_test.dart` | 新增，15 例假 Spider + 注入时钟 |

`git diff --stat`：6 文件（+473 / −44），另有 1 个新测试文件与证据目录。

---

## 9. 产物与状态

| 项 | 值 |
| --- | --- |
| APK | `17,034,403 B` / `966b2a66ef570a7d49109d090ef56d6857f5dcd9d82e427b103660fbf2a3c72e` |
| 安装 | `adb install -r` Success，`lastUpdateTime=2026-11-10 13:26:09` |
| 证据目录 | `docs/evidence/source_p2_06_2_1/`（`boot.log`、`round_search_1/2.log`、`round_detail_1.log`、`round_playback_dm84.log`、5 张截图） |
| 代码提交 | 见 §10 |
| 工作区 | 提交后 `git status --porcelain` 为空 |

---

## 10. 提交

| 用途 | commit |
| --- | --- |
| 代码（语义分层 + 分类 + E2E） | `ba242e9` `feat(health): 健康度按搜索/详情/播放分层验证并区分网络异常与未知结果（P2-06-2.1）` |
| 文档 + 证据 | 本提交（`docs(source): SOURCE-P2-06-2.1 …`，SHA 见 `git log --oneline -1`） |

---

## 11. 未完成与风险

1. **`PLAYER_PREPARED / PLAYBACK_STARTED` 未接线**：需要播放器侧在 `init`/`playing` 时回调
   `SourceHealthStore.recordPlayback`，涉及播放器 UI（保护范围）。当前真机即使出画面，
   健康度也只到 `playUrlReturned`——这是有意的保守。
2. **JS 源异常仍只能靠 `type == 4` 推断 `unknown`**：要精确归因需改三层协议（§3.2 已给方案）。
3. **自动降级无真机证据**：缺少"稳定失败"的源；建议下一阶段引入可控慢源（测试用假站源）
   或把探针结果（`PROBE_SUMMARY`）作为离线数据源喂给状态机做回放验证。
4. **健康度仍只在内存**：App 重启后衰减；落盘（含配置版本隔离）留待后续。
5. **`consecutiveFaults` 与 `consecutiveFailures` 并存**：前者覆盖"交替故障"，后者保留可读原因；
   两个计数器的清零条件必须同步维护，否则会出现"原因写着 failures(3) 但 faults 已清零"的错觉
   （单测已锁定：任一成功同时清两者）。
