# MAZHA 历史失败基线（R0-2）

> 任务 m77119 R0-2。**目的**：把长期挂在 `flutter test` 结果里的 16 条失败变成**可追踪的固定基线**，后续任何一次测试都必须能区分「历史基线失败 / 本轮新增失败 / 已修复 / 新增通过 / 跳过」。

## 0. 基线的定义与判定规则

- **基线首次出现**：`092cebb`（阶段 D 之前的提交）。本文件所有条目在该提交上即已失败，且此后每一轮的失败名单都与之同源。
- **基线口径**：以**全量单次运行**（`flutter test`，不加 `--concurrency` 覆盖、不筛文件）的名称为准。
  子集运行会漂移：本轮对 7 个文件跑子集得到 `+101 -17`（比 16 多 1 条），说明源健康度用例之间存在共享状态/顺序依赖。**子集结果不得作为基线依据。**
- **禁止**：删测试、改断言、扩大 `skip`、把基线改成「预期失败」来制造通过。基线只能是「已知失败清单 + 拆分统计」，不能变成「通过」。
- 命令：`D:\dev\flutter\bin\flutter.bat test`（工作目录 `M3CatVod`）。

## 1. 十六条固定基线

| # | 稳定测试名 | 文件:行 | 失败断言（运行输出原文摘录） | 首现证据 | 当前失败原因（初判） | 与业务相关 | 可独立修复 | 状态 |
|---|---|---|---|---|---|---|---|---|
| B1 | `app shell renders with kernel-backed data` | `test/app_smoke_test.dart:29` | 见运行输出（组断言：壳体渲染/内核数据） | `092cebb` | 冒烟用例依赖真实内核初始化，测试环境无 kernel 数据 | 间接（首屏可用性） | 是（需注入假内核快照） | 基线失败 |
| B2 | `三页用到的 key 在七种语言下都齐全且非空` | `test/l10n_coverage_test.dart:21` | 见运行输出（缺失 key 列表） | `092cebb` | 新增页面 key 未补齐七语言 | 是（多语言 UI） | 是（补 l10n） | 基线失败 |
| B3 | `loading test/player_tracks_test.dart` | `test/player_tracks_test.dart` | 文件加载失败（编译/加载期错误） | `092cebb` | 该文件引用了已改名的符号，整个文件无法加载 | 是（播放器轨道） | 是（修符号引用） | 基线失败 |
| B4 | `自动健康度跨重启恢复 3) 未满 24 h 重启：仍不放行` | `test/source_health_persistence_test.dart:57` | 见运行输出 | `092cebb` | 半开/隔离的时间轴与持久化读回不一致 | 是（源健康度） | 是 | 基线失败 |
| B5 | `自动健康度跨重启恢复 6) 半开失败后重启：仍不健康，且 24 h 从失败时刻重算` | `test/source_health_persistence_test.dart:57` | 见运行输出 | `092cebb` | 失败时刻未持久化为重置锚点 | 是 | 是 | 基线失败 |
| B6 | `冷启动后 coordinator 的实际准入 26) 冷启动指纹未知：采用磁盘指纹立刻恢复，真实指纹不同才降级` | `test/source_health_persistence_test.dart:428` | 见运行输出 | `092cebb` | 冷启动指纹恢复优先级与实现不一致 | 是 | 是 | 基线失败 |
| B7 | `降级与恢复（端到端） 1) 连续 3 次 TIMEOUT → unhealthy，且第 4 次不再发请求` | `test/source_health_e2e_test.dart:89` | 见运行输出 | `092cebb` | 端到端链路里计数口径与单测不一致 | 是 | 是 | 基线失败 |
| B8 | `降级与恢复（端到端） 3) TIMEOUT 与 FAILED 交替累计 3 次 → unhealthy` | `test/source_health_e2e_test.dart:89` | 见运行输出 | `092cebb` | 同上（混合失败类型计数） | 是 | 是 | 基线失败 |
| B9 | `降级与恢复（端到端） 9) 未满 24 h 的成功不能解除隔离` | `test/source_health_e2e_test.dart:89` | `Expected: SourceSearchStatus:<SourceSearchStatus.unhealthy> / Actual: <SourceSearchStatus:<SourceSearchStatus.hasResults>>` | `092cebb` | 成功一次即解除隔离，违背 24 h 半开策略 | **是（会把坏源重新放行）** | 是 | 基线失败 |
| B10 | `降级与恢复（端到端） 12) 半开再次失败 → 继续保持不健康并重置 24 h 计时` | `test/source_health_e2e_test.dart:89` | `Expected: false / Actual: <true>` | `092cebb` | 半开失败未重置计时 | 是 | 是 | 基线失败 |
| B11 | `降级：只有真实故障才计数 连续 3 次真实超时 → unhealthy，前两次不降级` | `test/source_health_test.dart:42` | 见运行输出 | `092cebb` | 计数阈值实现与用例期望差 1 | 是 | 是 | 基线失败 |
| B12 | `恢复：24 h 半开 + 逐级 未满 24 h 不放行半开，满 24 h 才允许参与一次试探` | `test/source_health_test.dart:155` | 见运行输出 | `092cebb` | 半开闸门缺失/提前放行 | 是 | 是 | 基线失败 |
| B13 | `恢复：24 h 半开 + 逐级 未满 24 h 的一次成功不能解锁` | `test/source_health_test.dart:211` | 见运行输出 | `092cebb` | 同 B9 的单测版本 | 是 | 是 | 基线失败 |
| B14 | `恢复：24 h 半开 + 逐级 半开失败 → 重新隔离并重置 24 h 计时` | `test/source_health_test.dart:223` | 见运行输出 | `092cebb` | 同 B10 的单测版本 | 是 | 是 | 基线失败 |
| B15 | `vertical dock geometry at t=0.62` | `test/vertical_dock_geometry_test.dart:37` | `Expected: a value less than <1.0> / Actual: <15.0>` | `092cebb` | 竖向 dock 几何在 t=0.62 时越界 | 是（导航可点性） | 是 | 基线失败 |
| B16 | `vertical lens rect press lift swells the blob past its resting box` | `test/vertical_dock_geometry_test.dart:233` | `Expected: a value greater than <64.0> / Actual: <64.0>` | `092cebb` | 按压抬升幅度不足 1 个逻辑像素级 | 是（视觉反馈） | 是 | 基线失败 |

> B4–B14 共 11 条集中在「源健康度 / 半开 / 24 h 隔离」一族；它们不是 11 个独立 bug，而是**同一套状态机与用例期望不一致**。修复时应作为一个任务成组处理，但**基线里必须逐条保留**，不能合并成「1 条」。

## 2. 每组的分组含义

| 组 | 条目 | 影响 |
|---|---|---|
| 源健康度状态机 | B4–B14（11 条） | 坏源可能被过早放行/隔离计时错乱 → 直接造成「搜索很慢、站点 10 s 无响应」的用户体感 |
| 导航几何 | B15、B16（2 条） | 竖向 dock 命中区与按压反馈偏差 |
| 冒烟/多语言/播放器轨道 | B1、B2、B3（3 条） | 冒烟缺假内核、key 未补齐、`player_tracks_test.dart` 整个文件加载失败 |

## 3. 结果拆分模板（后续每轮必须按此汇报）

```
历史基线失败：16 / 15 / …（逐条列出与本文件 ID 的对应）
本轮新增失败：n（逐条列出，必须给出失败断言原文）
已修复：n（列 ID + 修它的提交）
新增通过：n（本轮新增测试数 + 通过数）
跳过/未执行：n（原因；禁止用 skip 掩盖基线）
```

## 4. 本轮（R0）实际测量

- 全量运行结果见 `docs/MAZHA_PHASE_R0_REPORT.md` §全量测试；本节只登记基线本身，**不把基线写成通过**。
- 已确认：16 条失败与 `092cebb` 同源；子集运行会漂移（`+101 -17`），因此**基线以全量单次运行为准**。
