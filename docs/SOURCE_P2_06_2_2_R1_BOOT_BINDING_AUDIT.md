# SOURCE-P2-06-2.2-R1｜冷启动配置绑定竞态只读审计

- 审计对象：健康度冷启动恢复（`restore()`）与真实配置指纹（`fp2:`）绑定之间的时序
- 基线：`9b5bd42`（P2-06-2.2 文档）/ `d0e571a`（P2-06-2.2 代码）/ `8efad93`、`ba242e9` 为祖先
- 设备 APK：`17,043,715 B`，SHA256 `8aeee68dce0b2f2f2af0e1edad1bd7309fb49f86935bfa0a3e7316f46e673d48`（`lastUpdateTime=2026-11-10 14:11:01`）
- 性质：**只读**。未改任何生产代码、未重建 APK、未改白名单/调度器/预算/Quark/播放器/导航/详情页/TMDB

结论先行：

1. **不存在"把聚合请求错误发出去"的竞态**：能发出请求的前提是 `sources` 非空，而 `sources` 与真实指纹同源于 `parsedConfigProvider`，两者永远同代（旧配置配旧指纹、新配置配新指纹），真机上从未出现 `ver=` 为空或为旧值的 `AGG request`。
2. **存在一个"未确认指纹"的语义缺口**：`restore()` 采用磁盘指纹后，Store 内部的 `configVersion` 与"已与真实配置核对过"的指纹**无法区分**（无 `confirmed` 标记）。它导致的后果是保守（多拦几个源），不是冒进（放行坏源）。
3. 真机上"冷启动 + 配置已变"这一时序**未触发**（需要恰好丢掉 400 ms 防抖窗口内的一次写盘），已标 `NOT_TRIGGERED_ON_DEVICE`，该路径由单测 25/26 与 P2-06-2 的运行期 rebind 真机日志覆盖。

---

## 1. 审计方法

| 手段 | 覆盖内容 |
| --- | --- |
| 代码调用链（逐行核对） | 7 段必查链路的调用顺序与判定条件 |
| 现有单测 | `test/source_health_persistence_test.dart` 第 24–27 例（冷启动准入、采用磁盘指纹、写回完整性） |
| 现有真机证据 | `docs/evidence/source_p2_06_2_2/*`、`docs/evidence/source_p2_06_2/config_change_rebind.log` |
| 本轮只读真机日志 | 冷启动时序打点、立即搜索、断网导致订阅解析失败（网络已恢复）、冷启动配置已变尝试 |

设备：`SM-W9025` / Android 15 / `versionName=0.1.0`；采集方式 `adb logcat -v time -s flutter:V`（AGG 全部走 `flutter` tag）。

---

## 2. 七段链路与精确位置

| # | 链路 | 位置 | 关键事实 |
| --- | --- | --- | --- |
| 1 | 启动顺序 | `lib/main.dart:45`（`ProviderContainer()`）、`:47-50`（四个 `load()`）、`:53-54`（`read(sourceHealthProvider)` + `await restore()`）、`:55-59`（boot 日志）、`:62-66`（`CatVodApi.init`）、`:67`（`markReady`）、`:76-81`（`runApp`） | `restore()` 在 `runApp` **之前**完成；此时订阅解析尚未开始 |
| 2 | 落盘读取 | `lib/catvod/health_persistence.dart:57-61`（接口）、`:66-95`（`SharedPrefsHealthPersistence`）、`:75-77`（`load()` → `getString(kHealthStorageKey)`）、`:85-87`（`save()` → `setString`） | 单键读写；读失败返回 `null`，不外抛 |
| 3 | 磁盘指纹恢复 | `lib/catvod/source_health.dart:312-340`（`restore()`）、`:334-338`（`assumed_fp`）、`:343-354`（`_fingerprintOfPayload`）、`:383-466`（`restoreFromJson`） | `configVersion.isEmpty` 时**采用磁盘指纹**，让上次的 `unhealthy` 立刻生效 |
| 4 | 指纹绑定 | `source_health.dart:747-781`（`bindConfigVersion`）、`:749-751`（空串直接 return）、`:752-754`（相同直接 return）、`:757-778`（`unhealthySince=null`、计数清零、`verified→candidate`、能力标记清空、人工隔离 `continue`）、`:780`（`_touch`） | 只有"非空且不同"才会降级 |
| 5 | 配置与指纹 | `lib/providers/catvod_providers.dart:50-134`（`parsedConfigProvider`，单次 Future、最长 30 s/条）、`:138-176`（`subscriptionProvider`，`:146` 计算指纹）、`:183-190`（`configFingerprintProvider`）、`:193-195`（`configVersionProvider`，未解析时返回 `''`）、`:216-222`（`searchableSitesProvider`，用 `.value`，错误/未就绪返回 `[]`） | 指纹与站点列表**同源**（都是 `parsedConfigProvider` + 停用集合） |
| 6 | 搜索会话 | `catvod_providers.dart:451-475`（`searchSessionProvider`）、`:453`（`sources`）、`:454`（`version`）、`:457-468`（`sources` 为空 → 直接返回 `done` 空会话）、`:470`（`coordinator.run`）；`:287-303`（`aggregateSearchProvider`，`:293` sources → `:298` version） | **语句顺序**保证：读 `sources` 时先触发 `aggregateSourcesProvider`（内含 bind），再读 `version`，最后才 `run()` |
| 7 | 调度入口 | `lib/catvod/aggregate_search_coordinator.dart:324-347`（`run`）、`:349-370`（`_execute` 开始处冻结 `blockedByHealth`）、`:360-370`（`canParticipateAt`）、`:436`（eligible 过滤）、`:559-566`（`AGG summary … unhealthy=`） | 准入判定在会话开始时**一次性快照**；协调器只看状态，不看指纹来源 |

补充（本阶段前的实现事实，避免误读）：

- `sourceHealthProvider` 在 `catvod_providers.dart:416-438` 注册 `ref.listen(configVersionProvider, …, fireImmediately: true)`；首次回调 `next=''`，被 `bindConfigVersion` 的空串早退吞掉（无日志、无副作用）。
- `aggregateSourcesProvider:391` 还有一处**兜底 bind**（`ref.read(sourceHealthProvider).bindConfigVersion(ref.watch(configVersionProvider))`），且写在读取 `searchableSitesProvider`（`:392`）之前。
- 两处入口合起来的效果：指纹一到（无论首页还是搜索页触发），降级都先于任何调度。

---

## 3. "采用磁盘指纹"到底意味着什么

`restore()` 的三段逻辑（`source_health.dart:312-340`）：

```
load() ──null/empty──> reason=empty（首启，无记录）
   │
   └─raw──> _fingerprintOfPayload(raw)
              │ 以 fp2: 开头 且 configVersion 为空
              ├──> configVersion = 磁盘指纹；日志 assumed_fp=…
              └─> restoreFromJson(raw) ──> fingerprintOk = (磁盘指纹 == configVersion) = true
                                              ├─ manual 段：无条件恢复
                                              └─ auto 段：版本+指纹都对才恢复
```

- 这是 P2-06-2.2 三代修复后的**最终形态**（`deferred` 挂起方案被证伪：冷启动 `ref.listen` 不重算、`aggregateSourcesProvider` 首页不读）。
- 它换来的是"上次的 `unhealthy` 在首帧就生效"，代价是 `configVersion` 变成"磁盘指纹（未核对）"。
- 真实指纹到达后由 `bindConfigVersion` 比对：**相同 → 早退**（`source_health.dart:752-754`，无日志）；**不同 → 降级**（`:757-780`）。真机 t1 证据：整段冷启动**没有** `AGG health rebind` 行，说明走的是"相同 → 早退"。

---

## 4. A–G 逐条回答

### A. restore 完成后、真实指纹未到时，聚合搜索能否开始？

**可以点，不会真的发请求。**（代码事实 + 真机）

- 能发请求的必要条件是 `sources` 非空（`catvod_providers.dart:457-468` 对空 `sources` 直接返回 `done` 空会话；`:294-296` 同）。
- `sources` 来自 `searchableSitesProvider` → `subscriptionProvider.value` → `await parsedConfigProvider.future`；而 `version` 来自 `configFingerprintProvider` → `parsedConfigProvider.value`。**同一份解析结果**，不存在"站点已就绪、指纹还没算出来"的中间态。
- 真机量化（`t1_boot_order_timestamps.log`）：`restore` 完成 `16:20:54.563`，真实指纹 `16:20:55.771` —— 窗口 **1,208 ms**；这段时间内 `sources` 为空。
- 真机即时点击（`t5_immediate_search.log`）：启动后 1.2 s 点搜索 dock + 历史词，日志顺序为 `restore → config → isolate → AGG request sid=1`，首个会话就是 `ver=fp2:… src=8`，**没有任何空版本或旧版本的请求**。

### B. coordinator 是否明确知道"记录只是按磁盘指纹暂恢复"？

**不知道 —— 这是本次审计发现的主要语义缺口。**（代码事实）

- `AggregateSearchCoordinator` 只持有 `SourceHealthStore`（`aggregate_search_coordinator.dart:310`），准入只看 `canParticipateAt`（`:366`）。
- Store 内部没有 `provisional/confirmed` 标记：`configVersion` 字段既可能是"已核对"，也可能是"刚假设的"。
- `lastRestoreReason='restored'`（`source_health.dart:449-451`）字面意思是"从磁盘恢复成功"，但很容易被读成"已与当前配置核对过"。
- 影响评估：**不会放行坏源**。假设态只可能比真实态"更保守"（保留了上次的 `unhealthy`）；配置真变了的那一刻会被 `bindConfigVersion` 降级，降级后反而更宽松。
- 建议（本阶段不实施）：给 `SourceHealthStore` 加 `bool get configVersionConfirmed`，在 `bindConfigVersion` 真正比对后置真，并让 `AGG summary`/日志带上 `fp_confirmed=0|1`；`canParticipateAt` 在未确认时对 `verified` 也按 `candidate` 排序（不影响 unhealthy 拦截）。

### C. `version.isEmpty` 会不会被误认为"绑定成功"？

**不会。**（代码事实）

- `bindConfigVersion` 第一行就 `if (version.isEmpty) return;`（`:749-751`）——空串既不会写 `configVersion`，也不会降级、不会 `_touch`。
- `fireImmediately: true` 的首次回调 `next=''` 走的正是这条早退；日志条件 `next.isNotEmpty && before != next` 也拦住了"从空串到 fp2"的假降级（`catvod_providers.dart:428-435`，这条是 P2-06-2.2 修掉的误报）。
- 反向确认：空串也没被当成"待确认"，见 B —— 问题不是"误认为成功"，而是"没有成功/待确认之分"。

### D. 指纹不一致时，是否保证"先清理旧自动健康度，再允许调度"？

**保证（就聚合路径而言）。**（代码事实 + 单测）

- 调度前的两处 bind 都早于 `run()`：
  - `searchSessionProvider`：`:453` 读 `sources` → 触发 `aggregateSourcesProvider` 构建 → `:391` bind → 返回 sources → `:454` 读 version → `:470` `run()`。
  - `aggregateSearchProvider`：`:293` 同序。
- `bindConfigVersion` 是同步方法：清 `unhealthySince`、清三个连续计数、`verified→candidate`、清 `searchHitKeywords`/`searchVerified`/`detailVerified`，**人工隔离 `continue` 保留**（`:771-773`）。
- 单测 25 直接断言：磁盘里 A 是 `unhealthy`，冷启动指纹换成 `_fp2` 后跑一轮，`calls == ['A']`（旧 `unhealthy` 不再拦截）。
- 真机旁证（P2-06-2，`config_change_rebind.log`）：运行期改启用集合 → `AGG health rebind from=fp2:…9032d8ac… to=fp2:…9500b14… records=6 (degraded to candidate)`，随后 `AGG config … enabled_sites=46`。

### E. 订阅解析失败 / 超时 / 尚未初始化时，搜索入口如何处理？

**不发请求、不写健康度，UI 走"没有可搜索的源"。**（代码事实 + 真机）

- `searchableSitesProvider` 用 `.value`（`:217-220`），`subscriptionProvider` 抛错或仍在 loading 时统一返回 `[]`。
- `searchSessionProvider` 因此返回 `sessionId:0 / sources:[] / done:true`（`:457-468`）—— 协调器根本不会被调用。
- UI：`lib/ui/search/search_view.dart:216`（`sites = ref.watch(searchableSitesProvider)`）→ `:234` 传入 `sites.isEmpty` → `:239-245` 的 `noSites` 分支 → 「还没有可搜索的源 / 先去「我的」→ 订阅源添加一条」。
- 真机 t4（断网，`t4_parse_failed.log`）：9 条 `SUB merge skip … Failed host lookup: 'www.xn--sss604efuw.cc'`，**零** `AGG config`、**零** `AGG request`、**零** `AGG summary`；截图 `t4_parse_failed_search.png` 显示上述空态。
- 健康度侧：`configVersion` 保持磁盘指纹，`bindConfigVersion` 从未被调用（没有真指纹），**不写盘**（无记录变更 → 无 `_touch`）。
- 瑕疵（UX，非本阶段范围）：文案只说"先去添加订阅"，未区分"有订阅但解析失败"；搜索结果页也没有"订阅解析失败"入口。首页另有解析错误提示（`lastParseProvider`）。

### F. 人工隔离是否仍独立生效？

**是，且优先级最高。**（代码事实 + 单测）

- 恢复：`restoreFromJson` 先应用 manual 段（`:414-418`、`:357-375`），与 `v`/`fingerprint` 完全无关；`_applyManualSection` 写 `manualIsolated/manualReason/manualIsolatedAt/manualSource`。
- 绑定：`bindConfigVersion` 对 `manualIsolated` 记录 `continue`（`:771-773`），只更新 `configVersion` 与计数清零，不解除隔离。
- 准入：`canParticipateAt`（`source_health.dart:220`）先判 `manualIsolated`，再判 `unhealthy`；协调器在 `:366` 用它。
- 单测 7/8/26 覆盖：人工隔离跨重启保留、自动恢复不解隔离、指纹变化后仍保留。

### G. 首页其他非搜索内容是否被不必要阻塞？

**结构上会阻塞一帧之前，但代价 <1 ms。**（实测）

- `await health.restore()` 位于 `runApp` 之前（`main.dart:54`），确实在关键路径上。
- 但它只有一次 `getString`（`SharedPreferences` 在 `:47` 的 `subscriptionListProvider.load()` 时已初始化，此处命中内存缓存）+ 一次 `jsonDecode`（≤64 条、设备实测 payload 1.8 KB）+ `prune`。
- 真机实测（`t1_boot_order_timestamps.log`）：`assumed_fp`、`restore ok`、`boot reason` 三行落在**同一毫秒** `16:20:54.563` → 阻塞量级在亚毫秒。
- 不引入任何网络等待（订阅解析在 `runApp` 之后异步进行）。若要彻底移出关键路径，可改为 `runApp` 后 `await` + 首帧骨架，但这会牺牲"首轮搜索就用上次 unhealthy"，本阶段不建议改。

---

## 5. 五种时序

记号：`S` = `SourceHealthStore`；`fpA` = 磁盘指纹；`fpB` = 真实指纹；`same` = `fpA == fpB`。

### T1 立即到达且相同

```
main:47-50 四个 load（SP 就绪）
main:53-54 restore() → load=fpA payload → assumed_fp=fpA → auto 恢复（fp_match=true）
main:62-66 CatVodApi.init → main:76-81 runApp
[异步] parsedConfigProvider 解析完成
  → configFingerprintProvider = fpB（== fpA）→ configVersionProvider = fpB
  → sourceHealthProvider listener: bind(fpB) → version==configVersion → 早退（无日志）
  → aggregateSourcesProvider: bind(fpB)（同上）→ sources 8
  → searchSessionProvider: run(ver=fpB, sources=8)
```
- 准入：`unhealthy` 仍拦截；`verified` 保留（单测 26 前半段断言 `consecutiveFaults==3` 未被清零）。
- 错误请求：不可能（sources 与 version 同代）。
- 人工隔离：生效（先于 unhealthy 判定）。
- 真机：`t1_boot_order_timestamps.log`（无 rebind 行）。

### T2 延迟到达且相同（本轮实测 1,208 ms）

```
restore(assumed fpA) ──1,208 ms──> config(fpB==fpA) ──> 首次请求
```
- 窗口内：`sources == []`，用户点搜索只会得到 `sources:[] / done:true` 的空会话；UI 走 `noSites` 分支（`search_view.dart:239-245`），因为 `sites` 来自同一个空列表。
- 准入/错误请求/人工隔离：同 T1。
- 真机：`t5_immediate_search.log`（1.2 s 内点击，首个 `AGG request` 已是 `ver=fp2`）。

### T3 延迟到达但不同

```
restore(assumed fpA) → auto 恢复（fpA 下的 unhealthy/verified）
[异步] config(fpB != fpA)
  → listener bind(fpB)：清 unhealthySince/计数/能力标记，verified→candidate，人工隔离保留
  → 日志 AGG health rebind from=fpA to=fpB records=N (degraded to candidate)
  → 本轮 run(ver=fpB) 的准入快照已是降级后的状态
```
- 准入：旧配置下的 `unhealthy` **不再**拦截（单测 25：`calls == ['A']`）。
- 错误请求：不可能；反之若配置没变却清了计数才是 bug，而 `bindConfigVersion` 的 `version==configVersion` 早退挡住了它。
- 人工隔离：保留（单测 26 后半段）。
- 真机：**`NOT_TRIGGERED_ON_DEVICE`**（详见 §6）。

### T4 真实配置解析失败

```
restore(assumed fpA) → config 永不出现 → configVersionProvider 始终 ''
searchableSitesProvider = [] → session(sources:[], done:true) → 协调器不被调用
```
- 准入：无从谈起（没有源参与）。
- 错误请求：零（t4 真机零 `AGG request`）。
- 人工隔离：Store 内存里仍为隔离态；但因为没有调度，不产生可观察差异。
- 副作用：`configVersion` 停在 `fpA`（未核对），不写盘。

### T5 用户立即发起搜索

```
启动 ~1.2 s 内：tap 搜索 dock → tap 历史词
  → searchSessionProvider 构建：sources=[] → 返回空会话（不调用 run）
配置解析完成 → provider 重建
  → sources=8、version=fpB → run(sid=1, ver=fpB)
```
- 准入：正常。
- 错误请求：零（真机 t5：`sid=1` 的 6 条逐源记录全部带 `ver=fp2:…`）。
- 人工隔离：正常。

---

## 6. 真机证据与未触发项

| 场景 | 证据 | 结论 |
| --- | --- | --- |
| T1/T2 冷启动相同 | `t1_boot_order_timestamps.log`：`restore` 三行同毫秒 `16:20:54.563`，`config` `16:20:55.771` | 窗口 1,208 ms；无 rebind 行（走早退） |
| T5 立即搜索 | `t5_immediate_search.log` | 6 条 `AGG request` 全在 `AGG config` 之后；`sid=1 ver=fp2… src=8 hit=3 ms=5136` |
| T4 解析失败 | `t4_parse_failed.log`（9× `SUB merge skip … Failed host lookup`）、`t4_parse_failed_search.png` | 零 `AGG config`/`request`/`summary`；UI 显示「还没有可搜索的源」 |
| T3 冷启动已变 | `t3_coldstart_mismatch_attempt.log` | **NOT_TRIGGERED_ON_DEVICE** |

T3 未触发的原因（如实记录，不用单测冒充真机 PASS）：

- 磁盘指纹只在"配置变更后 400 ms 防抖写盘成功"时才更新。要让"冷启动时磁盘指纹 ≠ 真实指纹"，必须让某次配置变更的写盘**恰好丢失**（进程在 400 ms 内被杀）。
- 本轮在「切换播放源」面板长按首行（`(400,717)`）后立刻 `am force-stop`，日志里既没有 `AGG config … enabled_sites=46`，也没有后续 rebind —— 说明长按未命中该行（面板布局与坐标随滚动变化），因此没有制造出"已变更但未写盘"的状态。
- 已确认设备状态未被改动：重启后 `AGG config … enabled_sites=47`、指纹仍为 `fp2:caa8f739…9032d8ac…`。
- 该时序的证据由以下两项覆盖：单测 25/26（Store 级三段式），以及 P2-06-2 的运行期 rebind 真机日志（`config_change_rebind.log` / `config_restore_rebind.log`，走的是同一个 `bindConfigVersion`）。

---

## 7. 风险清单（只读结论，供后续决策）

| 编号 | 风险 | 影响 | 建议（本阶段不实施） |
| --- | --- | --- | --- |
| R1 | 无"指纹已核对"标记（B/C） | 无法区分"假设值"与"已确认值"；日志 `restored` 易被误读 | 加 `configVersionConfirmed`，进 `AGG summary`/`AGG health` 日志；未确认时 `verified` 降级参与排序 |
| R2 | 冷启动"配置已变"真机路径未验证 | 依赖单测与运行期日志 | 后续用可控手段制造"写盘丢失"（例如注入开关让 flush 失败一次），或直接改 prefs 做一次性验证 |
| R3 | 解析失败与"没有订阅"共用同一文案（E） | 用户看到"先去添加订阅"，实际已有订阅 | 搜索页区分 `subscriptionProvider.hasError`，给"订阅解析失败，点此重试" |
| R4 | `_execute` 里的 `recordOf` 会为每个源创建空记录（`:366`） | 不写盘（未 `_touch`），但会让 `recordCount` 增长 | 无实际危害；若后续加"记录数上限"统计，注意这点 |
| R5 | 首启（无 payload）时若有记录变更会以空指纹落盘 | 下次启动该段被丢弃（`fp2:` 校验） | 实际上不可达（无 sources 就没有记录变更）；如未来放开"无配置也能搜索"，需补指纹生成 |

---

## 8. 结论

1. **没有"错发请求"型竞态**：`sources` 与 `version` 同源同代，调度前必已 bind；真机 4 组日志（t1/t4/t5 + P2-06-2 运行期）与 4 条单测（24–27）一致。
2. **有一个"未确认指纹"的语义缺口**（R1），后果保守而非冒进；建议在下一阶段补标记，而不是回退"采用磁盘指纹"的方案。
3. **`unhealthy` 的冷启动生效性是真实的**：`assumed_fp` 后立即恢复，`canParticipateAt` 在 `_execute` 的准入快照里已生效（单测 24：`calls == ['B']`）。
4. **人工隔离独立且优先**：与指纹、版本、自动恢复都无关。
5. **首页阻塞可忽略**：restore 在关键路径上，但实测亚毫秒、无网络。

---

## 9. 复现命令

```powershell
# 冷启动时序（T1/T2）
adb shell am force-stop com.m3catvod; adb shell logcat -c
adb shell am start -n com.m3catvod/.MainActivity
Start-Sleep 12; adb logcat -d -v time -s flutter:V | Select-String "AGG health|AGG config"

# 立即搜索（T5）：启动后 1.2 s 内点搜索 dock (1730,1710) + 历史词 (230,590)
# 解析失败（T4）：svc wifi disable + svc data disable 后同上；完成务必 svc wifi enable / svc data enable
```

单测：

```powershell
flutter test test/source_health_persistence_test.dart   # 27 例（含 24–27 冷启动准入三段式）
```

---

## 10. 交付清单

- 本报告：`docs/SOURCE_P2_06_2_2_R1_BOOT_BINDING_AUDIT.md`
- 证据目录：`docs/evidence/source_p2_06_2_2_r1/`
  - `t1_boot_order_timestamps.log`（冷启动时序、1,208 ms 窗口）
  - `t5_immediate_search.log`（立即搜索：首个会话已带真实指纹）
  - `t4_parse_failed.log` / `t4_parse_failed_search.png`（解析失败：零请求、空态文案）
  - `t3_coldstart_mismatch_attempt.log`（未触发，附原因）
  - `ui_source_sheet.png`（长按入口现状，用于说明坐标未命中）
  - `README.md`（文件索引与复现步骤）
- 工作区：只提交 docs + evidence；生产代码、APK、白名单、调度器、预算、Quark、播放器、导航、详情页、TMDB 均未改动
