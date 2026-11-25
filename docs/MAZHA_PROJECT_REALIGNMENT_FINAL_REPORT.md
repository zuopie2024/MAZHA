# MAZHA 项目纠偏最终报告（PROJECT REALIGNMENT FINAL REPORT）

> 任务 m77000 交付物 ⑦。审计基线：`HEAD = 258bf00`（2026-11-20 16:05:50 +0800），工作区 **clean**。
> 本轮**没有**大规模重构、**没有**改动任何业务代码、**没有**新增 APK；只做事实核对与文档化。

## 0. 本轮交付物

| # | 文件 | 行数 | 作用 |
|---|---|---|---|
| ① | `docs/MAZHA_HISTORICAL_DEBT_REGISTER.md` | 32 条债务（D-001…D-032） | 历史错误总账 |
| ② | `docs/MAZHA_MASTER_CAPABILITY_LEDGER.md` | 138 行逐项 + 12 级层级 | 唯一能力台账 |
| ③ | `docs/MAZHA_ARCHITECTURE_REALIGNMENT.md` | 四系统 + 12 条 AR 决定 | 架构重整 |
| ④ | `docs/MAZHA_REFERENCE_DELTA_2026-11-25.md` | 20 条 RD 差异 | 对标与许可 |
| ⑤ | `docs/MAZHA_REMEDIATION_ROADMAP.md` | 16 项七维评分 | 整改顺序 |
| ⑥ | `docs/MAZHA_BLOCKED_AND_UNVERIFIED_REGISTER.md` | B-01…B-12 | 阻塞与未验证 |
| ⑦ | 本文件 | — | 十问回答 |

## 1. 事实核对（可复算）

| 项 | 结果 | 证据 |
|---|---|---|
| HEAD | `258bf00` | `git log -1` |
| 工作区 | clean | `git status --porcelain` 空 |
| 历史提交 | A–E + E-W1 共 **17 个**全部存在 | `git log -1 --format` 逐个核对：`da4248c`、`60d8cd8`、`5faec0b`、`166e1b1`、`23f7033`、`ede0d93`、`e1ce906`、`5ade974`、`e3cf397`、`2088859`、`2e89fe8`、`fffbd6e`、`5e3073f`、`2ae0ec0`、`bfb130a`、`85924c4`、`b6fa99e` |
| E-W1 命名是否被破坏 | **未破坏**：`lib/catvod/catvod_models.dart:65` `_lineDisplayNames` 存在；`:76` `lineDisplayNameOf`；详情页用 `label` | 代码 + 2067 真机 `夸父原 · 1 / 夸父智 · 1 / 嘟嘟无限 · 1` |
| 全量测试 | **879 passed / 16 failed** | 16 条与 `092cebb` 基线同源（下节列名） |
| analyze | **243 issues / 0 error** | `flutter analyze lib --no-pub` |
| APK | 2067 `18,828,904 B` / `SHA256 E6BB86EE…9AD5F38EEC` | 装机 2026-11-20 16:03:43，SM-W9025 / Android 15 |
| 台账合计 | 138 | `MAZHA_MASTER_CAPABILITY_LEDGER.md` §2 |

**16 条红测试（全部为基线同源，非本轮引入）**

1. `app shell renders with kernel-backed data`（app_smoke）
2. `三页用到的 key 在七种语言下都齐全且非空`（l10n_coverage）
3. `loading test/player_tracks_test.dart`（该测试文件加载失败）
4. `自动健康度跨重启恢复 3) 未满 24 h 重启：仍不放行`
5. `自动健康度跨重启恢复 6) 半开失败后重启：仍不健康，且 24 h 从失败时刻重算`
6. `冷启动后 coordinator 的实际准入 26) 冷启动指纹未知…`
7. `降级与恢复（端到端） 1) 连续 3 次 TIMEOUT → unhealthy`
8. `降级与恢复（端到端） 3) TIMEOUT 与 FAILED 交替累计 3 次`
9. `降级与恢复（端到端） 9) 未满 24 h 的成功不能解除隔离`
10. `降级与恢复（端到端） 12) 半开再次失败 → 继续保持不健康`
11. `降级：只有真实故障才计数 连续 3 次真实超时 → unhealthy`
12. `恢复：24 h 半开 + 逐级 未满 24 h 不放行半开`
13. `恢复：24 h 半开 + 逐级 未满 24 h 的一次成功不能解锁`
14. `恢复：24 h 半开 + 逐级 半开失败 → 重新隔离并重置 24 h 计时`
15. `vertical dock geometry at t=0.62`
16. `vertical lens rect press lift swells the blob past its resting box`

---

## 2. 十个问题的回答

### Q1 MAZHA 历史上到底做错了什么？

**六个结构性错误**（详见债务总账 A/B 两类）：

1. **把「模型/Provider/方案」当成「能力」**：二维码抽象、网盘 provider 识别、墓碑模型都先有代码后有链路；很长一段时间生产代码零引用（QR 在 D 阶段末才接线，墓碑清理 `purgeConfirmed` 至今只在 `data_hub_view` 一处调用）。
2. **修错误方向**：E-W1 把用户确认的正确线路名（`夸父原/夸父智/嘟嘟无限`）当「伪造别名」删除，界面退回站源原名；一天后由用户指出才纠正（D-001）。
3. **分派顺序按历史堆积写**：http 直链分支先于网盘判定，百度/UC 分享链接被当直链硬播（D-002）。
4. **同一概念两套字段**：`flag`/`label` 分裂导致详情页与播放页显示不同名字（D-003）。
5. **UI 承担业务**：`data_hub_view.dart` 直接调 4 个 store + SAF + WebDAV；`player_view.dart` 直接决定恢复策略（D-007、AR-07）。
6. **框架默认值没管**：riverpod 3 自动重试让授权失败重试 6+ 次、40 s 转圈（D-006）。

### Q2 哪些错误一直在被后续补丁掩盖？

| 被掩盖的真相 | 掩盖方式 | 揭穿证据 |
|---|---|---|
| 站点「兼容」 | 用 `init/home` PASS 代表兼容 | 探针 108 站：detail PASS 3、**player PASS 0** |
| 「能播放」 | 用 `PLAYER page create` 代表起播 | 阶段 C 全程无首帧 |
| 「Range 已支持」 | 用 `Range: bytes=0-1` 探针代表 CDN Range | 无真实 206/Content-Range 记录 |
| 「QR 已接线」 | 用 `startAuth ok` 代表授权闭环 | 无扫码确认后的凭据保存与原请求恢复 |
| 「网盘 ≥4 家」 | 用「识别 + 拒绝」代表 provider 实现 | 百度/UC 无授权无解析 |
| 「墓碑已传播」 | 用两份 prefs 快照代表双设备 | 无双设备真机 |

### Q3 哪些功能实际上从来没有真正完成？

- **网盘分享解析**（D-009）：夸克只接受 `quark://` 直供，真实 `pan.quark.cn/s/…` 无路径。
- **百度 / UC 网盘**（D-010）：只有识别与拒绝。
- **云盘流播放 / 本地重封装**（D-019）。
- **`proxy://` 反代**（D-012）：矩阵原判「已完整实现」，代码里没有分派。
- **字幕 / 解码 / HDR**（D-028）：只有 UI 三态「未接入」。
- **直播全域 11 条**：未起步。
- **真实首帧 / CDN / 择优 / 资源释放**（D-015）：BLOCKED。

### Q4 哪些旧实现应该删除？

| 目标 | 理由 | 决定 |
|---|---|---|
| `lib/dev/**`（14 文件，含 `player_proto` 原型播放器） | 原型进生产包 | REMOVE（R1-4） |
| `BackupKeys.deviceId`（`backup_service.dart:22`） | 死常量 | REMOVE（D-031） |
| `_looksLikeUnsupportedPan`（`catvod_repository.dart:1380`） | 与 `detectPanProvider` 重复 | REFACTOR 合并（AR-05） |
| `_lineAlias` 式「修显示名」思路 | 已被证明是错误方向 | 已移除（D-001） |

**不删**：`lib/dev` 里的折叠探针若仍用于真机调试，需先确认引用再迁出（不直接删）。

### Q5 哪些架构应该重构？

按 `MAZHA_ARCHITECTURE_REALIGNMENT.md` §5：

- **AR-01** 播放错误分类单一化（`PlaybackFailure`）。
- **AR-02** `PlaybackSession` 单一释放（否则 E5 永远无法证明）。
- **AR-07** `DataHubController`（UI 不再直调 store）。
- **AR-05** provider 判定合并 + `proxy://` 分派。

**不重构**：播放器 UI 体系、订阅隔离机制（`generation`）、收藏身份作用域（已验证有效）。

### Q6 哪些成果值得保留？

| 成果 | 证据 |
|---|---|
| 稳定订阅身份 `sub_<uuidv4>` + rebind/detach | 15 例真实 store 测试；`5df297a` 生产入口 |
| 收藏作用域身份 + 墓碑 | 真机 `scope=sub_mwn83zvk_1 result=added/removed`；`11087ae` |
| 设备身份 `dev-<uuid>` | 导出包 deviceId 非空（D 前为空） |
| SAF 导出/恢复（含凭据排除） | 真机 3581 B 包、`notJson`/`unsupportedVersion` 拒绝、`excluded` 五项 |
| WebDAV 基础同步 + probe 语义 | 真实 `PROPFIND/MKCOL/PUT` 日志 |
| 线路显示名三分模型（`flag`/`displayName`/`sourceName`/`quality`） | 30 例测试 + 2067 真机 |
| provider 识别与拒绝分派 | 真实 `CatVodRepository` 抛「百度网盘/UC网盘」 |
| Riverpod 重试关停 | `QUARK play begin` 6+ → 1，38 ms 落错误页 |
| 进度 clamp | 7 例测试 |
| M3 Expressive UI 与液态导航 | 设计体系文档 + 折叠适配 |

### Q7 与三家相比，MAZHA 当前真正差在哪里？

**差在一条链**：网盘分享 → stoken → 目录 → 定位 → 转存 → 媒体地址 → 请求头 → 首帧。

- 三家（FongMi / MarcoMovie / 映匣）都在自建这条链（RD-10/11/12/13）。
- MAZHA 依赖第三方 jar 直供 `quark://`，一旦换站点就断。
- 播放内核差距（RD-01/02/03）**不是当前第一差距**：没有起播基线时换内核无法验证收益。
- UI 不差：MAZHA 的 M3 Expressive + 液态导航是对标项目没有的资产。

### Q8 哪些问题会直接影响用户使用？

按用户可感知程度排序：

1. **详情页滚动后点不动**（D-013）—— 直接无法播放。
2. **网盘线路不能播**（D-009/D-010）—— 玩偶 15 条线路全部如此。
3. **收藏无反馈**（D-014）。
4. **授权失败要等 40 s**（D-006 已修，但其余 provider 仍继承默认重试）。
5. **搜索统计看不懂**（D-005）。
6. **字幕/解码/HDR 设置项点了没用**（D-028）。

### Q9 未来实施顺序为什么这样安排？

```
R0（阻断）：点击失灵 + 测试基线
   ↓  （不解决第一个，后面每一轮真机都卡在同一处）
R1（低风险）：收藏反馈 / 搜索统计 / 订阅身份时点 / dev 出包
   ↓  （独立提交，互不阻塞，先把「看得见的错」清掉）
R2（主干）：网盘媒体模型 → 错误分类 → 会话释放 → provider 合并 → Quark resolver
   ↓  （顺序由依赖决定：模型先于解析，分类先于恢复）
R3（数据层）：DataHubController；双端同步等第二台设备
```

理由：**依赖优先于价值**。Quark resolver 价值最高（3.55），但它需要媒体模型（AR-08）与账号（B-01）；点击失灵价值不高却是所有真机验收的前置（5 分依赖维度）。

### Q10 每个遗留问题如何验证真正解决？

| 类别 | 验证方式 | 反例（不算解决） |
|---|---|---|
| 点击/交互 | 真机滚动后单次点击 → 进播放页 | 未滚动时能点 |
| 播放 | 首帧时间戳 + 播放 30 s 截图 | 播放页打开 |
| 网盘 | 真实账号扫码 → 凭据落盘 → 原请求恢复 → 首帧 | 二维码出现 / 解析成功 |
| CDN/Range | 真实 206 + Content-Range + 播放器实际消费地址 | 代理返回 206 |
| 数据 | 真机操作 + 重启 + 回灌旧包不复活 | 单测通过 |
| 同步 | 两台设备冲突可见可恢复 | prefs 快照 |
| 资源释放 | 退出后 `dumpsys`/`netstat` 归零 | 代码里有 dispose |
| 设置项 | 真机切换后行为改变 | 设置项存在 |

---

## 3. 本轮结论与判定

| 维度 | 判定 | 依据 |
|---|---|---|
| 事实冻结 | **PASS** | HEAD/clean/17 提交/测试/analyze/APK 全部可复算 |
| E-W1 命名核对 | **PASS** | 代码 `_lineDisplayNames` + 2067 真机三名 |
| 历史债务清算 | **PARTIAL** | 32 条已登记；`docs/*.md` 中 552 处 PARTIAL/353 处 BLOCKED/79 处 NOT TESTED 的**逐条**归并仍未完成（词频非条目） |
| 能力台账 | **PASS** | 138 行，合计 138，旧统计未改 |
| 架构重整 | **PASS（文档层）** | 四系统 + 12 条决定；代码未动 |
| 对标差异 | **PARTIAL** | 版本可核实到 FongMi 5.8.8；更高版本 `未核实`（网络受限） |
| 整改路线 | **PASS（文档层）** | 16 项七维评分 + 批次 |
| 阻塞登记 | **PASS** | B-01…B-12 含恢复入口 |
| 代码修复 | **NOT STARTED** | 按 m77000 §13，未做大规模改动；R0 待批准 |

**项目整体判定：阶段 E 维持 `PARTIAL`；E1/E2/E4/E5 `BLOCKED`；E3 `PARTIAL`（仅网盘未登录类真机通过）；E6 `PARTIAL`（单设备部分通过，双设备 BLOCKED）。**

---

## 4. 下一步（等批准后执行）

1. **R0-1**：详情页命中诊断（最小改动 + 日志 + widget 测试），解决后可一次性打开 E1/E2/E4/E5 真机通道。
2. **R0-2**：16 条红测试显式化。
3. **R1 四项**：收藏反馈 / 搜索统计 / 订阅身份时点 / dev 出包。
4. 若用户提供**夸克账号**或**合法直连站源**，B-01/B-04 解锁，E1 可立即开跑。

> 停止点：本轮到此为止，等审阅。不进入 E-W2，不启动 R0 代码改动。
