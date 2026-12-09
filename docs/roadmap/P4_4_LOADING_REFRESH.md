# P4-4 — Expressive Loading / Refresh 统一

> 范围：加载状态（Page / Inline / Button / Pagination）与下拉刷新、进度反馈。
> 不含：Empty / Error（P4-5）、播放器面板改造（P5）、Button / Sheet / Chip 重做（P4-1/2/3 已交付）。

## 1. 开工基线与 P9 保护

| 项 | 实测值 |
|---|---|
| 分支 / HEAD | `main` / `a0c62608cae95ef1a1bef2362cb705554e5f7d8b`（P4-3） |
| origin/main | `a0ff32fb729a287d9cf8d22879dd058fb44c99fd` |
| ahead / behind | **12 / 0** |
| `git status --short` | 23 行（10 个 `M` + 13 条未跟踪，全部为 P9 遗留） |
| `git diff --stat` | 10 files changed, 408 insertions(+), 59 deletions(-) |
| P9 清单 | `C:\pt\p4\p9_manifest_before.txt`（27 条） |
| 开工 SHA-256 复核 | **SAME 27 / DIFF 0 / MISSING 0** |
| `a0c6260` 是否在历史中 | 是（`git log` 第 1 条） |

P9 文件本轮零改动：未格式化、未重命名、未移动、未删除、未暂存。

## 2. BunPod 源码审计证据

逐行核对的三个 vendored 包（机制提取，页面与品牌样式未复制）：

### 2.1 `third_party/bunpod/expressive_loading_indicator/lib/src/loading_indicator.dart`（570 行）

- 四个命名构造：默认、`.contained`、`.determinate({required double progress})`、`.containedDeterminate`。
- 常量：`_kContainerSize = 48.0`、`_kActiveIndicatorSize = 38.0`、`_kSingleRotationAngle = pi * 3 / 4`、`_kLinearRotationAngle = pi / 4`。
- 不确定进度形状链 `indeterminateIndicatorPolygons`：softBurst → cookie9Sided → pentagon → pill → sunny → cookie4Sided → oval。
- 确定进度形状链 `determinateIndicatorPolygons`：circle → softBurst（整体旋转 18° = `pi / 10`）。
- 动画：`AnimationController(duration: 650ms)`；`_scale` TweenSequence 1 → 1.125（200/350）→ 1（150/350），`Interval(300/650, 650/650)`；`_morphProgress` = `Interval(300/650, 550/650, Curves.easeOut)`。
- `_statusListener`：每轮 `+135°`、`_morphIndex = (i + 1) % morphs.length`、`forward(from: 0)`。
- 结构：`Semantics` + `ConstrainedBox(48×48)` + `ClipOval` + `CustomPaint`（contained 背景为 `_ContainerPainter`）。
- 颜色：缺省 `ColorScheme.primary`；contained 用 `primaryContainer` / `onPrimaryContainer`。
- `_calculateScaleFactor` 用 `calculateBounds` 与 `calculateMaxBounds` 比较，避免旋转被裁切。

结论：**这是 BunPod 自研的形态 morph 加载器**，不是 Flutter 原生 `CircularProgressIndicator`。MAZHA 通过适配层 `ExpressiveLoadingIndicator` 复用同一实现，未在本轮重写。

### 2.2 `third_party/bunpod/expressive_refresh_indicator/lib/src/expressive_refresh_indicator.dart`（464 行）

- 常量：`_kPositionalThreshold = 80.0`、`_kIndicatorMaxDistance = 80.0`、`_kDragMultiplier = 0.5`、`_kMaxOvershootFraction = 2.0`、`_kIndicatorSize = 48.0`、`_kCrossfadeDuration = 200ms`。
- 回弹物理：`SpringMotion(SpringDescription.withDampingRatio(mass: 1, stiffness: 1500), snapToEnd: true)`。
- 过冲律（`_distanceFractionFor`）：`linearTension = clamp(overshoot, 0, 2)`；`tensionPercent = t - t² / 4`；`return 1 + tensionPercent`。
- 起手条件：`ScrollStart/Update` 且 `dragDetails != null`、贴边（`up` 看 `extentAfter == 0`、`down` 看 `extentBefore == 0`）、且没有进行中的刷新。
- armed 之后 `fraction = max(fraction, 1.0)`，手指微回不解除。
- 刷新序列：`_show()` → 状态 `refresh` → `animateTo(1.0)` → `onRefresh()` → `whenComplete` → `done`。
- 结构：`Stack` + `IgnorePointer` + `ClipRect` + `Align` + `Transform.translate(fraction * 80 - 48)`；刷新中 `LoadingIndicator.contained`（200ms `AnimatedSwitcher`），拖动中 `LoadingIndicator.containedDeterminate(progress: clamp(fraction, 0, 1))`，`fraction > 1` 时 `Transform.rotate(-(fraction - 1) * pi)`。

结论：**手势管线与参数来自 Flutter material `RefreshIndicator`（BSD），形状与 determinate 表现是 BunPod 自研**。

### 2.3 `third_party/bunpod/material_wavy_progress_indicator`

- `circular_wavy_progress_indicator.dart`：`_kActiveThickness = 4`、`_kTrackActiveSpace = 4`、`_kActiveWaveWavelength = 15`、`_kWaveContainerSize = 48`、`_kFullAmplitudeProgressMin = 0.1`、`_kFullAmplitudeProgressMax = 0.95`、`_kCircularAnimationProgressDurationMs = 6000`、`_kAdditionalRotationDelayMs = 1500`、`_kAdditionalRotationDurationMs = 300`、`_kGlobalRotationDegreesTarget = 1080`、不确定区间 `0.1 ~ 0.87`。
- `wavy_linear_progress_indicator.dart`：`_kFullAmplitudeProgressMin = 0.1`、`_kFullAmplitudeProgressMax = 0.9`、`_kIndeterminateDurationMilliseconds = 1800`、`_kTrackGapRampDownThreshold = 0.01`、动画 `500ms`。

MAZHA 侧只保留 `ExpressiveWavyProgress` / `ExpressiveLinearProgress` 两个适配器，未复制其页面。

## 3. MAZHA 全仓调用点矩阵

扫描方式：`test/support/dart_source.dart` 的 `DartCodeView` 标识符级匹配（不是 `contains`），扫 `lib` + `test` + `docs` + `third_party` 共 753 个文件。

| 组件 / 关键字 | 命中 | 分布 |
|---|---|---|
| `CircularProgressIndicator` | 3 | 全部在 `lib/dev/player_proto/*`，生产 **0** |
| `LinearProgressIndicator` | 5 | `lib/dev/fold_probe/fold_test_page.dart:194`、`lib/ui/expressive/expressive_progress.dart:81`（统一实现）、`lib/ui/player/panels/player_library_panel.dart:335`、`lib/ui/player/widgets/player_episode_grid.dart:261`、`lib/ui/scaffold.dart:796` |
| 裸 `RefreshIndicator` | **0** | — |
| `ExpressiveRefreshIndicator` | 2 | 定义 + `lib/ui/expressive/expressive_refresh.dart:33`（本轮重写后已不存在） |
| `ExpressiveRefresh` | 4 | `lib/ui/discover/discover_view.dart:124`、`lib/ui/watchlist/watchlist_pane.dart:130`、`lib/ui/watchlist/watchlist_view.dart:115` + 定义 |
| `CupertinoActivityIndicator` | 0 | — |
| `CommonLoadin​g`（旧类名） | 0 | — |
| `FutureBuilder` | 2 | `lib/ui/about/about_view.dart:481`、`lib/ui/detail/unified_detail_view.dart:2608` |
| `StreamBuilder` | 0 | — |
| `CommonCircleLoading` | 12 | 1 定义 + 11 调用（明细见下） |
| `CommonCircleLoading.page`（审计漏项，手工补） | 5 | 见下 |
| `ExpressiveLoadingIndicator` | 34 | 1 定义 + 33 调用 |

### 3.1 旧 `CommonCircleLoading` 调用点（16 处，全部迁移）

| 文件:行 | 触发 | 用途 | 迁移 |
|---|---|---|---|
| `lib/ui/home/home_view.dart:187/216/1028` | 首次加载 / 分类首屏 | Page | `ExpressivePageLoading()` |
| `lib/ui/home/home_view.dart:511` | 横向续页尾部 | Inline | `ExpressiveInlineLoading(size: 22)` |
| `lib/ui/home/home_view.dart:995` | `_loading` 分页请求 | Pagination | `ExpressiveLoadMoreFooter(state: loading / exhausted / idle)` |
| `lib/ui/pan/quark_drive_view.dart:287` | 目录首屏 | Page | `ExpressivePageLoading()` |
| `lib/ui/scaffold.dart:673/1901` | 按钮忙碌 | Inline | `ExpressiveInlineLoading(size: TonalButtonSize.bar.icon)` |
| `lib/ui/search/search_view.dart:237` | 搜索首屏 | Page | `ExpressivePageLoading()` |
| `lib/ui/search/search_view.dart:481` | 结果区 | Page | `ExpressivePageLoading(size: 32)` |
| `lib/ui/subscription/subscription_view.dart:251` | `_busy` | Inline | `ExpressiveInlineLoading(size: 18)` |
| `lib/ui/pan/pan_qr_login_shell.dart:315` | 二维码轮询 | Page | `ExpressivePageLoading()` |
| `lib/ui/player/player_view.dart:896` | 起播等待 | Page | `ExpressivePageLoading()` |
| `lib/ui/player/widgets/player_loading_view.dart:8` | 同上（part 文件） | Page | `ExpressivePageLoading()` |
| `lib/ui/site/site_view.dart:83` | 站点探测 | Page | `ExpressivePageLoading()` |
| `lib/ui/site/site_view.dart:153` | 站点列表 | Page | `ExpressivePageLoading()` |

迁移后 5 个文件不再引用 `ui/loading.dart`，导入已清；`CommonCircleLoading` 与零调用的 `SpinningRefreshIcon` 统一标 `@Deprecated`。

### 3.2 其它迁移

| 位置 | 原实现 | 迁移 |
|---|---|---|
| `lib/ui/scaffold.dart:796` | 裸 `LinearProgressIndicator()`（顶部不确定进度） | `ExpressiveLinearProgress(value: null, height: 3)` |
| `lib/ui/expressive/expressive_buttons.dart:119` | 裸 vendored `LoadingIndicator(...)` | `ExpressiveLoadingIndicator(size: iconSize, color: fgColor)`（删 vendored import） |

### 3.3 保留不迁移（逐文件例外）

| 文件:行 | 组件 | 理由 |
|---|---|---|
| `lib/ui/loading.dart:12/48` | `CommonCircleLoading` / `SpinningRefreshIcon` 定义 | 旧组件定义体本身，已 `@Deprecated`，仅供尚未迁移的第三方分支编译 |
| `lib/ui/player/panels/player_library_panel.dart:335` | `LinearProgressIndicator` | 播放器**观看进度条**（2.5dp，`value: progress` + `tokens.track/accent`），不是加载状态；属 P5 播放器面板范围 |
| `lib/ui/player/widgets/player_episode_grid.dart:261` | 同上 | 同上 |
| `lib/ui/expressive/expressive_progress.dart:81` | `LinearProgressIndicator` | 统一进度体系自身实现 |
| `lib/dev/**` | 各 | AGENTS.md §0：开发原型不参与发布 |

## 4. 设计分类与 API

| 场景 | API | 关键约定 |
|---|---|---|
| 页面首次加载 | `ExpressivePageLoading({label, size = 40, minHeight, semanticsLabel})` | 读屏缺省「加载中」；`minHeight` 保持布局稳定 |
| 局部 / 卡片 / 区块 | `ExpressiveInlineLoading({size = 18, color, contained})` | `ExcludeSemantics` 包住装饰性动画，语义只留一层 |
| 按钮提交 | `ExpressiveLoadingIndicator(size: 18)`（由 `ExpressiveButton.loading` 驱动） | 按钮保持宽高，`loading` 时 `onPressed == null` 防重复提交 |
| 列表分页 | `ExpressiveLoadMoreFooter({state, onRetry})` + `enum ExpressiveLoadMoreState { idle, loading, failed, exhausted }` | `idle` 高度为 0；`exhausted` 显示「没有更多了」；`failed` 给重试按钮 |
| 下拉刷新 | `ExpressiveRefresh({onRefresh, child, edgeOffset, enableHaptics, notificationPredicate})` | 自研状态机五态 `idle / drag / armed / refreshing / settling`；阈值 80、阻尼 0.5、过冲上限 2.0 |
| 真实进度 | `ExpressiveLinearProgress({double? value})` | `value == null` 表示不确定进度；有值时钳制 0..1，不伪造 |
| 波形进度 | `ExpressiveWavyProgress` | Reduced Motion 下 `amplitude = 0`、`waveSpeed = 0` |

刷新状态机要点（`lib/ui/expressive/expressive_refresh.dart`）：

- 弹簧只用 `ExpressiveSpringProfile`：`physics(ExpressiveMotionTier.standard)`；Reduced Motion 下 `_controller.value = target` 直接跳位。
- 触觉：`armed` 时一次 `ExpressiveHaptics.snap()`（`_armedHapticSent` 防重复，`enableHaptics: false` 可关）；刷新完成、自动加载一律不触发。
- 重复触发保护：`_beginRefresh()` 在 `refreshing` 时直接返回。
- 失败隔离：`onRefresh().catchError(...)` 收进 `lastError`，状态机一律回 `idle`，不把异常抛进手势栈。
- 手势代次：`_gestureSeq` 防「回弹收尾回写 idle 覆盖新手势」；`settling` 途中允许重新接管拖动。
- 生命周期：`dispose` 里 `_controller.removeListener(_onTick)..dispose()`。

## 5. 修改文件清单

| 文件 | 规模 | 说明 |
|---|---|---|
| `lib/ui/expressive/expressive_loading.dart` | 重写 | Page / Inline / LoadMore / Skeleton（Reduced Motion 停摆） |
| `lib/ui/expressive/expressive_refresh.dart` | 重写（424 行） | 自研状态机替换 vendored route |
| `lib/ui/expressive/expressive_progress.dart` | 微改 | `value` 可空 = 不确定进度 |
| `lib/ui/expressive/expressive_buttons.dart` | 微改 | 按钮 loading 走统一组件 |
| `lib/ui/loading.dart` | 微改 | 两个旧组件标 `@Deprecated` |
| `lib/ui/home/home_view.dart`、`pan/quark_drive_view.dart`、`scaffold.dart`、`search/search_view.dart`、`subscription/subscription_view.dart`、`pan/pan_qr_login_shell.dart`、`player/player_view.dart`、`player/widgets/player_loading_view.dart`、`site/site_view.dart` | 迁移 | 16 处调用点 |
| `pubspec.yaml` / `pubspec.lock` | 依赖 | 移除 `expressive_refresh_indicator`（自研后无人引用） |
| `test/p4_4_loading_refresh_test.dart` | 新增 591 行 | 24 个用例 + 反向守卫 |
| `test/p9_legacy_scan_test.dart`、`test/p9_bunpod_convergence_test.dart` | 同步 | 适配刷新不再走 vendored 包 |

## 6. P3 体系接入

| P3 能力 | 接入点 |
|---|---|
| Spring | `ExpressiveSpringProfile.physics(ExpressiveMotionTier.standard)`；无任何手写 `SpringDescription` |
| Geometry | `ExpressiveSkeleton` 圆角走 `ExpressiveControlGeometry.restCornerOf(ExpressiveSurfaceKind.chip, height)` |
| Haptics | 仅 `armed` 一次 `snap()`；`expressive_loading.dart` / `expressive_progress.dart` 内零 `ExpressiveHaptics` |
| Reduced Motion | 统一 `ExpressiveSpringProfile.reduceMotionOf(context)`；刷新直接跳位、Skeleton 停摆、波形归零，但状态文字/进度值保留 |
| 动态色 | 全部走 `ColorScheme`；深色下指示器与文案对比度实测 ≥ 4.5:1（测试断言） |
| 生命周期 | `dispose` 清理 controller / listener；页面销毁后不再回调 |
| 高频更新 | 刷新进度只 `setState` 局部帧值，不重建列表；分页 `_loadingMore` 有闸门 |

## 7. 测试

`test/p4_4_loading_refresh_test.dart` — **24 passed**：

- A 语义（6）：Page 文案与 `minHeight`、Inline 只留一层语义、LoadMore 四态、`ExpressiveLinearProgress` 的 `null / 0.42 / 1.4`、`fractionFor` 数学（80→0.5、160→1、320→1.75、4000→2.0）。
- B 状态机（9）：越阈值刷新一次、未到阈值不发、刷新中重复下拉被挡、`onRefresh` 抛错不污染状态机、刷新中销毁、横向滚动不接管、短列表可刷新、`show()` / 重复 `show()`、回弹途中再下拉只发一次。
- C P3（3）：snap 只发一次且完成不追加、`enableHaptics: false` 全静默、Reduced Motion 不出现 settling、深色对比度 ≥ 4.5。
- D 守卫（6）：生产代码不得裸用加载组件（含 6 条逐文件例外表 + 「例外文件必须存在」）、只有一套 `ExpressiveRefreshPhase`、加载体系自身不得触发操作型触觉（只允许 `snap(`）、旧组件已 `@Deprecated` 且零引用、页面统一走 `ExpressivePageLoading` / `ExpressiveInlineLoading`。

受影响的既有测试：**177 passed**（`p9_legacy_scan`、`p9_bunpod_convergence`、`p4_3_chip`、`p4_2_sheet_state`、`p4_button_geometry`、`expressive_system`、`cloud_line_chips`、`p9_expressive_adapter`、`p9_page_migration`）。
守卫与相邻用例：**114 passed**（`p3_1`…`p3_4`、`p3_5` ×2、`p4_live_view`、`p9_1_badge_and_immersion`、`p9_1_typography_and_about`）。

## 8. 静态分析

| 阶段 | 结果 |
|---|---|
| 开工基线 | 516 issues（0 error / 133 warning / 383 info） |
| 迁移中峰值 | 521（3 条新增 info：无用 import ×2、缺 const ×1） |
| 修完 | **516 issues — 0 error / 133 warning / 383 info，与基线逐项持平** |

## 9. Fold6 真机验证

设备：SM-W9025 / Android 15 / 内屏 1856×2160。APK **2432** = `40,383,212 B`，SHA-256 `2C5877FD38D190B5E94F06EC74EE9FE96DA818101D214748D8B554F153D8491B`，`versionCode=2432`。

| 场景 | 证据 | 结果 |
|---|---|---|
| 首页首屏加载（浅色） | `docs/evidence/p4/p4_4_home_loading_2432.png` | `ExpressivePageLoading` 在布局稳定的页面中央 morph，头部与 Dock 不跳动 |
| 首页加载完成（浅色） | `p4_4_home_loaded_2432_light.png` | 内容自然替换加载位 |
| 首页首屏加载（深色） | `p4_4_home_loading_2432_dark.png` | 深色下指示器用 primary 亮色，与背景对比清晰 |
| 首页加载完成（深色） | `p4_4_home_loaded_2432_dark.png` | — |
| 发现页局部加载 | `p4_4_discover_loading_2432.png` | 英雄区未就绪时只在英雄框内转圈，下方「继续观看」已可用（Inline 不阻塞其它区域） |
| 发现页加载完成 | `p4_4_discover_loaded_2432.png` | — |
| 记录页缩略图加载 | `p4_4_watchlist_2432.png` | 行缩略图留白占位，列表其它信息已可读（Inline） |
| 详情页局部加载（深色） | `p4_4_detail_loading_2432_dark.png` | 背板未到位、选集缩略图灰位、底部「正在匹配 TMDB 资料…」——三处加载互不干扰 |
| 详情页加载完成（深色） | `p4_4_detail_loaded_2432_dark.png` | — |

**下拉刷新真机手势：PARTIAL。** 本机可触达的两个入口都取不到手势证据：发现页顶部是**纵向英雄轮播**（PageView 吃掉纵向拖动，实测拖动会把英雄从「指环王」换到「辛普森一家」），记录页「观看记录」页签没有包 `ExpressiveRefresh`（只有头部按钮），「追剧」页签内容不足一屏、`ScrollPhysics.shouldAcceptUserOffset` 为 false（min==max==0 且 pixels==0）不会产生 overscroll。控件的阈值/释放/回弹/重复触发/中断由 §7 的 24 条测试覆盖。

**按钮加载：NOT TESTED。** 未找到可用 adb 稳定触发的真实提交动作（导出/导入都走系统文件选择器）。

**分页「加载更多」：NOT TESTED。** 首页分页需要真实滚动到列表末尾并触发请求；`ExpressiveLoadMoreFooter` 的四态由测试覆盖，真机只验证了列表本身可滚动。

**外屏 / 半折叠：NOT TESTED**（姿态无法用 adb 控制，不用内屏截图代替）。

## 10. 未解决

- `ExpressiveLoadMoreFooter.onRetry` 已在 `home_view` 接线，但首页失败态仍走原有重试入口，两处提示文案尚未合并（留给 P4-5 的 Empty/Error 统一）。
- 请求取消：`http` 层没有统一 cancel token，本轮不改进请求层。
- 帧耗时：`dumpsys gfxinfo` 对 Flutter `SurfaceView` 恒为 `Total frames rendered: 0`，本轮未采到可用曲线，标 NOT TESTED（P4-2 已记录同一限制）。

## 11. 验收

| 项 | 结论 | 依据 |
|---|---|---|
| 开工基线与 P9 保护 | PASS | §1，27/27 SAME |
| 全仓审计（标识符级） | PASS | §3，含 5 处 .page() 审计漏项的补扫 |
| Loading 体系（Page/Inline/Button/Pagination） | PASS | §4，16 处迁移 |
| Refresh 统一（阈值/阻尼/释放/回弹/重复保护/失败隔离） | PASS | §4、§7 |
| Progress 不伪造 | PASS | alue == null 才是不确定进度，有值时钳制 0..1 |
| P3 接入（Spring/Geometry/Haptics/Reduced Motion/动态色） | PASS | §6 |
| 测试与反向守卫 | PASS | 24 + 177 + 114 全通过 |
| 全量测试 | PASS | 2303 passed / 9 skipped / 0 failed |
| 静态分析 | PASS | 516 issues（0 error / 133 warning / 383 info），与基线逐项持平 |
| 真机加载/完成/深浅色 | PASS | §9 |
| 真机下拉刷新手势 | PARTIAL | §9 说明（英雄轮播吃纵向手势 / 短列表无 overscroll） |
| 真机按钮加载、分页加载、外屏、半折叠、帧耗时 | NOT TESTED | §9、§10 |