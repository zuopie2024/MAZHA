# SOURCE-P2-05-R4｜搜索隔离与探针诊断护栏

> 阶段：SOURCE-P2-05-R4（只消除「隔离静默失效」与「探针 busy 污染诊断」两项风险，不扩功能）
> 基线：`3c712ac`（P2-05-R3 只读核查）
> 结论速览：护栏 A **PASS**（真机启动即核对，`AGG isolate ok ver=497e334e known=新6V,AiDj`）；护栏 B **代码与自测 PASS / 真机 BUSY 触发 NOT_TRIGGERED**（本轮 48 站探针 `busy=0`，结构性原因见 §5.3）

---

## 1. 基线与变更范围

| 项 | 值 |
| --- | --- |
| 基线提交 | `3c712ac`（R3 只读核查，生产代码零改动） |
| 分支 / 工作区 | `main` / 开工时 `git status --porcelain` 为空 |
| 设备 | SM-W9025（`RFCX61NMQQM`），Android 15，`versionName=0.1.0` |
| 开工时 APK | 17,015,471 B / `993228BB3E178D8C3F256BBA0372FB033EAF9030E4C19F414CBC3E6D77D0DA2A`（R2 包，未重建） |

本阶段改动文件（6 改 1 增）：

| 文件 | 性质 |
| --- | --- |
| `android/catvod/src/main/java/com/m3catvod/catvod/ProbeAnalysis.java` | 护栏 B：BUSY 状态、计数、判定 |
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java` | 护栏 B：探针分段状态与汇总接入 |
| `android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java` | 护栏 B：BusyException 携带等待时长、abandoned 时间戳 |
| `android/catvod/src/test/java/com/m3catvod/catvod/ProbeAnalysisSelfTest.java` | 测试 |
| `android/catvod/src/test/java/com/m3catvod/catvod/SpiderTaskSchedulerSelfTest.java` | 测试 |
| `lib/providers/catvod_providers.dart` | 护栏 A：隔离名单核对与告警 |
| `test/isolation_guardrail_test.dart`（新增） | 测试 |

**未改动**（`git diff --stat 3c712ac..HEAD -- lib/features lib/ui lib/playback android/app lib/catvod lib/config pubspec.yaml` 输出为空）：聚合白名单与协调器、并发与超时策略、QuarkTvAuth、`_playQuark*`、`pan_identity.dart`、Token 与网盘身份、详情/播放/线路解析、TMDB、折叠屏导航、播放器 UI、站源 JAR/JS/ext/Cookie/订阅。

---

## 2. 护栏 A：质量隔离 key 缺失告警

### 2.1 代码位置

`lib/providers/catvod_providers.dart`

| 符号 | 作用 |
| --- | --- |
| `const String kIsolationAuditTag = 'AGG isolate';` | 日志前缀，便于 `adb logcat -s flutter:V` 过滤 |
| `List<String> missingIsolatedKeys(Iterable<String> siteKeys)` | 以 `kAggregateQualityIsolated` 的 key 为准，与有效站源 key 求差集（排序后返回） |
| `String? auditIsolationKeys({required String configVersion, required Iterable<String> siteKeys, void Function(String line)? sink})` | 执行核对；同一 `(configVersion, missing)` 组合只输出一次，重复调用返回 `null` |
| `@visibleForTesting void resetIsolationAuditForTest()` | 单测重置去重状态 |
| `subscriptionProvider` | **核对点**：配置加载即核对（不是等用户搜索） |

日志形态：

```
AGG isolate ok ver=497e334e known=新6V,AiDj
AGG isolate MISSING ver=497e334e missing=AiDj known=新6V,AiDj
```

### 2.2 设计取舍

1. **只按 `site.key` 匹配**，不按显示名（R3 已证明 `AiDj` 的真实显示名是 `❤️AI剧┃弹幕`，按名匹配必然漏）。
2. **核对的是「当前有效配置」**：先减去用户禁用的站点，再用 `effective.configVersion` 记账。设备上用户禁用了 `seed`，所以日志里的 `ver=497e334e` 正是 47 站有效配置的版本 —— 这本身也是一条「审计用的是有效集合」的证据。
3. **缺失只告警不改行为**：不自动移除、不自动新增、不降级为按名匹配。
4. **去重但不吞证据**：同一配置版本重复构建只打一行；配置版本变化（订阅更新、启用/禁用站点）会重新核对并再打一行。

---

## 3. 护栏 B：探针 BUSY 状态独立

### 3.1 代码位置

| 文件 | 位置 | 改动 |
| --- | --- | --- |
| `ProbeAnalysis.java` | 常量区 | `BUSY = "BUSY"`、`TALLY_PASS/PARTIAL/BLOCKED/FAIL/BUSY/SIZE` |
| `ProbeAnalysis.java` | `tally(String status, int[] counters)` | BUSY 只进自己的格子；`NOT_APPLICABLE` / `NOT_TESTED` 不入账 |
| `ProbeAnalysis.java` | `isBusy(Throwable)` | 沿 cause 链最多 8 层，命中 `SpiderTaskScheduler.BusyException` 或消息含「源站忙」 |
| `ProbeAnalysis.java` | `busyNote(Throwable)` | 产出 `scheduler_busy wait=<n>ms`（拿不到等待时长时退化为 `scheduler_busy`） |
| `ProbeAnalysis.java` | `homeStatus/categoryStatus/searchStatus/detailStatus/playerStatus` | `error != null` 分支**最先**判 `isBusy` → `BUSY`（优先于 `BLOCKED`/`FAIL`） |
| `SpiderTaskScheduler.java` | `BusyException` | 增加 `final long waitedMs` 与 `BusyException(String, long)`；busy 分支用真实放弃时刻计算 `since_abandon` |
| `SpiderTaskScheduler.java` | `abandonedAt` | `TimeoutException` 时记录放弃时间戳，`execute()` 的 `finally` 清除 |
| `CatVodEngine.java` | `probeSites()` | `int[] tally` + `busyStages`；instantiate / home 用 `tally()`；五个阶段 BUSY 时写 `note` 并 `busyStages++` |
| `CatVodEngine.java` | `PROBE_SUMMARY` | 变为 `tested= pass= partial= blocked= fail= busy= busy_stages= elapsed_ms=` |

`PROBE_SUMMARY` 的六个结论格互斥且相加等于实际判定过的阶段数（`NOT_APPLICABLE` / `NOT_TESTED` 不入账）；`busy_stages` 单独记录「多少次阶段调用被调度器挡回」，与站点级 `busy` 区分。

### 3.2 语义

- **BUSY 不是站点的问题**：任务因同 `siteKey` 仍被上一次调用占用（abandoned 但未真正结束）而未执行。
- **BUSY 不计入 FAIL、也不计入 PASS**；BLOCKED（真实超时）、FAIL（真实异常）判定规则完全未改。
- 保留原始信息：`exception_type` 仍是 `…SpiderTaskScheduler$BusyException`，`exception_message` 保留「源站忙：上一次请求仍在执行，请稍后重试」，`note` 记录 `scheduler_busy wait=<n>ms`。
- 前台不受影响：`scheduler.call` 的 busy 快速返回、`BusyException` 类型、`AGG … status=busy err=SourceBusy` 映射路径均未改。

---

## 4. 测试结果

### 4.1 Java（JVM 直跑，无 JUnit 依赖）

```
javac -encoding UTF-8 -d out \
  android/catvod/src/main/java/com/m3catvod/catvod/SpiderTaskScheduler.java \
  android/catvod/src/main/java/com/m3catvod/catvod/ProbeAnalysis.java \
  android/catvod/src/test/java/com/m3catvod/catvod/ProbeAnalysisSelfTest.java
java "-Dfile.encoding=UTF-8" -cp out com.m3catvod.catvod.ProbeAnalysisSelfTest
```

- `ProbeAnalysisSelfTest`：**all 69 assertions passed**
  - `testBusyStatus()`：五阶段 BUSY、包装异常穿透、Spider 自身 NPE 仍 `FAIL`、真实超时仍 `BLOCKED`、缺类异常仍 `FAIL`、`note` 保留等待时长。
  - `testBusyDoesNotPolluteFail()`：`tally` 后 FAIL/PASS 计数不变、BUSY 单独计数、`NOT_APPLICABLE`/`NOT_TESTED` 不入账。
- `SpiderTaskSchedulerSelfTest`：**all 30 assertions passed**
  - 新增断言：`waitedMs >= 0` 且 `< 5000`、日志正则 `since_abandon=\d+ms`；实测 `waitedMs=207ms`、busy 调用返回耗时 `3ms`。

### 4.2 Dart

```
flutter test test/aggregate_search_coordinator_test.dart test/vertical_dock_geometry_test.dart test/isolation_guardrail_test.dart
```

- **64 passed**（协调器 21 + 纵向导航几何 37 + 隔离护栏 6）。
- `test/isolation_guardrail_test.dart` 六例：两 key 均存在 → `ok`；缺失 → `MISSING` 且带缺失 key；显示名变化但 key 不变 → 仍 `ok`（并断言「按名匹配必然缺失」）；同名不同 key → 只隔离 key 命中者；新增站源 → 不受影响；同一配置只记一次、换版本再记。
- `flutter analyze lib`：**168 issues，0 error / 0 warning 新增**（基线同为 168）。

---

## 5. 真机验证

### 5.1 护栏 A（PASS）

`docs/evidence/source_p2_05_r4/isolation_audit.log`（App 冷启动 15 s 内）：

```
AGG isolate ok ver=497e334e known=新6V,AiDj
```

- `ver=497e334e` 与设备当前有效配置（48 站减去用户禁用的 `seed`）一致 → 核对用的是有效集合。
- 本轮 8 次聚合搜索的 `AGG summary` 全部带 `isolated=2`，且不存在 `src=新6V` / `src=AiDj` 的逐源记录 → 隔离行为与 R2 一致。

### 5.2 护栏 B（代码与汇总 PASS / 触发 NOT_TRIGGERED）

`docs/evidence/source_p2_05_r4/probe_busy_section.log`（干净冷启动 + 探针跑完 48 站）：

```
PROBE_SUMMARY tested=48 pass=20 partial=5 blocked=18 fail=5 busy=0 busy_stages=0 elapsed_ms=183014
```

`docs/evidence/source_p2_05_r4/probe_busy_attempt.log`（探针运行期间连续 8 轮前台聚合搜索施压）：

```
PROBE_SUMMARY tested=48 pass=24 partial=13 blocked=7 fail=4 busy=0 busy_stages=0 elapsed_ms=98886
SPIDER timeout key=… prio=bg wait=8001ms budget=8s queued_dropped=0/1
```

- 汇总字段顺序与互斥关系符合设计（`pass+partial+blocked+fail+busy` 恰为判定过的阶段数）。
- 施压轮共 43 次后台超时、26 次 `orphan=1`，其中 3 次 `queued_dropped=1`（吃瓜、厂长）—— **丢弃排队任务的代码路径确实被触发**，但这些被丢弃的调用方是并发的重复提交，其异常没有落到任何探针阶段记录上，因此本轮没有任何 `PROBE … "status":"BUSY"` 记录。

### 5.3 为什么本轮构造不出探针 BUSY（结构性原因）

1. 探针同一站点的阶段是**串行**的：上一阶段超时后，`yieldStage()` 还会 `awaitBackgroundIdle(8000)`，多数情况下旧任务已结束、`siteKey` 已释放。
2. 站点 `home` 一旦 `BLOCKED`（8 s 无响应），`homeUsable=false`，后续 `category/search/detail/player` 全部 `NOT_APPLICABLE` —— 该站点根本不会发起第二次调用，也就没有 busy 的机会。本轮 `blocked=18` 全部属于这种形态。
3. 能产生 BUSY 的组合只有「home 成功 + 下一阶段又超时 + 旧任务在 8 s 宽限后仍未结束」（R2 的剧圈就是这个形态），这取决于上游当时是否真的挂住 16 s 以上，不可人为稳定构造。

**因此本项如实记为 NOT_TRIGGERED**，不以单测或推理替代真机证据；BUSY 归类能力由 §4.1 的 69 条断言（含包装异常、五阶段、`tally` 不污染 FAIL）与 §6 的前台 busy 真机证据共同支撑。

---

## 6. 修改前后行为对照

| 维度 | R3（`3c712ac`） | R4（本阶段） | 结论 |
| --- | --- | --- | --- |
| 隔离名单生效方式 | 按 `site.key`，无缺失核对 | 按 `site.key`，**配置加载即核对**，缺失打 `AGG isolate MISSING …`，按版本去重 | 增强，不改变隔离结果 |
| 新6V / AiDj 行为 | 不参与聚合，`isolated=2` | 同上（真机 8 轮全部 `isolated=2`） | 一致 |
| 探针 busy 归类 | 记 `FAIL`（R3 发现剧圈 0 ms `FAIL BusyException`） | 记 `BUSY`，单独计数，不进 FAIL/PASS | 消除诊断污染 |
| `PROBE_SUMMARY` | `tested pass partial blocked fail elapsed_ms` | 追加 `busy= busy_stages=` | 向后兼容（老字段顺序不变） |
| 前台 busy 快速返回 | `BusyException` → `status=busy err=SourceBusy` | 未改动（`SpiderTaskScheduler.call` 分支与 Dart 映射均未动） | 一致 |
| 同 key 互斥 / abandoned | 保留 key 直到任务真正结束，超时丢弃排队同 key | 同上，仅补 `waitedMs` 与 `abandonedAt` 记账 | 一致（自测 30 断言覆盖） |
| 前台预算 | Dart 9 s / 整体 15 s / Java 10 s | 未改动 | 一致 |

---

## 7. 构建与交付

| 构建 | 大小 | SHA-256 | 说明 |
| --- | --- | --- | --- |
| 第 1 次 | 17,017,199 B | `563B92AD61F9E5921B22261A2C440199023810D09B81F97E3798DD428032F631` | 审计还挂在 `aggregateSourcesProvider`，启动不触发（装机 11:20:56） |
| 第 2 次（最终） | 17,016,891 B | `6B8D52CC74C16D7403F2720F3069DF1B247C23BE1E5AE31C62D97899E6FCE1CA` | 审计移入 `subscriptionProvider`，冷启动即核对 |

> 说明：本阶段**必须重建 APK**（生产代码有改动），两次 SHA 均如实记录；当前设备安装的是第 2 次构建。

证据目录 `docs/evidence/source_p2_05_r4/`：

| 文件 | 内容 |
| --- | --- |
| `isolation_audit.log` | 冷启动 `AGG isolate ok …` 原始日志 |
| `probe_busy_section.log` | 干净冷启动全量探针日志（含 `PROBE_SUMMARY … busy=0`） |
| `probe_busy_attempt.log` | 探针期间 8 轮前台施压日志（`queued_dropped`、`orphan=1`、最终 summary） |
| `tools/probe_busy_probe_run.ps1` | 施压脚本（坐标与流程，供复核） |
| `ui_site_picker.png` | 尝试进入站点选择器时的界面（未提供站点切换入口） |

---

## 8. 未解决项与风险

| 编号 | 项 | 说明 |
| --- | --- | --- |
| R4-1 | 探针 BUSY 真机未触发 | 见 §5.3；需要等上游自然出现「home 成功 + 后续阶段挂住 >16 s」才可能复现，本轮不做人为注入 |
| R4-2 | 隔离告警未做「设备级 MISSING 演示」 | 变更用户禁用站点会污染配置，故只在单测覆盖缺失路径 |
| R4-3 | `queued_dropped` 的调用方身份不可见 | 日志只记丢弃数量；若要定位是谁被丢弃，需要额外的调用方标记（本阶段未做，避免扩大改动面） |

---

## 9. 停止条件核对

- 探针：本轮已跑完（`elapsed_ms=183014` / `98886`），调度器收尾无遗留（见 `probe_busy_attempt.log` 末尾 `SPIDER done` / `released` 序列）。
- 生产代码：改动集中在 §1 的 6 个文件 + 1 个新增测试，保护范围 `git diff` 为空。
- 白名单：未改（`kAggregateFirstBatch` 与 R3 完全一致）。
- 夸克 / 播放器 / 导航 / TMDB：未改，本轮未触发授权。
- 本阶段结束，不进入 P2-06。
