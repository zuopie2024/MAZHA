# SOURCE-P2-06-2.2：健康度持久化与生命周期治理

- 基线：`8efad93`（P2-06-2.1 交付）→ 本阶段代码 `d0e571a`；报告与证据见本文件所在提交
- 分支：`main`；工作区 clean
- 设备：SM-W9025 / Android 15 / `versionName=0.1.0`
- 最终 APK：`17,043,715 B` / `8aeee68dce0b2f2f2af0e1edad1bd7309fb49f86935bfa0a3e7316f46e673d48`
  （装机 `lastUpdateTime=2026-11-10 14:11:01`）

---

## 1. 目标与边界

只做两件事：**让自动健康度跨重启不丢**、**让人工隔离不被任何自动逻辑解除**。

不做：扩站源白名单、改调度器/预算、修 JS Spider 异常协议、接 `PLAYER_PREPARED`/`PLAYBACK_STARTED`
回调、接 TMDB、改播放器/详情页/折叠屏导航。

## 2. 数据分类（审计结论）

`SourceHealthStore` 的字段按"谁有权改它"劈成两类，存储与生命周期完全分开：

| 类 | 字段 | 谁改 | 绑指纹 | 重启后 |
| --- | --- | --- | --- | --- |
| **A 自动健康度** | `state`、`lastSearchSuccessAt`、`lastDetailSuccessAt`、`lastEmptyAt`、`lastBusyAt`、`lastNeedsAuthAt`、`lastUnknownAt`、`lastNetworkErrorAt`、`consecutiveTimeouts`、`consecutiveFailures`、`consecutiveFaults`、`consecutiveSuccesses`、`searchSuccessCount`、`detailSuccessCount`、`searchHitKeywords`、`searchVerified`、`detailVerified`、`legacyVerified`、`playback`、`unhealthySince`、`lastChangeReason` | 搜索/详情/播放的真实结果 | **是** | 指纹一致才恢复 |
| **B 人工隔离** | `manualIsolated`、`manualReason`、`manualIsolatedAt`、`manualSource` | 只有 `isolateManually` / `releaseManualIsolation` | **否** | 无条件恢复 |

`unknownCount` / `networkErrorCount` / `detailFailureCount` 属 A 类统计，随 A 段一起走。

## 3. 存储格式与版本策略

单键、单次写（`SharedPreferences.setString`），避免"写一半"的跨键不一致：

```json
{
  "v": 1,
  "fingerprint": "fp2:caa8f739…9032d8ac0dc3b8187ef620096ed412b0",
  "savedAt": 1794291129316,
  "manual": { "AiDj": { "r": "人工观察", "at": "1794…", "src": "operator" } },
  "auto": {
    "玩偶": {
      "st": "candidate", "up": "1794…", "ls": "1794…", "ld": null,
      "le": null, "lb": null, "ln": null, "lu": null, "lne": null, "us": null,
      "kw": ["黑色五叶草 第二季", "救下蛟龙我坐拥整片大海"],
      "sv": true, "dv": false, "lg": false,
      "uc": 0, "nec": 0, "df": 0,
      "ct": 0, "cf": 0, "cfa": 0, "cs": 1,
      "soc": 2, "doc": 0, "pb": 0, "rs": "search_hits_incomplete(1)"
    }
  }
}
```

- **不含任何凭据**：无 Token、Cookie、密码、完整 `ext`；只有状态、计数、时间戳与用户输入过的片名（关键词）。
- **版本策略**：`kHealthSchemaVersion = 1`。版本不认识 → 自动段整段丢弃、人工段尽量保留；**不猜、不迁移**。
- **旧格式**：指纹必须 `fp2:` 开头且与当前一致才恢复自动段；`3f2d72b0.c22a73a8` 这类旧串一律不恢复。
- **清理**：`kHealthRecordTtl = 30 天`、`kHealthRecordLimit = 64`，超期/超额先淘汰"最久未更新的非人工记录"，人工隔离永不清理。
- **写节流**：`kHealthSaveDebounce = 400 ms`，连续 8 个源的结果只落一次盘。

## 4. 冷启动时序与"采用磁盘指纹"

真机暴露的问题链（三代修复，留证以便复核）：

1. **`restore()` 时 `configVersion` 是空串** → `fp_match=false` → `auto=0 dropped=6`，六条记录全丢（`boot_2_restart.log`）。
2. **挂起恢复（`_pendingRestoreRaw`）** 等 `ref.listen(configVersionProvider)` 触发 → 冷启动该 listener 未被重算，只有 `deferred`、没有 `restore ok`（`boot_3_restore_after_fix.log`）。
3. 把绑定挪进 `aggregateSourcesProvider` → 首页不读该 provider，仍然 `deferred`（`boot_4_after_bind_fix.log`）。

最终方案——**恢复即采用磁盘里的指纹**：

```
restore()
  ├─ load() 失败 / 空 → load_failed / empty
  ├─ 读 payload.fingerprint（fp2: 开头）
  │    └─ configVersion 为空时：configVersion = 磁盘指纹，打 assumed_fp=…
  ├─ manual 段：无条件恢复（不绑指纹、不看版本）
  ├─ auto 段：仅当 v==1 且 fingerprint == configVersion 才恢复
  ├─ _sanitizeTimes()：未来时间戳夹回现在；缺 unhealthySince 补点
  └─ prune()：30 天 TTL + 64 条上限（人工隔离豁免）
```

真实指纹随后到达时 `bindConfigVersion(v)`：

- `v.isEmpty` → **直接 return**（"还没算出来"不等于"配置变了"）；
- `v == configVersion` → 什么都不做（恢复出来的 unhealthy 保留）；
- `v != configVersion` → 按既有规则降级：计数清零、`searchVerified/detailVerified` 置假、`unhealthy`/`verified` → `candidate`、`lastChangeReason=config_changed`；**人工隔离原样保留**。

好处：冷启动第一轮搜索就带着上次的 `unhealthy`，不必等订阅解析（网络最坏 30 s）。

真机日志（`boot_6_final.log`）：

```
AGG health restore assumed_fp=fp2:caa8f739…ed412b0 (cold start)
AGG health restore ok v=1 schema_ok=true fp_match=true fp=fp2:caa8f739…ed412b0 auto=6 manual=0 dropped=0 pruned=0 records=6
AGG health boot reason=restored auto=6 manual=0 dropped=0 records=6
AGG config ver=fp2:caa8f739…ed412b0 … sites=48 enabled_sites=47 changed=initial
```

杀进程重启后（`round_4_after_restart.log`）：`restore ok … auto=6 records=6`，随后搜索
`AGG summary sid=1 … src=8 … isolated=2 unhealthy=0` —— 计数与能力标记继续累积，不是从零开始。

设备侧存储核对（`prefs_after_restart.txt`，`adb shell su -c` 读取）：

```
agg_source_health_v1">{&quot;v&quot;:1,&quot;fingerprint&quot;:&quot;fp2:caa8f739…&quot;,
"auto":{&quot;玩偶&quot;:{&quot;st&quot;:&quot;candidate&quot;,…&quot;kw&quot;:[&quot;黑色五叶草 第二季&quot;,&quot;救下蛟龙我坐拥整片大海&quot;],
&quot;sv&quot;:true,&quot;dv&quot;:false,…
```

- 键名 `flutter.agg_source_health_v1`（Flutter 前缀由 shared_preferences 自动加）；
- `sv=true` + 两个不同关键词 → 说明"搜索能力"标记确实跨重启保留；
- `manual:{}` → 设备上当前没有人工隔离记录（见 §8 未触发项）。

## 5. 时间与半开机制

- `unhealthySince` 持久化，`canHalfOpen` 用 `difference(since) >= 24h` 判定；重启后未满 24 h 仍拦截，满 24 h 才放行一次试探。
- 时钟可注入：`SourceHealthStore(clock: …)`；所有半开/清理/节流时间都走该时钟。
- **时间回拨**：恢复时把"比现在晚 1 min 以上"的时间戳夹回现在并计 `clamped`，日志 `AGG health restore clock_anomaly clamped=N`；缺 `unhealthySince` 的不健康记录补一个起算点（否则"满 24 h"立刻成立）。
- 人工隔离不受半开影响：`canParticipateAt` 先看 `manualIsolated`。

## 6. 健壮性

| 场景 | 行为 | 证据 |
| --- | --- | --- |
| JSON 损坏 / 截断 | `restore failed: corrupt payload (…, lenB) → 当作无记录`，不抛异常、不造状态 | 测试 14、18 |
| 读取抛异常 | `reason=load_failed`，当作没有记录 | 测试 15 |
| 数据版本不认识 | 自动段丢弃、人工段保留 | 测试 16 |
| 写盘失败 | 只打 `AGG health persist failed: T (kept in memory, bytes=N)`，内存里的 `unhealthy` 不被改回健康 | 测试 17 |
| 部分写入 | 单键单次写 + 解析失败即降级 | 测试 18 |
| 记录膨胀 | TTL 30 天 + 64 条上限，人工隔离豁免 | 测试 22、23 |
| 敏感信息 | 不写 Token/Cookie/密码/`ext`（测试断言 payload 不含这些词） | 测试 21 |

## 7. 测试

新增 `test/source_health_persistence_test.dart` **27 例**，覆盖任务书要求的 17 项并加严：

| # | 用例 | # | 用例 |
| --- | --- | --- | --- |
| 1 | 同指纹恢复计数与能力标记 | 15 | 读取失败降级 |
| 2 | unhealthy 跨重启 | 16 | 版本不认识 |
| 3 | 24 h 前不放行 | 17 | 写失败不改内存 |
| 4 | 24 h 后允许半开 | 18 | 截断写入不造假 |
| 5 | 半开成功后为 candidate | 19 | 时间回拨夹回 |
| 6 | 半开失败重置 24 h | 20 | 缺 `unhealthySince` 补点 |
| 7 | 人工隔离跨重启（原因/时间/来源） | 21 | 敏感信息不落盘 |
| 8 | 自动恢复不解人工隔离 | 22 | TTL 清理保留人工 |
| 9 | 解除隔离回 candidate | 23 | 条数上限 |
| 10 | 指纹变化丢自动留人工 | 24 | **冷启动 coordinator 不调用 unhealthy 源** |
| 11 | 旧格式指纹不恢复 | 25 | 新配置冷启动不拦截 |
| 12 | 跨 siteKey 不串 | 26 | 指纹未知→采用磁盘指纹→真指纹不同才降级 |
| 13 | 停用再启用不继承 | 27 | 恢复后落盘仍同指纹、同 unhealthy |
| 14 | JSON 损坏降级 | | |

- 七个测试文件合跑：**161 passed**
  （`config_fingerprint_test` 22 + `aggregate_search_coordinator_test` 25 + `isolation_guardrail_test` 6
  + `vertical_dock_geometry_test` 37 + `source_health_test` 29 + `source_health_e2e_test` 15
  + `source_health_persistence_test` 27）。
- `flutter analyze lib` → **168 issues（0 error / 0 warning，与基线同数）**。

## 8. 真机验证

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 首次安装（无历史） | `restore empty (first run)` → `boot reason=empty records=0` | `boot_1_first_run.log` |
| 搜索后落盘 | 1829 B payload，含 6 条记录 | `prefs_payload_raw.txt` |
| 重启恢复（最终版） | `assumed_fp=…` → `restore ok auto=6 records=6` → `boot reason=restored` | `boot_6_final.log` |
| 恢复后搜索不重复降级 | 无 `AGG health rebind … degraded`（旧版会误打） | `round_3_before_restart.log` |
| 再次重启仍恢复 | `restore ok auto=6` + `AGG summary src=8 isolated=2` | `round_4_after_restart.log` |
| 设备存储内容 | `flutter.agg_source_health_v1`，`sv=true`、两个关键词、`manual:{}` | `prefs_after_restart.txt` |
| **unhealthy 跨重启（真机）** | **NOT_TRIGGERED** | `unhealthy_attempt.log` |
| **人工隔离跨重启（真机）** | **NOT_TRIGGERED** | 无 UI 入口 |

未触发原因（如实记录，不用单测冒充真机 PASS）：

- **unhealthy**：8 源在真机上交替出现 `timeout` / `busy` / `empty`。`EMPTY` 按设计会清空连续故障计数（"站点答了就是可达"），
  4 轮重复搜索只得到 `timeout=1/0/0/0`、`busy=1`，没有任何源能连出 3 次故障。用它做演示需要"可控慢源"，不属本阶段范围。
- **人工隔离**：运行期没有隔离入口（R4 已记录），也没有 root 写 payload 的手段（release 包不可 `run-as`），
  因此设备上 `manual:{}`。该路径由测试 7/8/9/10/26 覆盖，属"单测证据"，报告不标注为真机 PASS。

## 9. 改动清单

| 文件 | 改动 |
| --- | --- |
| `lib/catvod/health_persistence.dart`（新增） | `HealthPersistence` 抽象、`SharedPrefsHealthPersistence`、`MemoryHealthPersistence`、5 个常量 |
| `lib/catvod/source_health.dart` | `manualIsolatedAt` / `manualSource`；`restore()` / `restoreFromJson()` / `toJson()` / `flush()` / `prune()` / `_sanitizeTimes()` / `_applyAuto()` / `_applyManualSection()` / `_touch()`；`bindConfigVersion` 空指纹短路；所有变更点接 `_touch()` |
| `lib/providers/catvod_providers.dart` | 新增 `healthPersistenceProvider`；`sourceHealthProvider` 注入持久化；`aggregateSourcesProvider` 在拿到指纹时绑定；rebind 日志只在"指纹真变了"时打 |
| `lib/main.dart` | `runApp` 前 `await health.restore()` + 一行 boot 日志 |
| `test/source_health_persistence_test.dart`（新增） | 27 例 |

未改：`SpiderTaskScheduler`、`CatVodEngine`、白名单 8 源、隔离名单、预算（6/9 s/15 s/10 s）、BUSY、`QuarkTvAuth`、
`_playQuark*`、`pan_identity.dart`、播放器、详情页、折叠导航、TMDB、`catvod_api.dart`、`catvod_repository.dart`。

`git diff 8efad93..HEAD -- android lib/ui/player lib/ui/shell lib/ui/detail lib/ui/navigation_dock.dart lib/features pubspec.yaml lib/catvod/catvod_api.dart lib/catvod/catvod_repository.dart lib/catvod/aggregate_models.dart` → **空**。

## 10. 构建过程（同一份代码的多轮验证）

| 时间 | 大小 | SHA256（前 16） | 说明 |
| --- | --- | --- | --- |
| 13:48:41 | 17,042,943 | `4ee39d4dfc806f1e` | 仅持久化，`restore` 用空指纹 → 丢弃 |
| 13:54:33 | 17,043,535 | `0756c27db42437b7` | 挂起恢复，listener 不触发 |
| 13:58:28 | 17,043,291 | `b669b5133ba73b54` | 绑定挪进聚合 provider，首页不读 |
| 14:06:50 | 17,043,647 | `6cee34336854e49e` | **采用磁盘指纹**，恢复成功 |
| 14:11:01 | 17,043,715 | `8aeee68dce0b2f2f` | 修正 rebind 日志误报（最终） |

## 11. 风险与后续

- **R1 首次写入延迟**：节流 400 ms；若用户在 400 ms 内杀进程，最后一次结果可能没落盘。健康度是"趋势数据"，丢一次不影响判定。
- **R2 磁盘 payload 无签名**：本机偏好文件可被同 UID 篡改（需 root）。健康度只影响"谁不参与聚合"，不构成越权面。
- **R3 unhealthy 真机路径仍缺可控演示**：建议后续提供"注入慢源"的调试开关，只用于演练环境。
- **R4 人工隔离缺运行期入口**：当前只有 `SourceHealthStore.isolateManually` 与配置层 `kAggregateQualityIsolated` 两套，建议 P2-06-3 之后合并为单一入口（届时要把持久化里的 `manual` 段作为唯一事实来源）。
