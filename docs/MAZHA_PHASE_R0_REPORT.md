# MAZHA R0 报告（阻塞清除：详情页点不动 / 16 条基线 / 对标版本）

> 依据 m77119 R0 任务书；基线 `f1aebcd`（全局纠偏第一轮）。
> 本轮**只做三件事**：R0-1 详情页点击失效、R0-2 历史失败基线显式化、R0-3 对标版本校准。未做大规模重构、未进 R1/E-W2。

## 0. 判定总表

| 项 | 判定 | 依据 |
|---|---|---|
| R0-1 详情页点击修复 | **PARTIAL** | 根因取证完整、修复在真机生效（原生窗口被清掉、输入恢复），但**恢复方式是 Activity 重建＝退回首页**；且只覆盖「第三方原生窗口」这一类原因，未在玩偶详情页（无原生窗口）复测 |
| R0-1 真机操作 | **PASS（限定范围）** | SM-W9025 上复现 → 修复 → 复测：`count=1 → 2 → recreate=1 → 1`，uiautomator 中 `EditText` 消失，点击 dock 能打开「我的」 |
| R0-2 16 条基线隔离 | **PASS** | `docs/MAZHA_TEST_BASELINE.md` 固定 16 条（B1–B16），结果拆分规则与「禁用手段」写死 |
| R0-3 对标版本校准 | **PASS** | `docs/MAZHA_REFERENCE_DELTA_2026-11-25.md` 增 §0.1 平台分列 + FongMi 5.8.7/5.8.8 分级 + MarcoMovie 四平台 + 映匣 Apple-only |
| 全量测试 | **885 passed / 16 failed** | 16 条与 `092cebb` 同源（= 基线 B1–B16），本轮比修复前 879 多 6 条新通过 |
| 静态分析 | **243 issues / 0 error** | 与基线同数，无新增 error |
| 工作区 | clean（本轮 5 个提交后） | 见 §5 |

## 1. R0-1：详情页点击失效

### 1.1 先证伪：Flutter 层没有遮挡（不是命中区问题）

- 新增 `test/detail_scroll_tap_test.dart`：真实 `UnifiedDetailView` + 真实 `_SourcePanel/_LineChip/_EpisodeChip`，只 override `detailProvider` / `tmdbInfoProvider` / `tmdbApiKeyProvider`；**6 个用例全过**：未滚动、滚动后、滚动停止立即点、快速连滚后、重进页面、超长简介后。
- 命中链实测（`debugPrint('HIT_PATH afterScroll=…')`，滚动后点击）：
  `TextSpan → RenderParagraph → RenderPadding → RenderPointerListener → … → _RenderInkFeatures → RenderPhysicalShape → RenderWrap → RenderFlex×3 → RenderPadding → RenderRepaintBoundary → RenderIndexedSemantics → RenderSliverList → RenderSliverPadding → RenderViewport → RenderIgnorePointer → … → RenderAbsorbPointer → … → _ReusableRenderView`
  → 页面结构与命中测试正常；`grep` 也确认该文件**没有** `AbsorbPointer/IgnorePointer/Overlay/NestedScrollView/RefreshIndicator` 之类的自定义拦截层（只有 `CustomScrollView:86`、`SliverList.list:119`）。
- 同时排除了「坐标换算错」：`wm size` = 1856×2160、`wm density` = 420、`dumpsys display` 内置屏 `real 1856 x 2160` → **screencap 像素 == 输入像素**，1856/1191=1.558 的换算是对的。

### 1.2 真根因：第三方站点往宿主进程里塞「原生窗口」

- 触发站点：「易搜｜四盘」。打开详情后出现原生弹窗「请输入Token / 确定 / QRCode / 取消」。
- `uiautomator dump`（`docs/evidence/source_p7_phase_r0/r0_1_uiautomator_with_dialog.xml`）里是**原生控件**：`android.widget.EditText` ×1、`android.widget.Button` ×3、`android.widget.TextView` ×1 —— 不是 Flutter 画的。
- `dumpsys window windows` 同时存在两个 `com.m3catvod/com.m3catvod.MainActivity` 窗口；第二个 `ty=BASE_APPLICATION fmt=TRANSLUCENT`。
- 10 s 后 Flutter 侧收到 `PlatformException(catvod, 源站 10 秒没有响应（站点可能已宕机或换域名）)`，但**窗口不关**，于是：页面看起来正常 → 所有点击被那个窗口吃掉 → 「点不动」。
- 代码侧核对：MAZHA 自己的 Kotlin **没有任何弹窗代码**（`git grep AlertDialog` 只命中 vendored `spider/Market.java` 与我的注释）；`Runtime.dialog(...)` 已被桩成返回空串；`Host.NONE.dialog(...)` 返回 failedFuture。即**弹窗是站点 jar/JS 自己用宿主 Context 建的**，宿主没有统一的拦截点。

### 1.3 修复：原生窗口探测 + 自动恢复（`AppWindowGuard`）

新增 `android/app/src/main/kotlin/com/m3catvod/AppWindowGuard.kt`，在 `MainActivity.configureFlutterEngine` 里 `AppWindowGuard.start()`：

- 每 1200 ms 读一次 `android.view.WindowManagerGlobal.mViews`；
- 正常状态 **count=1**（`DecorView ty=1`）；
- 连续 3 次 `count>=2` 判为「有第三方窗口盖上来」→ 对当前 Activity 执行一次 `recreate()`（30 s 冷却，不循环）；
- 日志：`APP WINDOW GUARD count=… |#0 … |#1 …`、`APP WINDOW GUARD recreate=1 …`。

**为什么 recreate 而不是直接关窗口**：`android.app.Dialog` 不是 `Context`，从根视图无法可靠反推出持有它的 Dialog 实例（站点把 Activity 存在自己的静态字段里）；硬删 `mViews` 会破坏 `mRoots/mParams` 一致性，属于掩盖问题。Activity 重建后，挂在该 window token 上的第三方窗口及其静态引用一并失效。

**已知代价（必须写清）**：recreate 会重建 Flutter 引擎，用户**回到首页**（当前详情页丢失）。这是「从死页面恢复」，不是「无感修复」。

### 1.4 真机证据（APK 2070，SM-W9025 / Android 15，装机 2026-11-25 09:45:05）

```
09:46:08.221 I/M3CatVod: APP WINDOW GUARD count=2 |#0 DecorView title=com.m3catvod/… ty=1 |#1 DecorView title=com.m3catvod/… ty=2 act=MainActivity
09:46:10.621 W/M3CatVod: APP WINDOW GUARD recreate=1 activity=MainActivity windows=2 …
09:46:11.823 I/M3CatVod: APP WINDOW GUARD count=1 |#0 DecorView title= ty=1
09:46:14.223 I/M3CatVod: APP WINDOW GUARD count=1 |#0 DecorView title=com.m3catvod/… ty=1
```
- 弹窗出现前后截图：`r0_1_token_dialog_before_guard.png`（弹窗在）→ `r0_1_after_guard_home.png`（已回到首页、弹窗消失）。
- `uiautomator dump` 复测：`EditText` **不再存在**（`r0_1_uiautomator_after_guard.xml`）。
- 输入恢复证明：点击 dock「我的」→ 打开「我的」页（`r0_1_after_guard_mine.png`）。

### 1.5 未覆盖（不得写成 PASS）

- **玩偶详情页（无原生窗口）未复测**：本次真机 09:1x–09:4x 期间玩偶首页返回空（站点侧无数据），无法进入其详情页。
- 因此「原生窗口」只是已知原因之一；如后续在**无 `count=2`** 的情况下仍出现点不动，需要按 R0-1b 继续查（候选：Flutter 侧 pointer 事件被系统手势区吞、`PlatformView` 抢占）。

## 2. R0-2：16 条历史失败基线

见 `docs/MAZHA_TEST_BASELINE.md`。要点：

- 16 条 = B1–B16，全部首现于 `092cebb`，本轮全量运行仍是这 16 条（`885 passed / 16 failed`）。
- 分组：源健康度状态机 11 条（B4–B14）、导航几何 2 条（B15/B16）、冒烟/多语言/播放器轨道 3 条（B1–B3）。
- **子集运行会漂移**：本轮跑 7 个文件得 `+101 -17`（比 16 多 1 条），因此基线只认全量单次运行。
- 结果必须按五类拆分（历史基线失败 / 本轮新增失败 / 已修复 / 新增通过 / 跳过），禁止用删测试、改断言、扩 skip 制造通过。

## 3. R0-3：对标版本校准

`docs/MAZHA_REFERENCE_DELTA_2026-11-25.md` 改动：

- FongMi 拆两行：**5.8.7 = 已核实 Release（vendored 基线，`8626650…`）**；**5.8.8 / `097917c…` = 未核实的分支提交**（本地无法访问 GitHub API，`web_fetch` 返回 `non-public IP address`），不得写成正式 Release。
- 新增 §0.1 平台分列表：MarcoMovie 按 **Android Mobile 0.5.26/89、Android TV 0.5.25/87、Android Lite 0.5.7/57** 分列，**Windows / iOS-iPadOS 标 `未核实`**（仓内审计无该平台版本证据，不能拿 `MobileIosSettings.java` 的命名当 iOS 发行版证据）。
- 映匣明确为 **iOS/iPadOS/tvOS/macOS**（Xcode + SwiftUI/AVPlayer/Keychain），Android 侧零可编译复用，**无任何 MAZHA 真机验证记录**。
- 新增三条校准规则：只引用该平台版本；上游有版本号 ≠ MAZHA 已验证；缺来源/Tag/commit/日期任一项即 `未核实`。

## 4. 全量测试与静态分析

```
flutter test          → 885 passed / 16 failed（16 = 基线 B1–B16，与 092cebb 同源）
flutter analyze lib   → 243 issues / 0 error（与基线同数，无新增 error）
```

本轮新增测试：`test/detail_scroll_tap_test.dart`（6 条，全部通过）。修复前全量为 879 passed，本轮 885 = 879 + 6。

## 5. 提交与产物

| # | 提交 | 内容 |
|---|---|---|
| C1 | `feat(catvod): window guard against third-party native dialogs blocking input (R0-1)` | `AppWindowGuard.kt`、`MainActivity.kt`、`test/detail_scroll_tap_test.dart` |
| C2 | `test(evidence): R0-1 device evidence for native dialog + guard recovery` | `docs/evidence/source_p7_phase_r0/`（5 个文件） |
| C3 | `docs(test): fix 16-item historical failure baseline (R0-2)` | `docs/MAZHA_TEST_BASELINE.md` |
| C4 | `docs(reference): platform-split versions and FongMi release grading (R0-3)` | `docs/MAZHA_REFERENCE_DELTA_2026-11-25.md` |
| C5 | `docs(r0): R0 report — root cause, guard, baseline, calibration` | 本文件 |

APK：versionCode **2070**，`18,829,064 B`，SHA256 `1C2C27E138E16696A476213EDC61E393C8F32CBC00BC00DFF744A1C986CB7174`，装机 `2026-11-25 09:45:05`，SM-W9025 / Android 15。

## 6. 下一轮建议（不在本轮执行）

1. **R0-1b**：玩偶详情页（非原生窗口路径）的独立复现；若确认为「pointer 事件被吞」，再定位到具体层。
2. **R0-2 修复组**：B9/B10/B12/B13/B14 会直接影响「坏源被过早放行」，建议作为 R1 第一批。
3. **E-W2**：Quark 仍缺真实账号与有效分享样本 → 明确 BLOCKED，不在无账号情况下重开。
