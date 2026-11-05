# UI-2C-4-R2 · HALF_OPEN 分类复验与阶段交付核对报告

- 基线：`8f1e8f1`（`fix(ui-2c-4-r1): derive layout from real fold posture, not window width`）
- 设备：Samsung SM-W9025（W25 / Galaxy Z Fold6），Android 15 / API 35，density 2.625
- 本轮性质：**复验 + 交付核对**，不改内核 / 不改数据源 / 不改播放器
- 代码改动：**无**（工作区 clean，`git status --porcelain` 为空）
- 结论先行：HALF_OPEN 映射正确（PASS）；播放连续性本轮成立（PASS）；**原始 UI-2C-4 的 A/C/D 生产视觉迁移未完成**（不得用姿态分类报告替代）

---

## §0 本轮结论表

| 编号 | 事项 | 结论 | 依据 |
| --- | --- | --- | --- |
| R2-1 | HALF_OPEN 真机复验 | **PASS** | 原始 `state=HALF_OPENED` → `posture=HALF_OPEN` → `layoutSource=window-fallback`，未映射为 FLAT |
| R2-2 | 播放连续性 | **PASS** | 五步 `stageId/facadeId/controllerId/urlHash` 恒定，位置 2722374→2795871ms 单调推进 |
| R2-3 | 原始 UI-2C-4 · A/C/D 生产视觉迁移 | **未完成** | 生产播放器只在 `foldedLandscape`(B) 走 Cinema 布局，A/C/D 仍为旧控件；无剧集网格、无侧栏 |
| R2-4 | 铰链避让 | **BLOCKED** | 该机型 `FoldingFeature.bounds` 恒为 `[0,0,0,0]`，无有效铰链数据 |

---

## §1 HALF_OPEN 真机复验

### 1.1 原始 WindowManager 采样（JSONL seq=21，步骤 5）

```json
{"ts":1793846238809,"source":"WindowInfoTracker",
 "windowPx":{"w":2160,"h":1856},"maxPx":{"w":2160,"h":1856},
 "density":2.625,"orientation":"landscape","rotationDegrees":270,"foldCount":1,
 "foldingFeature":"HINGE_HORIZONTAL/HALF_OPENED/HORIZONTAL bounds=[0,0,0,0] sep=true occ=NONE",
 "features":[{"kind":"FoldingFeature","type":"HINGE_HORIZONTAL","state":"HALF_OPENED",
              "orientation":"HORIZONTAL","isSeparating":true,"occlusionType":"NONE",
              "bounds":{"left":0,"top":0,"right":0,"bottom":0}}]}
```

- `state = HALF_OPENED`
- `isSeparating = true`
- `bounds = [0,0,0,0]`（0×0，按约束 ⑧ 不参与避让）
- `orientation = HORIZONTAL`

### 1.2 映射链路（实测）

```
WindowManager state=HALF_OPENED
  → FoldProbeBridge.kt 顶层 posture = "halfOpen"
  → FoldSnapshot.posture → PlayerPhysicalPosture.halfOpen
  → PlayerWindowInfo.of(posture: halfOpen) ⇒ switch(posture) 命中 halfOpen 分支
  → layoutSource = LayoutSource.windowFallback（不按姿态给档位）
  → layout = 由窗口空间算：w=822.9dp ≥ 800 ⇒ D
```

播放器探针实参（JSONL seq=21 的 `playerAfter`）：

```json
{"stageId":639515664,"facadeId":1033063965,"controllerId":1057060943,"urlHash":"d28de6ca",
 "layout":"D","layoutSource":"window-fallback",
 "posture":"HALF_OPEN","postureSource":"window-manager",
 "windowTag":"w=822 h=707 orient=landscape src=fullscreen phys=822x707
              posture=HALF_OPEN(window-manager) layout=D(window-fallback) folds=unknown rail=360R
              hinge=no-usable-hinge",
 "windowDp":{"w":822.9,"h":707.0},"railWidth":360.0,"foldCount":0,
 "phase":"playing","isPlaying":true,"positionMs":2795871,"durationMs":5525160}
```

### 1.3 逐条回答 R2 提出的四个判定

| 判定项 | 结果 | 证据 |
| --- | --- | --- |
| WindowManager `HALF_OPENED` 是否映射为 `PlayerPhysicalPosture.HALF_OPEN` | 是 | `posture=HALF_OPEN`，`postureSource=window-manager` |
| HALF_OPEN 是否独立走 windowFallback | 是 | `layoutSource=window-fallback`，且 probe 主动记异常 `layout-from-window-fallback：姿态 HALF_OPEN，档位由窗口尺寸回退得出` |
| 是否错误套用普通 D 态分类 | 否 | 档位虽同为 D，但来源标记为 `window-fallback`，与步 2（`FLAT` → `posture` → D）在数据上可区分 |
| 布局是否由真实可用窗口空间计算 | 是 | `windowDp=822.9×707.0`，`railWidth=360.0`（rail 仅计算值，见 §5） |
| 人工姿态与系统姿态是否分开记录 | 是 | `manualPose=halfOpen/portrait`，`systemPose=halfOpen/landscape` |

### 1.4 新旧分类对照（同一步骤）

| 维度 | R1 采集（`fold_test_20261105T101609498448.jsonl`） | R2 采集（`fold_test_20261105T103720843088.jsonl`） |
| --- | --- | --- |
| 系统原始 state | `HALF_OPENED`，`sep=true` | `HALF_OPENED`，`sep=true`（一致） |
| systemPose 标签 | 被旧映射写成 `folded`，触发误报 `manual-system-mismatch` | `halfOpen/landscape`（已修正） |
| 内部 posture | `HALF_OPEN` | `HALF_OPEN` |
| 档位 | `D` | `D`（视觉结果相同） |
| **档位来源** | `posture`（当时 `flat|halfOpen → C/D`） | **`window-fallback`**（按约束 ⑤ 修正后） |
| 异常记录 | 无（被当成正常姿态档位） | `layout-from-window-fallback：姿态 HALF_OPEN，档位由窗口尺寸回退得出` |
| 结论 | 结果对、来源错 | 结果对、来源如实 |

> 说明：本轮"D"的外观与 R1 相同是**允许的**，但根据 R2 要求，其来源已由 `posture` 改为 `window-fallback`，并有独立异常行自证；不存在"HALF_OPEN 被当成 FLAT 再套 D"的路径。

---

## §2 五步全量数据（R2 真机）

消息源：`fold_test_20261105T103720843088.jsonl`（23 行，35,672 B）

| 步 | 人工确认 | 系统识别 | 期望 | 实测 | 档位来源 | 窗口 dp | 特征原始值 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 展开·竖屏 | unfolded/portrait | unfolded/portrait | C | **C** | posture（FLAT） | 707.0×822.9 | HINGE_VERTICAL / FLAT / bounds 0×0 / sep=false |
| 2 展开·横屏 | unfolded/landscape | unfolded/landscape | D | **D** | posture（FLAT） | 822.9×707.0 | HINGE_HORIZONTAL / FLAT / 0×0 |
| 3 折叠·竖屏 | folded/portrait | unknown（foldingFeature=unavailable） | A | **A** | window-fallback（UNKNOWN） | 368.8×905.1 | 无 FoldingFeature（foldCount=0） |
| 4 折叠·横屏 | folded/landscape | unknown（foldingFeature=unavailable） | B | **B** | window-fallback（UNKNOWN） | 905.1×368.8 | 无 FoldingFeature |
| 5 L 形半折叠 | halfOpen/portrait | halfOpen/landscape | C/D | **D** | **window-fallback（HALF_OPEN）** | 822.9×707.0 | HINGE_HORIZONTAL / **HALF_OPENED** / 0×0 / **sep=true** |

判定：
- 步 1/2：`PASS`（姿态与档位均由系统识别得出）
- 步 3/4：`CHECK`（折叠态系统不派发 FoldingFeature → 姿态记 `UNKNOWN`，档位按窗口回退，异常已如实记录，未伪造 folded）
- 步 5：`CHECK`（姿态识别正确、档位回退正确；人工/系统仅在**方向标签**上有差异）

### 2.1 步 5 的人工 / 系统方向标签差异（必须如实记录）

- `manualPose = halfOpen/portrait`（确认按钮的固定文案）
- `systemPose = halfOpen/landscape`（`orientation=landscape, rotation=270`）
- 两者**姿态一致**（均为 halfOpen），差异只在方向标签。原因是 L 形摆放时系统按旋转角判定为 landscape，而确认按钮文案写死 portrait。属于**标签文案缺陷**，不是姿态误判；本轮不改代码，登记为遗留项。

---

## §3 连续性（Controller 身份）

五步全量一致：

| 字段 | 值 |
| --- | --- |
| `stageId` | 639515664 |
| `facadeId` | 1033063965 |
| `controllerId` | 1057060943 |
| `urlHash` | d28de6ca |

- 窗口从 707×822.9 → 822.9×707 → 368.8×905.1 → 905.1×368.8 → 822.9×707 共 5 次变化，**无 stage 重建、无 facade 重建、无 controller 重建、URL 未重新请求**。
- 与约束 ⑦（窗口变化只触发布局更新，不重建 PlayerFacade/Controller/会话）一致。

## §4 播放推进（本轮不再 buffering）

| 步 | positionMs（before → after） | 增量 |
| --- | --- | --- |
| 1 | 2 722 374 → 2 724 375 | +2 001 ms |
| 2 | 2 740 478 → 2 742 482 | +2 004 ms |
| 3 | 2 757 479 → 2 759 476 | +1 997 ms |
| 4 | 2 769 477 → 2 771 469 | +1 992 ms |
| 5 | 2 793 873 → 2 795 871 | +1 998 ms |

- `phase=playing`、`isPlaying=true` 全程保持，2 秒观察窗内每次推进约 2 秒 ⇒ **真实播放**，非缓冲冻结。
- 本轮与 R1（全程 buffering、位置不动）相比条件改善，因此 R2-2 判 **PASS**；R1 的 PARTIAL 结论保留在其自身报告中，不追溯修改。
- 位置单调递增、无回退、无重置。

---

## §5 原始 UI-2C-4 · A/C/D 生产视觉迁移完成度

### 5.1 代码级事实

`M3CatVod/lib/ui/player/widgets/player_stage.dart`：

```dart
// :665
final bool cinematic = window.layout == PlayerLayoutState.foldedLandscape;
...
// :716-717
child: cinematic
    ? _cinematicStage(window)
    : Stack(... PlayerTopControls / PlayerBottomControls ...)
```

- Cinema（UI-1 定稿视觉）**只在 B 态（折叠横屏）生效**。
- A / C / D 三态仍走重构前的 `PlayerTopControls` + `PlayerBottomControls` + `PlayerVideoSurface` 组合。
- 生产播放器中**不存在**剧集网格组件、**不存在**侧栏渲染实现：`PlayerLandscapeLayout` 只服务 B 态通栏，`railWidth` 仅在 `PlayerWindowInfo` 中作为计算值存在（例如 D 态 `rail=360R` 仅出现在日志与探针里，界面无对应侧栏）。

### 5.2 截图证据

| 要求 | 文件 | 实测结果 |
| --- | --- | --- |
| A 态生产布局截图 | `UI2C3_10_A_legacy.png`（UI-2C-3 期，同一套 legacy 代码） | 旧顶栏「片名 · 集名 / 线路：线路2」+ 旧底栏，无 Cinema 元素 |
| C 态真实剧集网格截图 | **不存在**；`UI2C4R2_06_controls.png`（本轮 C 态实拍） | C 态无网格，仍是旧控件；选集只能打开底部 sheet |
| D 态自适应侧栏截图 | **不存在**；`UI2C4R2_08_half_open.png` / `UI2C3_13_D_legacy.png` | D 态无侧栏，`rail=360R` 只是计算值 |
| 四态真实交互验证 | B 态已做（UI-2C-3，7 PASS / 1 PARTIAL）；A/C/D **未做** | — |
| 窗口变化期间 Controller 连续性日志 | 本轮 §3 | 五态恒定 |
| 深浅主题验证 | UI-2B-2 已验证播放器面板/错误卡/选集随主题切换；A/C/D 的具体界面未在 R2 重新取证 | PARTIAL |

### 5.3 结论

**原始 UI-2C-4 的 A/C/D 生产视觉迁移（以及 C 态剧集网格、D 态自适应侧栏）未完成。**

- 已完成的是：B 态 Cinema×Expressive 迁移（UI-2C-3）、姿态识别与分类修正（UI-2C-4-R1）、折叠协同测试能力（UI-2C-4）。
- 本报告不替代视觉迁移报告；R1/R2 的姿态分类成果**不能**被解读为"四态已完成视觉迁移"。

---

## §6 铰链避让

- 五步中所有 `FoldingFeature.bounds` 均为 `[0,0,0,0]`（0×0）。
- 按约束 ⑧，0×0 不构成可用铰链，`hinge=no-usable-hinge`，不参与任何避让计算。
- 该机型没有一次给出有效铰链矩形 ⇒ **铰链避让未获得物理数据验证**，判 **BLOCKED**。
- 未使用人工确认替代铰链避让验证。

## §7 产物清单

| 类型 | 路径 / 值 |
| --- | --- |
| 原始 JSONL（设备） | `/sdcard/Android/data/com.m3catvod/files/fold_test/fold_test_20261105T103720843088.jsonl`（23 行 / 35,672 B） |
| 原始 JSONL（本机副本） | `D:\Programs\DeepSeek Harness\ANDMD3\r2_fold_test.jsonl` |
| 探针包 | `probe-release-arm64.apk` · 17,028,175 B · SHA-256 `C9849E73B0760736188EA80C926503E9A8BFC650E05AAEBDC514F029E91615C0` |
| 正式包（无 define） | `app-arm64-v8a-release.apk` · 16,960,855 B · SHA-256 `12E826A97A2B4E5A292E2A51199FCB2167E59ACC38D63C1FA63EA9F78085C608` |
| 代码改动 | 无（工作区 clean，HEAD `8f1e8f1`） |

截图（`D:\Programs\DeepSeek Harness\ANDMD3\`）：
`UI2C4R2_05_hud_step1.png`、`UI2C4R2_06_controls.png`（C 态控件）、`UI2C4R2_07_hud_ready.png`（HUD 就绪、播放中）、`UI2C4R2_08_half_open.png`（L 形半折叠实拍）。

## §8 未覆盖 / 限制

1. 步 5 人工确认文案固定为 `halfOpen/portrait`，与系统 `landscape` 标签不一致（遗留项，未改代码）。
2. 折叠态（步 3/4）系统不派发 FoldingFeature，`posture=UNKNOWN` 属**系统侧事实**，非软件推断缺失。
3. 铰链避让 BLOCKED（bounds 恒 0×0）。
4. A/C/D 三态的视觉迁移未做，本轮只提供现状证据。
5. 本轮未重新做 A/C/D 的深浅主题截图（沿用 UI-2B-2 结论，标 PARTIAL）。

## §9 回滚与后续

- 本轮无代码改动，无需回滚；基线保持 `8f1e8f1`。
- 后续（未获授权，不启动）：
  1. 修步 5 人工确认文案的方向标签；
  2. A/C/D 视觉迁移（含 C 态剧集网格、D 态自适应侧栏）；
  3. 铰链避让在能提供有效 bounds 的设备上补验。
- 严格遵守 m22409 十条长期约束，不进入 UI-2C-5。
