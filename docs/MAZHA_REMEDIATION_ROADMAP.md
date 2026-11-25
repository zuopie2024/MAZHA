# MAZHA 整改路线（REMEDIATION ROADMAP）

> 任务 m77000 交付物 ⑤。排序不按「好做」排，按七维评分：**用户影响（UI）、链路关键度（CK）、错误传播（EP）、安全与数据风险（DR）、依赖前置（DEP，越少越高分）、修复成本（COST，越低越高分）、真机可验性（DV）**。每维 1–5 分，加权后取整。
>
> 权重：UI 0.25 / CK 0.20 / EP 0.15 / DR 0.15 / DEP 0.10 / COST 0.10 / DV 0.05。
> 基线：`HEAD = 258bf00`，879/16 测试，243/0 analyze。

## 0. 排序总表

| 序 | 编号 | 事项 | UI | CK | EP | DR | DEP | COST | DV | 加权 | 批次 | 对应债务 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | R0-1 | 详情页滚动后点击失灵 | 5 | 5 | 4 | 1 | 5 | 3 | 5 | **4.35** | R0 | D-013 / B-06 |
| 2 | R0-2 | 16 条红测试显式化（skip+issue 或修绿） | 2 | 5 | 3 | 1 | 4 | 4 | 4 | **3.15** | R0 | D-030 |
| 3 | R1-1 | 收藏成功/失败的用户可见反馈 | 4 | 2 | 1 | 1 | 5 | 5 | 5 | **3.45** | R1 | D-014 |
| 4 | R1-2 | 聚合搜索统计口径统一 | 3 | 3 | 2 | 1 | 5 | 4 | 4 | **3.15** | R1 | D-005 |
| 5 | R1-3 | 订阅身份生成时点（添加即 ensure） | 2 | 3 | 3 | 3 | 4 | 4 | 4 | **3.10** | R1 | D-021/AR-06 |
| 6 | R1-4 | `lib/dev/**` 原型出包 | 1 | 2 | 1 | 2 | 5 | 4 | 2 | **2.25** | R1 | D-004 |
| 7 | R2-1 | 播放错误分类单一化（PlaybackFailure） | 4 | 5 | 5 | 2 | 3 | 2 | 3 | **3.90** | R2 | D-007 |
| 8 | R2-2 | PlaybackSession + 单一释放 | 3 | 4 | 4 | 3 | 2 | 2 | 4 | **3.10** | R2 | D-008 |
| 9 | R2-3 | provider 判定合并（含 `proxy://`） | 3 | 4 | 3 | 1 | 4 | 3 | 3 | **3.05** | R2 | D-012 / AR-05 |
| 10 | R2-4 | 网盘媒体模型（headers/expiry/Range） | 4 | 5 | 4 | 2 | 2 | 3 | 4 | **3.60** | R2 | D-011 / AR-08 |
| 11 | R2-5 | Quark share resolver（自建协议） | 5 | 5 | 4 | 3 | 1 | 1 | 2 | **3.55** | R2 | D-009 |
| 12 | R2-6 | 百度/UC provider | 4 | 4 | 3 | 4 | 1 | 1 | 1 | **2.95** | — | D-010（DEFER） |
| 13 | R3-1 | DataHubController（UI 不再直调 store） | 2 | 3 | 3 | 4 | 3 | 2 | 3 | **2.80** | R3 | AR-07 |
| 14 | R3-2 | 跨设备同步/墓碑真实验收 | 3 | 4 | 4 | 5 | 1 | 2 | 1 | **3.00** | — | D-016/D-017（BLOCKED） |
| 15 | R3-3 | 直播整体（2.7 域 11 条） | 3 | 3 | 2 | 1 | 2 | 1 | 2 | **2.20** | — | 未起步 |
| 16 | R3-4 | 播放内核升级（多内核/自定义 Renderer） | 2 | 3 | 2 | 1 | 1 | 1 | 1 | **1.75** | — | RD-01/02（拒绝/暂缓） |

> 说明：`R2-5`（Quark resolver）分数很高（3.55）但**依赖 B-01 账号**；`R2-6`、`R3-2` 分数被依赖项拖低，本质是 BLOCKED，不是「不重要」。

---

## 1. 批次定义

### R0 · 阻断性（先做，必须真机可验）

**R0-1 详情页点击失灵**

- 目标：滚动后单次点击线路/选集必命中。
- 现状证据：2064「四渡」、2067「小鞋子」两次复现；同页未滚动可选中。
- 做法（最小）：在 `lib/ui/detail/unified_detail_view.dart` 的线路芯片与选集网格外层加 `Listener(onPointerDown:)` 打点日志（`DETAIL hit flag=… local=…`），真机复现一次定位是「没进命中测试」还是「命中但回调没触发」；再决定是补 `behavior`/`padding` 还是修正 `Sliver` 结构。
- 测试：`test/detail_line_hit_test.dart`（widget 级：滚动后 tap 芯片 → 回调被调用）。
- 通过标准：真机滚动 2 屏后点击 3 次全部进入播放页。
- 失败标准：仍无 `PLAYER page create` 日志 → 回滚并升级为渲染层问题。
- 回滚：单文件改动，`git revert` 该提交。

**R0-2 红测试显式化**

- 目标：全量测试输出可判读。
- 做法：把 16 条与 `092cebb` 同源的失败改成 `test(..., skip: 'baseline-red: <原因> #D-030')`，或修绿（若根因明确）。
- 通过标准：`flutter test` 全绿，或输出 0 failed + 16 skipped（带原因）。
- 注意：**不得**为了让数字好看而删除断言。

### R1 · 低风险清理（独立提交，互不依赖）

| 项 | 做法 | 通过标准 |
|---|---|---|
| R1-1 收藏反馈 | 详情页外层补 `ScaffoldMessenger` 或用页面级 toast；保留 `maybeOf` 降级日志 | 真机点击出现「已收藏 / 已取消收藏」 |
| R1-2 搜索统计 | `aggregate_search_coordinator.dart:144-158` 统一分母 = 参与源；未参与单列 | 单测：各项之和 = 参与源数 |
| R1-3 订阅身份时点 | `SubscriptionNotifier.add` 里 `ensure(url)`；`rememberSiteKeys` 只做并集 | 单测：添加即 `candidatesForSiteKey` 非空 |
| R1-4 dev 出包 | `lib/dev/**` 迁到 `tool/` 或加 `--dart-define=DEV_PAGES=true` 门禁 | `flutter build apk` 后 `lib/dev` 不在依赖闭包 |

### R2 · 播放/网盘主干（需设计，逐项评审）

1. **R2-4 网盘媒体模型**先行：新增 `PanMediaRef{url, headers, expiresAt, sizeBytes, contentType}` 并让 `PlayerContent` 能承载（不改变现有 `PlayerContent` 语义，只加字段）。
2. **R2-1 错误分类**：`PlaybackFailure{kind: auth/shareExpired/rateLimited/network/decode/source, retryable, action}`，替换 `_onPlaybackError` 的多分支。
3. **R2-2 PlaybackSession**：`session.dispose()` 一次性释放 facade/timer/pending/handles；E5 用 `dumpsys` 证明。
4. **R2-3 provider 合并**：`detectPanProvider` 吸收 `_looksLikeUnsupportedPan`，并补 `proxy://` 分派。
5. **R2-5 Quark resolver**：`PanResolveJob{shareId, passcode}` → stoken → 目录 → **仅转存选中文件** → 轮询 → 新 fid → `PanMediaRef`；全程可取消；失败分类（撤回 vs 503）。

### R3 · 数据层收敛

- `DataHubController` 承接收藏迁移/备份/SAF/WebDAV/墓碑；`DataHubView` 只发意图。
- 双端同步验收等第二台设备（B-03）。

---

## 2. 明确「不做」（本轮）

| 项 | 原因 |
|---|---|
| 换播放内核 / 自定义 RenderersFactory | 无起播基线，收益不可验证（RD-01/02） |
| 百度/UC/阿里 provider 伪实现 | 缺官方方案，禁止冒充（B-02） |
| 直播整体（2.7-*） | 与当前主线无关，且无源 |
| 大规模重构 `player_view.dart` / `catvod_repository.dart` | 审计未完成前禁止（m77000 §13） |
| UI 体系更换 | 违反 M3 Expressive 约束 |

---

## 3. 每个任务的验收模板（后续批次必须照此提交）

```
任务 ID / 债务 ID：
业务目标：
现有实现（文件:行）：
错误证据（日志/截图/测试）：
依赖：
代码范围（唯一文件集）：
新增测试（名称 + 断言点）：
真机步骤（读界面→单次操作→等待→重读）：
通过标准：
失败标准：
回滚策略：
提交号 / 全量测试 / analyze / APK 三项数值：
```

---

## 4. 与阶段 E 的关系

- E1–E5 在 R0-1 + (B-01 或 B-04) 解决前保持 `BLOCKED`。
- E6 的单设备部分（收藏/备份/SAF/墓碑/进度 clamp）可在 R0-1 之后继续；双设备部分等 B-03。
- **阶段 E 的终包三轮真机验收**必须在 R0/R1 落地后进行，否则每一轮都会卡在同一个点击缺陷上。
