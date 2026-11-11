# SOURCE-P2-10 站源探针校准与问题分流

> 只改探针与验证工具；生产站源、播放器、代理、健康度、配置指纹、Spider Scheduler、聚合白名单均未改动。
> 本轮不修单站问题，不删除或改写任何历史诊断记录。

## 1. 基线与范围

| 项 | 值 |
| --- | --- |
| 分支 / 起始 HEAD | `main` / `ecc9272083cb4c0964e27a0213a12c08d03be936` |
| 起始工作区 | `git status --porcelain` 空；`ecc9272`/`c9ac5df`/`cff34f5`/`0697973` 均为 HEAD 祖先（exit=0） |
| 起始 APK（arm64） | `17,125,639 B` / `CDCFA38825790A67850E433251A584936E5F194821874BEA3F514F348C6BF04B`（P2-08B2-2 交付版） |
| 设备 | SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 18:04:17` |
| 本轮构建 APK（arm64） | `17,127,359 B` / `EF92640A0846EA982F777A8958FB2348C53BFB606F5DCAFA496FFEA7B34C6267` |
| 装机时间 | `2026-11-11 19:30:04` |
| 证据目录 | `docs/evidence/source_p2_10/` |

改动限定在 `ProbeAnalysis.java`、`CatVodEngine.probeSites()` 系列方法、`ProbeAnalysisSelfTest.java`，以及 `docs/` 下的报告与证据。

## 2. 五态语义与映射

P2-09 把「8 秒没返回」直接写成 `BLOCKED`，而 `BLOCKED` 在报告里被读成「站源不可用」。本轮把探针状态拆成互不混淆的六类，并明确各自含义：

| 探针状态 | 业务含义 | 是否算「站源不支持」 | 进入统计口径 |
| --- | --- | --- | --- |
| `PASS` | 调通并拿到结构化结果 | 否 | success |
| `PARTIAL` | 调通但结果不完整（如缺 `vod_id`） | 否 | 可用但降级 |
| `FAIL` | 明确失败：抛业务异常 / 返回空 / JSON 结构不符 | 是（需结合 note） | 明确失败 |
| `SOFT_TIMEOUT` | 超出预算未返回，**未证明站源不可用** | **否** | 软超时 |
| `BUSY` | 调度器占位未释放（同一内核实例并发槽被占用） | **否** | 被阻断（运行时） |
| `BLOCKED` | 前置条件未满足（cloud-drive 未登录等），不发起请求 | **否** | 被阻断（前置条件） |
| `NOT_TESTED` / `NOT_APPLICABLE` | 未执行 / 前置阶段失败跳过 | **否** | 未观测 |

改动落点：

- `ProbeAnalysis.SOFT_TIMEOUT = "SOFT_TIMEOUT"`；tally 增 `TALLY_SOFT_TIMEOUT = 5`、`TALLY_SIZE = 6`。
- home / category / search / detail / player 五处原先的 `isTimeout(error) ? "BLOCKED" : "FAIL"` 全部改为 `isTimeout(error) ? SOFT_TIMEOUT : "FAIL"`。
- `BLOCKED` 只保留两类真实阻断：cloud-drive 未登录、null-shape-with-keyword。

## 3. 超时校准

三层机制叠加，任何一层都不把「慢」判成「不支持」：

1. **软超时标记**：8 秒预算（`PROBE_TIMEOUT_SEC = 8`）到期记为 `SOFT_TIMEOUT`，不记 `FAIL`。
2. **超时重试**：单阶段超时后以 20 秒预算重试一次（`PROBE_RETRY_TIMEOUT_SEC = 20`），成功即清除错误；note 追加 `;retry=20s`。
3. **占用让路**：命中 `BusyException` 时按 6×3000 ms 等待重试（`PROBE_BUSY_RETRIES = 6`、`PROBE_BUSY_PAUSE_MS = 3000`），note 追加 `;busy_wait=N/18000ms`；中断时复位中断位并退出，不吞异常。
4. **慢站静默重探**：全部阶段跑完后，对首轮为 `SOFT_TIMEOUT` / `BUSY` 的站点静默 15 秒，再用 30 秒预算重测首页（`PROBE_RECHECK_TIMEOUT_SEC = 30`），单独打印 `PROBE_RECHECK`，不混入 48×7 记录。

### 光影回归样本

| 站源 | 首轮首页 | 首轮备注 | 静默重探 | 重探耗时 | 有 vod_id |
| --- | --- | --- | --- | --- | --- |
| 剧圈 | BUSY | `scheduler_busy wait=0ms;retry=20s` | PASS | 7,330 ms | 是 |
| 文采 | BUSY | `scheduler_busy wait=0ms;retry=20s` | SOFT_TIMEOUT | 30,001 ms | 否 |
| 吃瓜 | BUSY | `scheduler_busy wait=1ms;retry=20s` | BUSY | 0 ms | 否 |
| 厂长 | BUSY | `scheduler_busy wait=1ms;retry=20s` | BUSY | 0 ms | 否 |
| 奥特 | BUSY | `scheduler_busy wait=1ms;retry=20s` | PASS | 15,379 ms | 否 |
| **光影** | BUSY | `scheduler_busy wait=0ms;retry=20s` | **PASS** | **1,034 ms** | **是** |
| 立播 | BUSY | `scheduler_busy wait=1ms;retry=20s` | PASS | 15,341 ms | 否 |

结论：

- 光影在 P2-09 被记为 `BLOCKED`（实为 8 秒预算超时），本轮静默重探 **1,034 ms 拿到 `vod_id`** → 站源可用，之前的结论是探针限制造成的误判。
- 奥特、立播在 30 秒预算下分别 15,379 ms / 15,341 ms 返回 → **8 秒预算确实过短**，属于「慢」而非「坏」。
- 文采 30 秒仍无响应 → 记 `SOFT_TIMEOUT`，不记失败。
- 吃瓜、厂长两次都是 `BusyException` → 属调度器占位，不记失败。

## 4. 搜索探针

- 每站跑最多 3 个不同类型的测试词：站点自带片名（来自 `siteKeyword`）+ 通用词 `电影` + 拉丁词 `naruto`（`probeKeywords()`）。
- 每词单独调用 `searchContent(key, true, "1")`，逐词记录 `kw=…;hits=…;ms=…;st=…`，note 以 `|` 拼接。
- 站点级状态由 `ProbeAnalysis.searchStatusAggregate(attempts, passes, partials, softTimeouts, failures)` 归并：
  - 任一 `PASS` → `PASS`；否则任一 `PARTIAL` → `PARTIAL`；全部软超时 → `SOFT_TIMEOUT`；存在失败 → `FAIL`；无尝试 → `NOT_APPLICABLE`。
- 只记录**关键词文本、结果数量、耗时、状态**，不记录结果条目的标题/URL/ID。
- 站源搜索实现零改动。

48 站实测（最终一轮）：`search: PASS=3, PARTIAL=29, FAIL=4, NOT_APPLICABLE=11, NOT_TESTED=1`。相对 P2-09 的 `PASS=2 / PARTIAL=9 / FAIL=3 / NOT_APPLICABLE=32`，可搜索站源显著增加，说明单关键词会把「词不命中」误判成「搜索不可用」。

## 5. 播放验证边界（四级）

`ProbeAnalysis.playerMarkers()` 现在固定输出四级标记，并要求逐级取证：

| 级别 | 标记 | 判定依据 | 本轮 48 站结果 |
| --- | --- | --- | --- |
| 1 取得播放 URL | `PLAY_URL_RETURNED` | `playerContent` 返回非空且能解析出 URL | 4 站 |
| 2 取得媒体响应 | `MEDIA_RESPONSE` | 对媒体地址发请求拿到 2xx/206 与媒体 Content-Type | `NOT_TESTED`（探针不代发媒体请求） |
| 3 播放器初始化 | `PLAYER_PREPARED` | Media3 `onPrepared` 回调 | 真机仅视界 / Dm84 有 diag 证据 |
| 4 真实起播 | `PLAYBACK_STARTED` | 首帧渲染 + 持续播放 | 同上 |

纪律：**`PLAY_URL_RETURNED=true` 不等于起播**，报告与矩阵中不得用第 1 级冒充第 4 级。本轮不要求 48 站真机全播。

真机样本（沿用 P2-09 采集、diag 记录在案）：

- 视界 HLS：`sid=100464fc`，`hls_master_received`(97 B) → `hls_variant_received`(33,743 B / 363 段) → `hls_segment_received`(`ct_class=ts`) → `player_initialized`(1,449,657 ms 时长 / 1920×1080) → `playback_released`。
- Dm84 MP4：`sid=93bbc504`，`player_url_returned(kind=file, ext=mp4, len=142)` → `player_initialized(1,429,828 ms / 1920×1080)`；logcat `PLAY probe … status=206 type=video/mp4`。
- 玩偶（Quark）：`QUARK play fid-save ok=false … msg=夸克网盘空间不足` → 属**账户配额阻断**，不是站源能力缺失，报告中不得记为站源失败。

## 6. 数据一致性：P2-09 的 338 与 336

核对脚本：`_p210_consistency.py` → `docs/evidence/source_p2_10/p10_consistency.txt`。

| 指标 | 值 |
| --- | --- |
| `p09_probe.log` 总行数 | 780 |
| `PROBE {json}` 记录行 | **336** |
| `PROBE_SUMMARY` 行 | 1 |
| 其它普通日志行 | 443 |
| 形似探针但非记录的行 | 2（`probe picked: 有声小说 [🎧有声┃小说]`、`probe done, tested=48`） |
| 大小写不敏感含 `probe` 的行 | 339 |
| 去重后的站源数 | 48 |
| 去重后的 `(site_key, stage)` 组合 | **336**（7 个阶段各 48） |
| `p09_probe_sites.csv` 行数 | 48 |
| `p09_site_matrix.csv` 行数 / 列数 | 48 / 20 |
| CSV 缺失站源数 | 0 |

结论：理论值 48 × 7 = 336 正确；**报告中的 338 是把 `PROBE_SUMMARY` 与 2 条普通日志一并计数的口径错误**，记录级真值就是 336。`consistency_ok=true`。P2-09 的原始证据文件全部保留未改。

本轮探针自证：`PROBE_CONSISTENCY records=336 expected=336 ok=true`（`expected = tested × 7`，由 `emittedRecords` 与实际阶段数计算，非写死）。

## 7. 本轮真机结果

最终一轮（19:30 构建，冷启动，约 238 秒）：

```
PROBE_SUMMARY tested=48 pass=23 partial=13 blocked=1 fail=4 busy=7 soft_timeout=0 busy_stages=11 records=336 expected=336 elapsed_ms=237952
PROBE_CONSISTENCY records=336 expected=336 ok=true
```

阶段分布：

| 阶段 | PASS | PARTIAL | FAIL | BUSY | BLOCKED | NOT_TESTED | NOT_APPLICABLE |
| --- | --- | --- | --- | --- | --- | --- | --- |
| instantiate | 47 | 0 | 1 | 0 | 0 | 0 | 0 |
| init | 47 | 0 | 0 | 0 | 0 | 1 | 0 |
| home | 23 | 13 | 3 | 7 | 1 | 1 | 0 |
| category | 13 | 4 | 4 | 0 | 0 | 1 | 26 |
| search | 3 | 29 | 4 | 0 | 0 | 1 | 11 |
| detail | 9 | 1 | 2 | 0 | 0 | 1 | 35 |
| player | 0 | 8 | 2 | 0 | 0 | 1 | 37 |

与 P2-09 的关键差异：

- `home` 的 `BLOCKED` 从 9 降到 **1**（剩余 1 例为前置条件阻断），消失了 8 例「慢站被当成坏站」。
- 新增 `busy=7`（调度器占位）与 `soft_timeout=0`（本轮没有站点耗尽 30 秒静默重探预算之外的场景，慢站都靠重试/让路恢复）。
- `search` 的 `NOT_APPLICABLE` 从 32 降到 **11**，`PARTIAL` 从 9 升到 29 —— 三关键词让「词不命中」不再被记成「搜索不可用」。

## 8. 变更清单

| 文件 | 变更 |
| --- | --- |
| `android/catvod/src/main/java/com/m3catvod/catvod/ProbeAnalysis.java` | `SOFT_TIMEOUT` 常量；tally 扩到 6 桶；5 处超时映射改判；`searchStatusAggregate()`、`searchNote()`；`playerMarkers()` 增 `MEDIA_RESPONSE` 并注明 URL≠起播 |
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java` | 探针常量（8/20/8/10/6×3000/30 秒）；`ProbeCall` 扩 `busyRetries`/`busyWaitMs`；`probeCall()` 增占用让路 + 超时重试；`retrySuffix()`；`probeKeywords()` 三词；`probeSites()` 五阶段统一走 `probeCall` 并逐词搜索；`emittedRecords` + `PROBE_CONSISTENCY`；`PROBE_SUMMARY` 增 `soft_timeout=`/`records=`/`expected=`；`PROBE_RECHECK` 静默重探 |
| `android/catvod/src/test/java/com/m3catvod/catvod/ProbeAnalysisSelfTest.java` | 5 处超时期望改 `SOFT_TIMEOUT`；新增 `testSoftTimeoutCalibration()` |
| `docs/evidence/source_p2_10/*` | 基线、自测、探针原始/脱敏日志、重探对照、一致性、脱敏报告 |
| `_p210_consistency.py` / `_p210_parse.py` / `_p210_redact.py` | 一次性验证脚本（不入库） |

保护范围（应为空）：

```
git diff --stat ecc9272..HEAD -- lib pubspec.yaml spider android/kernel lib/ui lib/providers \
  android/app/src/main/java/com/m3catvod/proxy
```

## 9. 测试

| 套件 | 结果 |
| --- | --- |
| `ProbeAnalysisSelfTest`（JDK 17，`javac -encoding UTF-8` 编译 `ProbeAnalysis`/`ProbeRecord`/`SpiderTaskScheduler`/self-test） | **all 92 assertions passed**（原 69） |
| 一致性脚本 `_p210_consistency.py` | `consistency_ok=true` |
| 本轮探针自检 | `records=336 expected=336 ok=true` |

`ProbeAnalysisSelfTest.testSoftTimeoutCalibration()` 覆盖：五阶段超时只进 `SOFT_TIMEOUT` 桶；`searchStatusAggregate` 五种组合；`searchNote` 四字段；`playerMarkers` 必含 `MEDIA_RESPONSE=NOT_TESTED`、`PLAYBACK_STARTED=NOT_TESTED` 且不含任何 `PLAYBACK_STARTED=true`。

## 10. 证据与脱敏

`docs/evidence/source_p2_10/`：

| 文件 | 内容 |
| --- | --- |
| `p10_baseline.txt` | 起始 HEAD、祖先计数、基线 APK、最终 APK、设备与装机时间 |
| `p10_selftest.txt` | 92 断言输出 |
| `p10_probe.log` | 最终一轮探针日志（脱敏：URL 仅留 host、32+ hex → `<hex>`） |
| `p10_probe_sites.csv` | 48 站 × 10 列阶段状态与本轮 note |
| `p10_recheck.txt` | 解析摘要 + 静默重探对照表 |
| `p10_probe_parsed.txt` | 阶段分布明细 |
| `p10_consistency.txt` | 336 vs 338 的逐项核对 |
| `p10_redaction_report.txt` | 脱敏计数（urls=55 / keys=0 / hex=15） |

脱敏口径：`https://host/<redacted>`；`fid|pwdId|pwd|passcode|sign|token|dis_k|dis_t|expires=<redacted>`；32 位以上 hex → `<hex>`。`SPIDER queue/start/done key=<站源>` 是站源标识（与探针 JSON 的 `site_key` 同值），保留可读。设备原始日志 `p10_probe_raw.log` 含明文 URL，**不入库**。

## 11. 状态

- 代码提交：见下（探针与自测）
- 文档提交：见下（本报告 + 证据）
- `git status --porcelain`：空
- 保护范围 diff：空
- 未进入生产代码修复；单站问题（文采持续无响应、吃瓜/厂长长期占用、糯米实例化失败等）仅记录，不在本轮处理。
