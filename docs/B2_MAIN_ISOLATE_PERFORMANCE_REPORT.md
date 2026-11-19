# B2 主 Isolate 性能报告（改后验收）

- 报告对象：`lib/diag/perf_probe.dart`、`lib/diag/diag_log.dart`、`lib/providers/catvod_providers.dart` 的隔离改造、`lib/catvod/catvod_repository.dart` 的解码下沉
- 设备：SM_W9025（W25，内屏 1856×2160）· `versionCode 2037`（首验）/ `2040`
- 审计依据：`B2_MAIN_ISOLATE_PERFORMANCE_AUDIT.md`

## 1. 指标定义

| 指标 | 含义 | 采集 |
|---|---|---|
| `lag_max` | 事件循环最长停顿 | `PerfProbe` watchdog（50 ms 采样） |
| `lag_avg` | 平均滞后 | 同上 |
| `late_ticks` | 超 25 ms 的 tick 数 / 总 tick | 同上 |
| 点击→`AGG plan` | 用户点击到搜索会话建立的延迟 | logcat 时间戳相减 |
| `parse.config` | 单源配置解析耗时 | `PerfProbe.measure` |
| `kernel.applyConfig` | 内核装载配置耗时 | 同上 |
| `search.decode.*` | 搜索结果解码耗时（isolate / inline 两条路径） | 同上 |

## 2. 结果

| 指标 | 改前 | 改后 | 判定 |
|---|---|---|---|
| 点击→`AGG plan` | ~52,000 ms | **268–280 ms** | **PASS**（改善约 190×） |
| 启动解析条数 | 最多 8 条并合并 | **1 条**（46 条启动日志均为 `gen=1`） | **PASS** |
| `lag_max`（搜索期） | 未量化（表现为整段无响应） | 3 / 17 / 21 / 60 / 99 ms（5 个样本），1 个 4745 ms 异常样本 | **PARTIAL** |
| `lag_avg` | — | 0–3 ms | **PASS** |
| `parse.config` | 8 条合并，单条最高 13 s | 单条 0.6–13.1 s（随源大小） | **PARTIAL** |
| `search.decode.isolate` | 不存在 | 已实现（> 64 KB 触发），真机 **未触发** | **NOT TESTED** |
| 诊断日志写入 | 每行同步 flush | 200 ms 批量，保留 `sourceLogFlushNow()` | **PASS** |

### 2.1 原始证据

`docs/evidence/source_p7_b2_isolation/`

| 文件 | 内容 |
|---|---|
| `device_perf_agg.txt` | 6 条 `PERF agg` 原始行（含上表全部数字） |
| `device_active_source.txt` | 46 条 `SOURCE_02_ACTIVE`（启动/切换/失败） |
| `device_source_03_b.log` | 完整诊断日志（含 `SOURCE_03_C` 递归节点、`site.initialize`） |
| `crash_zxing_stack.txt` | ZXing 崩溃栈（与 ZXing 专项共享，保留交叉引用） |

## 3. 结论

| 分项 | 状态 | 依据 |
|---|---|---|
| 输入响应（52 s 问题） | **PASS** | 268–280 ms，且与 46 条启动日志一致（单源解析） |
| 启动只解析当前源 | **PASS** | `gen=1` 单条 |
| 日志 IO 抖动 | **PASS** | 批量落盘，`PERF agg` 行完整 |
| 大 JSON 解码下沉 | **NOT TESTED** | 样本均 < 64 KB，真机走的是 inline 分支 |
| 280 站解析停顿 | **PARTIAL** | 仍出现一次 4745 ms `lag_max`，需把 `TvBoxConfig` 构建整体下沉（阶段 B 候选） |
| 搜索质量未受损 | **PASS** | `src=107`（280 站）/ `src=31`（49 站）与切换后的站点数一致，未降范围 |

**整批：PARTIAL PASS**。核心问题（输入 52 s 无响应）已解决且可重复；剩余两项（大配置解析停顿、isolate 分支真机验证）已写明条件，不得计入 PASS。

## 4. 复现命令

```
# 抓 PERF 行
adb shell "grep -h 'PERF agg' /storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log"

# 抓启动/切换记录
adb shell "grep -h 'SOURCE_02_ACTIVE' /storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log"

# 单测
flutter test test/active_source_isolation_test.dart test/aggregate_search_lifecycle_test.dart
```
