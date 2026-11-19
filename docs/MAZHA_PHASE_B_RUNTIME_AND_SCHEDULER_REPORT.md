# MAZHA 阶段 B 报告：运行时能力与搜索调度

> 范围：roadmap 的 **B-1（调度可解释性）/ B-2（运行时能力矩阵）/ B-3（失败分类与调度关联）**。
> 用户任务书里出现的「B1 + E3 → B2 → B3」来自**原编号**，其中 B1/E3 属阶段 C（本地代理 Range/206/云盘流/地址刷新/线路择优），本轮按 `MAZHA_IMPLEMENTATION_ROADMAP.md` 的 B 段执行，C 侧一律 **NOT STARTED**，不得写成 PASS。
> 阶段 A 保持冻结状态：**PARTIAL**（A1/A2 BLOCKED、A4-MODEL/A5 PARTIAL），本轮未重做阶段 A 功能、未改 M3 Expressive UI、未新增第五大系统、未降低真机标准。

---

## 1. 逐项状态

| 项 | 状态 | 依据 |
| --- | --- | --- |
| B-1 搜索调度可解释性 | **PASS** | `AGG plan` 有 `per_src_ms/dyn/by_runtime/expect/dups`；`AGG summary` 有 `src/planned/dups/notpart/accounted/ok`；真机 `accounted=147 planned=147 dups=3 ok=true` |
| B-2 运行时能力矩阵 | **PASS** | `SOURCE_03_D RUNTIME_MATRIX` 两类配置真机产出；`test/runtime_capability_test.dart` 11 例；见 `MAZHA_RUNTIME_CAPABILITY_MATRIX.md` |
| B-3 失败分类与调度关联 | **PASS** | `kinds=` 覆盖 class-missing/runtime-failed/timeout/busy；真机 `fail=91 timeout=7` 对应 `kinds` 合计 98，无 `unknown` 漂移（`unknown=1` 是状态桶不是失败类） |
| 超时 / 取消 / 隔离 / 释放 | **PASS（B 阶段已验）** | 阶段 B2 的 `SpiderTaskScheduler` 状态机与 `AGG life … cancel-result stopped=true` 未回退；本轮隔离回归 43 例测试全绿 |
| 部分结果先行与最终汇总 | **PASS** | `emit()` 每完成一源即推快照，汇总结论在 `Future.wait` 后无条件打（预算到点也打） |
| 当前源隔离保护 | **PASS** | 启动只解析上次使用源（2050 冷启 `gen=1 key=src_e828cad2 sites=229`）；搜索范围随源变化（50 站源 → `src=31`；229 站源 → `src=147`） |
| A5 真实 drpy 站源链路 | **PARTIAL** | 发现/导入/持久化/初始化/首页/分类 PASS；搜索 `hits=0` → 详情/线路/选集/播放不可达（阻塞原因见 §4） |
| C 侧 B1/E3（代理 Range、云盘流、地址刷新、线路择优） | **NOT STARTED** | 本轮按任务边界不做 |

---

## 2. B-1：调度可解释性

### 2.1 改了什么

`lib/catvod/aggregate_search_coordinator.dart`

- 计划行新增四个字段：
  - `per_src_ms`：本轮单源等待上限（动态预算生效后的真实值）。
  - `dyn=on|off`：是否触发动态收缩（≥120 源 → 12 s，≥60 源 → 15 s，否则沿用 20 s；**整体 45 s 与并发 6 不变**）。
  - `by_runtime=java:112,cms:13,js:22`：本轮实际参战的站点按运行时分布。
  - `expect=known:N,low:M`：历史成功率已知的源数、以及"连续 ≥3 次尝试 0 命中"的低期望源数。
  - `dups=N`：配置里重复 `site.key` 被合并掉的数量。
- 汇总行新增：
  - `planned`（入队参战源数，去重后）、`notpart`（入队但预算到点前没被发出去的源，**记 notParticipating 而不是 timeout**）、`accounted`（有明确终态的源数）、`ok`（`accounted == planned`）。
- 去重：同一 `site.key` 在配置里重复出现时只跑一次，并把差额记进 `dups=`，避免"计划 150、实际 147"被误读成丢源。
- 收尾兜底：任何还停在 `searching` 的源（预算到点、worker 提前返回）一律落成明确终态——发出过请求的记 `timeout`，没发出去的记 `notParticipating`，不允许静默消失。

### 2.2 真机证据

修复前（APK 2049，同一关键词 `solo`）：

```
AGG plan sid=1 kw=solo src=150 conc=6 per_src_ms=12000 overall_ms=45000 ver=fp2:… dyn=on by_runtime=cms:14,java:114,js:22 expect=known:0,low:0
AGG summary … src=147 planned=150 hit=3 empty=44 timeout=2 fail=93 busy=0 net=0 unknown=1 auth=4 isolated=0 unhealthy=0 notpart=0 budget=ok max_dur=10005ms kinds=spider-class-missing:71,spider-runtime-failed:24,timeout:2 inflight=0 n=43 ms=18125 accounted=147 ok=false
```

修复后（APK 2050，同关键词）：

```
AGG plan sid=1 kw=solo src=147 dups=3 conc=6 per_src_ms=12000 overall_ms=45000 ver=fp2:… dyn=on by_runtime=cms:13,java:112,js:22 expect=known:0,low:0
AGG summary … src=147 planned=147 dups=3 hit=4 empty=40 timeout=7 fail=91 busy=0 net=0 unknown=1 auth=4 isolated=0 unhealthy=0 notpart=0 budget=ok max_dur=10008ms kinds=spider-class-missing:70,spider-runtime-failed:21,timeout:7 inflight=0 n=45 ms=28921 accounted=147 ok=true
```

- `planned=150 / src=147` 的真因不是"丢了 3 个源"，而是配置里 **3 个重复 `site.key`** 被 `states` 的 map 合并（`dups=3`）。
- 修完后恒等式成立：`hit 4 + empty 40 + timeout 7 + fail 91 + busy 0 + auth 4 + isolated 0 + notpart 0 + unknown 1 = 147 = planned`，`accounted=147 ok=true`。
- 证据：`docs/evidence/source_p7_phase_b/device_2050_agg_accounting.txt`、`device_2049_runtime_and_scheduler.txt`。

---

## 3. B-2：运行时能力矩阵

完整规则、真机矩阵与 drpy 逐阶段统计见独立文档 **`MAZHA_RUNTIME_CAPABILITY_MATRIX.md`**。要点：

- 判定只看 `api` 形状 + `type` + 是否有 `spider`，**不看站点名、不按站打补丁**。
- 真机两类配置：`total=49 java=46 js=3 … blocked=0`（单源）与 `total=234 java=165 js=51 py=3 cms=15 … blocked=3 why=no-python-runtime:3`（多仓）。
- Python 明确阻塞，不引入运行时、不伪装支持。

---

## 4. B-3 + A5：失败分类与真实 drpy 站链

### 4.1 失败分类闭合

- `kinds=` 现在覆盖全部非成功终态：`spider-class-missing` / `spider-runtime-failed` / `timeout` / `busy`。
- 真机对照：`fail=91`（其中 class-missing 70 + runtime-failed 21）+ `timeout=7` = 98 = `kinds` 合计 98。
- `unknown=1` 是**状态桶**（内核把异常吞成空结果），不是失败类，已单列，不与 `kinds` 混算。
- 单测：`test/aggregate_search_diagnostics_test.dart` 5 例（缺类/超时+忙分离/计划行字段/预算未出队记 notpart/重复 key 去重）。

### 4.2 A5 真实 drpy 站源逐环节（`dr_360影视`）

| 环节 | 结果 | 证据 |
| --- | --- | --- |
| 发现 | PASS | 配置 `m.json` 内含 `dr_*` 13 个 drpy 站 |
| 导入 | PASS | 订阅页添加成功，`SOURCE_03_C node depth=0 fmt=tvboxJson ok=true sites=234` |
| 持久化 | PASS | 冷启后仍是 `key=src_e828cad2 sites=229`，`gen=1` |
| 初始化 | PASS | `PROBE init PASS`，`site.initialize sites=235 lives=3 parses=27` |
| 首页/分类 | PASS | `home PASS`（4 个分类）、`category PASS`（183 ms，`list_count=1`，`has_vod_id=true`） |
| 搜索 | **阻塞** | `search PARTIAL`，`kw=无数据/电影/naruto` 三次全 `hits=0` |
| 详情 | 阻塞（因搜索为空） | `detail FAIL vod_id=no_data`；38 条样本里只有 4 条拿到 PASS |
| 线路 / 选集 | 阻塞 | 无详情可进，`player NOT_APPLICABLE` |
| 播放地址 | 阻塞 | 同上；38 条样本里 4 条 PARTIAL、34 条 NOT_APPLICABLE，无一 PASS |

阻塞原因（不伪装）：

1. **站点自身搜索返回空**：同一份配置下 drpy 站点 `search` 全部 `hits=0`，而 `init/home/category` 均 PASS，说明 QuickJS 运行时与脚本本身没问题。
2. **部分配置的脚本地址 404**：`libs/js/drpy2.min.js` 200（43,377 B），`lib/drpy2.min.js` 404，少数站点写的是后者，表现为"能实例化但没有数据"。
3. 因此「导入一个普通 npm JS 成功」**不等于** drpy 兼容——A5 判定维持 **PARTIAL**，不因导入链路通过而升级。

---

## 5. 隔离回归

- 启动只解析上次使用源：2050 冷启 `SOURCE_02_ACTIVE ready key=src_e828cad2 sites=229 gen=1 parse=1114ms`（没有把 4 条订阅一起解析合并）。
- 搜索范围跟随当前源：50 站源一轮 `src=31`；229 站源一轮 `src=147`（不再是合并后的 150/152）。
- 切源会取消旧任务、旧结果不写入新源：`generation` 守卫 + `_cancelSession('superseded'/'stream-cancelled'/'budget-expired')` 未改。
- 回归测试 43 例全绿：`test/active_source_isolation_test.dart`（12）+ `test/subscription_envelope_test.dart`（11）+ `test/single_file_sources_test.dart`（14）+ `test/subscription_relative_paths_test.dart`（6/7）。

---

## 6. 本轮代码改动

| 文件 | 改动 |
| --- | --- |
| `lib/catvod/runtime_capability.dart` | 新增：运行时判定 + 能力矩阵 + 汇总行 |
| `lib/catvod/catvod_repository.dart` | `_finish()` 打 `SOURCE_03_D RUNTIME_MATRIX`；配置内相对 `ext`/`api` 解析为绝对地址（drpy 站能真正跑起来的前提） |
| `lib/catvod/aggregate_search_coordinator.dart` | B-1 计划/汇总字段、动态预算、去重 `dups`、未出队记 `notpart`、`kinds` 补 `timeout/busy`、`_isBusyError` 认 `code=busy` |
| `lib/config/tvbox_config.dart` | 单文件站源相对路径解析所需的站点字段/工具 |
| `test/runtime_capability_test.dart` | 新增 11 例 |
| `test/aggregate_search_diagnostics_test.dart` | 新增 5 例 |
| `test/subscription_relative_paths_test.dart` | 新增 7 例 |

**没有改动**：`android/`（并发 6 与 `SpiderTaskScheduler` 原样）、`spider/`、`pubspec.yaml`、M3 Expressive 外观与导航、阶段 A 已交付的隔离/导入逻辑。

---

## 7. 验收数据

| 项 | 值 |
| --- | --- |
| 单测（全量） | `flutter test` → **621 passed / 16 failed**（16 条与 `092cebb` 基线逐条一致：`app_smoke_test`1、`l10n_coverage_test`1、`player_tracks_test`1、`source_health_e2e_test`4、`source_health_persistence_test`3、`source_health_test`4、`vertical_dock_geometry_test`2） |
| 新增测试 | 23 条（11 + 5 + 7） |
| 静态检查 | `flutter analyze lib --no-pub` → **246 issues / 0 error**（与阶段 A 持平） |
| APK | versionCode **2050**、`18,697,916 B`、SHA256 `70BBA4A707AE4707143F9E7E0BAF4094E612DC17FCD2F28A8459A10AEEE25439`、安装时间 `2026-11-19 11:23:50` |
| 设备 | W25 / SM_W9025 / `RFCX61NMQQM` |

---

## 8. 未完成项与风险

1. **A5 仍未 PASS**：drpy 站点搜索 0 命中，详情/播放链路无法在真机走通；需要换一份搜索可用的 drpy 配置，或等站点侧恢复。这是本次 A5 保持 PARTIAL 的唯一原因。
2. **`notpart` 的真机样本为 0**：本轮两轮搜索都在 45 s 预算内跑完了全部源，`notpart` 分支只有单测覆盖。要拿到真机 `notpart>0` 需要构造超大队列（≥300 源）或把预算压到极小，本轮未做。
3. **`busy` 无真机样本**：`kinds` 已支持，但本轮未观测到 `busy`，只有单测覆盖。
4. 阶段 C（本地代理 Range/206、云盘流、地址刷新、线路择优）**NOT STARTED**，不得计入本阶段成果。

---

## 9. 提交与工作区

- 代码与文档分两次提交（见 `git log`）。
- 提交后 `git status` 应为 clean；`android/`、`spider/`、`pubspec.yaml` 相对 `166e1b1` diff 为 0。
- 阶段 A 六个提交（`e5e68f0` / `2cf9d21` / `da4248c` / `60d8cd8` / `5faec0b` / `166e1b1`）未被改写。
