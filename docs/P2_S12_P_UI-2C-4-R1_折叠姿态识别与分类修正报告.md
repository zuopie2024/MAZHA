# UI-2C-4-R1 · 折叠姿态识别与分类专项审计 / 修正报告

- 基线提交：`807d435`（UI-2C-4 交付）
- 本轮性质：只读审计 + 物理姿态分类逻辑修正 + 真机五步复测；不进入 UI-2C-5
- 设备：Samsung W25 / Galaxy Z Fold6（SM-W9025），Android 15 / API 35，内屏 1856×2160 @2.625，外屏 968×2376
- 全仓校验：`flutter analyze lib/ui/player lib/dev/fold_probe` → **No issues found**

---

## §0 判定表

| 编号 | 审计/验证项 | 结论 | 依据 |
| --- | --- | --- | --- |
| A1 | 是否用窗口宽度阈值判定物理折叠状态 | **缺陷（已修）** | `player_window.dart` 原 `of()` 只按 `width>=1000 / ratio>=2.0` 分档，无姿态输入 |
| A2 | 展开竖屏与折叠竖屏是否混为一类 | **缺陷（已修）** | 修正前真机展开竖屏（707dp）被判 A，与折叠外屏（369dp）同类 |
| A3 | 布局尺寸与物理姿态是否耦合 | **缺陷（已修）** | 现在 `posture` 决定 A/B/C/D，`layoutSource` 如实标注 `posture` / `window-fallback` |
| A4 | `bounds=0×0` 是否被当成有效铰链 | **缺陷（已修）** | 原逻辑把退化 bounds 当特征；现在 `0×0` → 无可用铰链（`hinge=no-usable-hinge`），不进避让 |
| A5 | 系统无法识别姿态时是否保留 unknown | **PASS** | 折叠外屏无特征 → `posture=UNKNOWN(none)` + `layout=…(window-fallback)`，未伪造 |
| A6 | 是否存在三星 W25 / Fold6 的 WindowManager 兼容问题 | **未发现兼容缺陷** | 展平态系统**确实派发** `FoldingFeature`（FLAT，bounds 0×0）；`type` 字段改为按 `orientation` 标注、退化 bounds 记 UNKNOWN |
| A7 | `HINGE_VERTICAL/HORIZONTAL` 方向映射是否正确 | **PASS** | 轴向取自 `FoldingFeature.orientation`，不再从 bounds 宽高比推断；实测展平竖屏=VERTICAL、横屏=HORIZONTAL |
| B1 | 真机五步（C→D→A→B→HALF_OPEN） | **4 PASS / 1 PARTIAL** | 见 §4；步 5 为 PARTIAL（工具标签缺陷已修，原始字段为准） |
| B2 | 展开竖屏是否为 C | **PASS（本轮核心修复）** | `PLAYER posture FLAT src=window-manager` → `layout=C(posture)`，真机日志 + HUD 截图 |
| B3 | 播放连续性（stage/facade/controller/url） | **PASS** | 五步 `stageId/facadeId/controllerId/urlHash` 完全一致 |
| B4 | 播放位置连续推进 | **PARTIAL** | 位置恒为 8,539ms、相位 `buffering`：无重置、无重新请求，但本轮源侧缓冲未推进，不能宣称"连续推进" |
| B5 | 铰链避让 | **PARTIAL** | 四步/半开采集到的 `bounds` 全为 `0×0`，系统未给可用铰链区域 → 无从物理验证避让 |
| B6 | Release 正式包隔离 | **PASS** | 正式包测试串 0 命中；带 define 的探针包全命中（§7） |
| B7 | Release 正式包姿态链路可用 | **PASS** | 正式包真机日志同样出现 `PLAYER posture FLAT` + `layout=C(posture)` |

BLOCKED：**物理铰链避让的贴边验证**——该机型展平/半开时 `bounds` 恒为 `0×0`，没有可用铰链矩形可供布局避让，属设备侧限制，不做推断。

---

## §1 根因分析

三条互相独立的缺陷叠在一起，才导致"真机展开竖屏被判成 A"：

1. **分类只看窗口宽度**
   `lib/ui/player/player_window.dart` 的 `PlayerWindowInfo.of()` 原实现：
   ```dart
   if (!landscape) {
     layout = size.width >= 1000 ? unfoldedPortrait : foldedPortrait;   // C : A
   } else {
     layout = ratio >= 2.0 ? foldedLandscape : unfoldedLandscape;       // B : D
   }
   ```
   Fold6 内屏宽只有 707dp，永远进不了 `>=1000`，于是展开竖屏被判 `A`。这个阈值来自 UI-1 的窗口规则，本身不是错误，**错在把它当成物理姿态的唯一来源**。

2. **姿态信息在 Flutter 侧被丢掉**
   姿态原本取自 `MediaQuery.displayFeatures`。展平时系统给的是 `FoldingFeature(bounds = 0×0)`，Flutter 会丢弃 0×0 的 DisplayFeature → `folds=unknown`，于是"明明展开了却拿不到姿态"。

3. **退化铰链被当成有效铰链**
   `bounds=0×0` 当时仍被当作"存在折叠特征"，参与 `foldCount` 与侧栏/避让判定。

---

## §2 修正前后分类逻辑

### 2.1 新增的三层模型（长期约束 m22409 原则 4/5/6）

```dart
enum PlayerPhysicalPosture { folded, flat, halfOpen, unknown }  // FOLDED / FLAT / HALF_OPEN / UNKNOWN
enum PostureSource { windowManager, none }
enum LayoutSource { posture, windowFallback }
enum HingeAxis { vertical, horizontal, none }
```

### 2.2 分类规则（修正后）

| 物理姿态 | 布局档位 | `layoutSource` |
| --- | --- | --- |
| `FLAT` | 竖屏 → **C**，横屏 → **D** | `posture` |
| `FOLDED` | 竖屏 → **A**，横屏 → **B** | `posture` |
| `HALF_OPEN` | 按实际窗口空间安全回退（不强行映射成四态） | `windowFallback` |
| `UNKNOWN` | 按实际窗口空间安全回退 | `windowFallback` |

回退规则保持 UI-1 原口径不变：竖屏 `width>=1000 → C 否则 A`；横屏 `ratio>=2.0 → B 否则 D`。

### 2.3 姿态来源

- Android：`FoldProbeBridge`（`WindowInfoTracker.windowLayoutInfo`）持续推送 `WindowLayoutInfo`；
  顶层 `posture` 由 `FoldingFeature.state`（FLAT / FOLDED / HALF_OPENED）推出，**不看窗口宽高**。
- Dart：`FoldSnapshot.posture` → `PlayerStage._applyPosture()` → `PlayerWindowInfo.of(posture: …)`。
- 平台通道不可用时 `posture=UNKNOWN(postureSource=none)`，分类落到 `windowFallback`，不猜测。

### 2.4 铰链

- 只接受**非退化** bounds（`width>0 && height>0`）；`0×0` 一律 `hinge=no-usable-hinge`。
- 横向铰链（`HORIZONTAL`）本轮不参与避让，记 `hingeNote='hinge-horizontal:unsupported-avoidance'`。

---

## §3 WindowManager 原始采集

### 3.1 展平态（内屏，物理展开竖屏）

```
PLAYER window w=707 h=822 orient=portrait src=fullscreen phys=707x822
               posture=FLAT(window-manager) layout=C(posture) folds=unknown rail=0 hinge=no-usable-hinge
```

系统原始字段（JSONL `sysAfter`）：

```json
{"ts":1793844683168,"source":"WindowInfoTracker","windowPx":{"w":1856,"h":2160},
 "density":2.625,"orientation":"portrait","rotationDegrees":0,"foldCount":1,
 "foldingFeature":"HINGE_VERTICAL/FLAT/VERTICAL bounds=[0,0,0,0] sep=false occ=NONE",
 "features":[{"kind":"FoldingFeature","type":"HINGE_VERTICAL","state":"FLAT",
              "orientation":"VERTICAL","isSeparating":false,"occlusionType":"NONE",
              "bounds":{"left":0,"top":0,"right":0,"bottom":0}}]}
```

### 3.2 半开（L 形）态

```json
{"state":"HALF_OPENED","orientation":"HORIZONTAL","isSeparating":true,
 "bounds":{"left":0,"top":0,"right":0,"bottom":0}}
```

→ 生产侧 `posture=HALF_OPEN(window-manager)`；`bounds=0×0` 不构成铰链，`hinge=no-usable-hinge`。

### 3.3 折叠（外屏）态

```
foldCount=0，foldingFeature=unavailable，posture=UNKNOWN
PLAYER window w=369 h=905 orient=portrait … layout=A(window-fallback)
```

### 3.4 流式事件（JSONL `stream-window`，10 条）

```
10:11:13  968×2376  feat=0      (折叠→外屏)
10:11:14  968×2376  feat=1      (开始展开)
10:11:14  1856×2160 feat=1      (完全展开)
10:11:26  2160×1856 feat=1      (转横屏)
10:11:41  1856×2160 feat=1      (回竖屏)
10:11:42  1856×2160 feat=0      (折叠)
10:12:14  2376×968  feat=1      (折叠横屏后展开)
10:12:14  2160×1856 feat=1
```

---

## §4 五步真机结果（JSONL：`fold_test_20261105T101609498448.jsonl`）

| 步 | 人工确认 | 系统识别 | 期望 | 实测布局 | 分类依据 | 窗口(dp) | 特征 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 展开竖屏 | unfolded/portrait | unfolded/portrait | C | **C** | `posture` / FLAT | 707×823 | HINGE_VERTICAL · FLAT · bounds 0×0 · sep=false |
| 2 展开横屏 | unfolded/landscape | unfolded/landscape | D | **D** | `posture` / FLAT | 823×707 | HINGE_HORIZONTAL · FLAT · bounds 0×0 |
| 3 折叠竖屏 | folded/portrait | `unknown(foldingFeature=unavailable)` | A | **A** | `window-fallback` / UNKNOWN | 369×905 | 无特征（foldCount=0） |
| 4 折叠横屏 | folded/landscape | `unknown(foldingFeature=unavailable)` | B | **B** | `window-fallback` / UNKNOWN | 905×369 | 无特征 |
| 5 半折叠 L 形 | halfOpen/portrait | 原始 `HALF_OPENED`（记录标签受旧映射影响，见下） | C/D | **D** | `posture`（当时规则） | 823×707 | HINGE_HORIZONTAL · **HALF_OPENED** · sep=**true** |

判定：

- 步 1 **PASS**——本轮核心问题已修复：展开竖屏由 `FLAT` 推出 C，不再靠宽度阈值。
- 步 2 **PASS**——展开横屏 D。
- 步 3 / 4 **PASS**——外屏无折叠特征，系统如实记 `unavailable`，布局走窗口回退并标 `window-fallback`，人工折叠态**没有**被写成系统识别结果。
- 步 5 **PARTIAL**——系统姿态本身识别正确（`HALF_OPENED` + `separating=true` + 生产 `posture=HALF_OPEN`）；但记录里的 `systemPose` 标签由旧映射函数生成（把 `HALF_OPENED` 写成 `folded`，于是与人工确认误报 `manual-system-mismatch`）。该映射已修为直接复用 `FoldSnapshot.posture`，**本轮未重跑**，故以原始字段为准、标签记 PARTIAL。
- 按 m22409 原则 5，`HALF_OPEN` 不再归入四态的物理判定：该改动把步 5 的 `layoutSource` 变为 `window-fallback`（档位仍按窗口空间算出 D），这是**改动后行为**，与上表记录的构建 `1041D3D8` 不同，特此标明。

---

## §5 铰链 bounds 与避让

| 姿态 | 采集到的 bounds | 是否进避让 |
| --- | --- | --- |
| 展开竖屏 | `[0,0,0,0]` 0×0 | 否（`no-usable-hinge`） |
| 展开横屏 | `[0,0,0,0]` 0×0 | 否 |
| 半折叠 | `[0,0,0,0]` 0×0（`separating=true`） | 否 |
| 折叠外屏 | 无特征 | 否 |

结论：该机型在展平/半开时系统给的都是 0×0，**没有可用铰链矩形**，因此"铰链避让是否贴边"无法获得物理数据验证 → 记 **PARTIAL**，并以 `hinge=no-usable-hinge` 保证 0×0 绝不参与避让计算。

---

## §6 连续性

| 项 | 五步取值 | 结论 |
| --- | --- | --- |
| `stageId` | 761350663（五步恒定） | 未重建舞台 |
| `facadeId` | 812599213 | 未重建 PlayerFacade |
| `controllerId` | 136805191 | 未重建 VideoPlayerController |
| `urlHash` | `c80723fa` | 未重新请求播放地址 |
| `flag / episodeId` | `own` / `quarkown://…` | 线路与集不变 |
| `speed / volume` | 1.0 / 1.0 | 不变 |
| `positionMs` | 8539 → 8539（恒定） | 无重置、无回跳；**本轮源侧缓冲未推进**，无法证明"持续推进"（PARTIAL） |
| `phase` | `buffering`（五步一致） | 同上 |

---

## §7 Release 正式包与探针包隔离

| 包 | 字节 | SHA-256 |
| --- | --- | --- |
| 正式包（无 define） | 16,960,855 | `12E826A97A2B4E5A292E2A51199FCB2167E59ACC38D63C1FA63EA9F78085C608` |
| 探针包（`--dart-define=M3_FOLD_PROBE=true`） | 17,028,175 | `C9849E73B0760736188EA80C926503E9A8BFC650E05AAEBDC514F029E91615C0` |

字符串扇扫（`.so` / `.dex` / `.bin`，UTF-8 与 UTF-16LE 双编码）：

| 特征串 | 正式包 | 探针包 |
| --- | --- | --- |
| 折叠屏人工协同测试 | 0 | 1 |
| 已展开·竖屏 | 0 | 1 |
| 已折叠·横屏 | 0 | 1 |
| `fold_test_` | 0 | 1 |
| `fold_test_session` | 0 | 1 |
| `PlayerProbeSnapshot` | 0 | 1 |
| `FOLDPROBE` | 1 | 1 |

说明：正式包里唯一的 `FOLDPROBE` 来自 `fold_probe_bridge.dart` 的日志标签——**姿态观测通道本身属于生产代码**（本轮修的就是生产分类），测试页 / 测试会话 / 探针快照全部为 0。

正式包真机验证（同一台设备，装正式包后）：

```
PLAYER window w=707 h=822 orient=portrait … posture=UNKNOWN(none)@no-folding-feature:window-fallback layout=A(window-fallback)
PLAYER posture FLAT src=window-manager features=1 hinge=-
PLAYER window w=707 h=822 orient=portrait … posture=FLAT(window-manager) layout=C(posture)
```

并且正式包播放页右缘**没有**「折叠」测试入口。

---

## §8 改动清单

```
 M android/app/src/main/kotlin/com/m3catvod/FoldProbeBridge.kt   30 ++-
 M lib/dev/fold_probe/fold_probe_hub.dart                        16 +-
 M lib/dev/fold_probe/fold_probe_models.dart                     43 +++
 M lib/dev/fold_probe/fold_test_page.dart                        13 +-
 M lib/dev/fold_probe/fold_test_session.dart                     42 ++-
 M lib/ui/player/player_view.dart                                 2 +
 M lib/ui/player/player_window.dart                             287 ++++++++++++-----
 M lib/ui/player/widgets/player_stage.dart                       96 ++++++-
 8 files changed, 447 insertions(+), 82 deletions(-)
```

要点：

1. `player_window.dart`：三层模型 + `switch(posture)` 分类 + 退化铰链剔除 + `tag` 输出 `posture=…(src) layout=X(source)`。
2. `FoldProbeBridge.kt`：顶层 `posture`；`type` 不再从退化 bounds 反推；`boundsEmpty` 字段。
3. `fold_probe_models.dart`：`FoldSnapshot.posture` / `hingeFeature` / `separatingFeature`。
4. `player_stage.dart`：`_watchPosture()` 订阅 + `_applyPosture()` 映射（px→dp）+ 日志 `PLAYER posture …` + dispose 取消订阅。
5. `fold_probe_hub.dart` / `fold_test_page.dart` / `fold_test_session.dart`：探针快照新增 `posture/postureSource/layoutSource`；HUD 显示「物理姿态」「分类依据」；第 5 步 HALF_OPEN；`_systemPose` 复用 `FoldSnapshot.posture`。

完整 Diff：`docs/P2_S12_P_UI-2C-4-R1_代码Diff.patch`

---

## §9 截图索引（`D:\Programs\DeepSeek Harness\ANDMD3\`）

| 文件 | 内容 |
| --- | --- |
| `UI2C4R1_01_home.png` | 修复后首次启动（内屏展开） |
| `UI2C4R1_02_C_posture.png` | HUD：物理姿态 FLAT + 布局档位 C + 分类依据 posture |
| `UI2C4R1_03_hud5.png` | 五步 HUD（进度 0/5） |
| `UI2C4R1_04_player.png` | 外屏横屏播放（posture UNKNOWN → 窗口回退） |
| `UI2C4R1_05_hud.png` | 外屏 HUD（系统检测区） |
| `UI2C4R1_06_plain_home.png` | 正式包首页（无测试入口） |
| `UI2C4R1_07_plain_player.png` | 正式包播放页（右缘无「折叠」入口） |

JSONL 原始记录：`D:\Programs\DeepSeek Harness\ANDMD3\fold_jsonl\fold_test\`（本轮 5 步文件 `fold_test_20261105T101609498448.jsonl`，28 行）。

---

## §10 未覆盖 / 限制

1. 步 5 的 `systemPose` 标签由旧映射生成（已修未重跑）→ PARTIAL，以原始 `state=HALF_OPENED` 为准。
2. `HALF_OPEN` 归类改为窗口回退后的实机记录未重跑 → 需下一轮或用户再摆一次 L 形复测。
3. `HORIZONTAL` 铰链的避让未实现（`hinge-horizontal:unsupported-avoidance`），因为该机型未给出非零 bounds。
4. 播放位置在五步期间未推进（源侧缓冲），连续性只证明了"未重置/未重新请求"。
5. 侧栏/信息面板在真实铰链下的贴边表现仍缺物理数据。

---

## §11 回滚

```bash
git revert <本轮提交>
```

代码与文档同属一个提交；回滚后播放器回到 `807d435` 的"窗口阈值分类"行为（展开竖屏会重新被判 A）。
