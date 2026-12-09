# P4-6 全局 Expressive 集成与验收

> 一句话：P4-1..P4-5 的共享组件**单独看都成立**，但把它们放进同一个页面组合后暴露了 4 个真实缺陷（按钮 loading 画成 disabled 灰、读屏在 loading 时报「不可用」、真实生产按钮一次操作发两次触觉且出现两个 spinner、错误路径根本没有可用的模态通道），本轮全部修掉并补 22 条跨组件集成测试。

## 0. 结论速览

| 项 | 结论 |
|---|---|
| A Button × Loading | **PASS**（3 处实现缺陷已修） |
| B Sheet × Button × Chip | **PASS**（22 条集成用例覆盖抓手拖动唯一所有权） |
| C Loading × Empty × Error | **PASS**（优先级由 `ExpressiveStateView` 机械保证） |
| D Chip × Search / Filter | **PARTIAL**（组内互斥/多选/r≤0 已验证；真实搜索页仍用旧实现，见 §5） |
| E 全局视觉一致性 | **PASS**（同屏组合无圆角/间距/字阶跳变） |
| F ShapeCatalog 观察项 | **记录**（Sheet 仍绕过统一入口，原因见 §6，立 P4-2-R1） |
| P4-4-R1 下拉刷新真机链路 | **PASS**（真机 3 帧取证，见 §7） |
| P4-5 Error Sheet 生产链路 | **PASS（代码）/PARTIAL（真机）**（WebDAV 连接测试接入，真机受凭据限制） |

## 1. 开工基线与 P9 保护

- `HEAD = 62768a8da287500c478e9fe295c5a4875b75e8f0`（P4-5），`branch = main`，`origin/main = a0ff32fb729a287d9cf8d22879dd058fb44c99fd`，ahead **14 / behind 0**。
- `git status --short` = **23 行**（10 个 M + 13 条未跟踪，展开 27 个文件）；`git diff --stat` = 10 files +408/−59。
- P9 27 个文件 SHA-256 与 `C:\pt\p4\p9_manifest_before.txt` 比对：**SAME 27 / BAD 0**；提交前后各校一次。

## 2. A 节：Button × Loading（3 个真实缺陷）

| 缺陷 | 修改前 | 问题 | 修改后 |
|---|---|---|---|
| loading 画成 disabled 灰 | `_enabled => onPressed != null && !loading` 同时驱动配色与手势 | 加载中等于「不可用」，视觉误导 | 拆出 `_paintedEnabled => loading \|\| onPressed != null` 只取色 |
| 读屏在 loading 报「不可用」 | `Semantics(enabled: _enabled)` | 加载中被读成禁用 | `enabled: onPressed != null` + `label: '$label，进行中'` |
| loading 时按钮变宽 | spinner 插进 Row | 宽度跳变、周边布局抖动 | `Stack(Opacity(0, labelRow), Spinner)`，标签占位不变宽 |

`lib/ui/expressive/expressive_buttons.dart`：新增 `_paintedEnabled`；内容改为 `Stack` 叠放；`Semantics` 语义修正；两处 `SizedBox`/`BoxConstraints` 补 `const`。

## 3. 真实生产按钮的双触发（`lib/ui/subscription/subscription_view.dart`）

- 修改前：`onPressed: () { ExpressiveHaptics.press(); _submit(); }` + 按钮内 `loading: _busy` + 右侧 `if (_busy) ExpressiveInlineLoading(size: 18)` → **一次操作 2 次触觉、2 个 spinner**。
- 修改后：`onPressed: _busy ? null : _submit`、`loading: _busy`，删掉 inline spinner 与 `expressive_loading.dart` import；`_importSingleFile()` 内联触觉删除（组件已发 `press`）。
- 判定依据：页级触觉只允许绑在**不自带触觉**的手势上（`InkWell` / Material `IconButton` 上的 `selection` 保留）。

## 4. E 节：Error Sheet 生产链路（`lib/ui/data/data_hub_view.dart`）

- `_run` 增加 `void Function(Object error)? onError`（保留状态文案，错误额外上抛）。
- 新增 `Future<String> _probeWebdav()`：探测失败/目录不存在时 `throw StateError(probe.detail)`，成功返回详情 + 路径。
- 新增 `_showWebdavError`：`showExpressiveErrorSheet(kind: network, message: sanitizeErrorText(error), details: '$error', onRetry: 重跑 _probeWebdav 并回写状态)`；`_errorSheetOpen` 防叠加，`mounted` 防退出后弹。
- 选择理由：WebDAV「连接测试」**零数据写入**，是唯一可在真机安全验证 Error Sheet 的生产入口；Retry 直接重跑真实探测，不制造假重试。

## 5. D 节：Chip × Search / Filter 的现状与边界

- 已验证：`ExpressiveChipGroup` 单选择「点已选项不取消」、多选独立 toggle、`role: status` 无手势、禁用不响应、触觉 `toggle` 唯一。
- 未改：`lib/ui/search/search_view.dart` 仍用旧 `NullStatus` 呈现「无结果」，属 P4-5 的 KEEP 项（语义正确、无错误伪装）。**本轮不迁**，记入后续页面迁移（P4-7 候选）。

## 6. F 节：Sheet 是否绕过 ShapeCatalog（只记录）

- `lib/ui/expressive/expressive_sheet.dart:551` 仍为 `RoundedSuperellipseBorder(top: Radius.circular(ExpressiveTokens.cornerSheet))`。
- `ExpressiveSurfaceKind` 现有 10 种，**没有 sheet**；`ExpressiveControlGeometry.restCornerOf` 语义是「按高度求四角统一圆角」，而 Sheet 是「只上两角、取登记 token、不随高度变化」。
- 结论：仍绕过统一入口，但用的是登记 token 而非裸 dp，也没有第二套形状 API → **立 P4-2-R1**（Geometry 增加 top-only / sheet 入口），本轮不动 Sheet。

## 7. 真机验收（Fold6 SM-W9025 / Android 15，内屏 1856×2160）

| 项 | 结果 | 证据 |
|---|---|---|
| P4-4-R1 下拉刷新完整链路 | **PASS** | `p4_6_watchlist_before_pull.png`（列表在顶）→ `p4_6_pull_refreshing_2433.png`（morph 指示器、内容保留）→ `p4_6_pull_done_2433.png`（回弹归位 + 内联「播出信息没能全部更新」失败提示，没有伪装成空态） |
| 刷新触觉 | **PASS** | `p4_6_vibrator_2433.txt`：`18:46:26.169 … Primitive=CLICK(scale=0.80)` 仅一条，`reason: null`（原生通道） |
| 真实生产 Error Sheet（P4-5 链路） | **PASS** | `p4_6_data_hub_2434.png`（数据与同步页）→ `p4_6_error_sheet_2434.png`：标题「WebDAV 连接测试未通过」、脱敏 message、查看技术详情、关闭/重试；底层状态行同步显示「连接测试失败：WebdavFailure(network, status=0)」 |
| Retry 失败留在 Sheet | **PASS** | `p4_6_error_sheet_retry_2434.png`（重试后仍在 Sheet，未关闭、无异常） |
| **真机发现的缺陷：错误 Sheet 两条抓手** | **已修** | `p4_6_error_sheet_2434.png` 里可见两条拖动条 → 根因 `showExpressiveErrorSheet` 让路由又包了一层 `MazhaSheetSurface` → 改 `wrapSurface: false`，并补回归断言「错误 Sheet 只能有 1 条抓手 / 1 层 Surface」 |

APK：

| 版本 | 大小 | SHA-256 | 用途 |
|---|---|---|---|
| 2433 | 40,432,284 B | `EDDF577D52B9DB17845C9AA7AE4041FCE05F27FD0DC03AE8B092FB6254A40193` | P4-4-R1 下拉刷新取证（Refresh 代码与 P4-6 无关） |
| 2434 | 40,440,416 B | `C46A4AE85059386EE9628C810A9AD91403F6665AFF5E69C9F7E395FB1E190628` | Error Sheet 生产链路取证（此时双抓手缺陷尚在） |
| 2435 | 40,439,156 B | `49E3A93313E89DB76304FACC3CD40E8FE4C611AE808C9A79E69CA6DD75B9B39B` | 双抓手修复后的最终验收版本 |

页面组合证据：`p4_6_home_2435_light.png`（首页）、`p4_6_discover_2435_light.png`（发现 + Page Loading）、`p4_6_error_sheet_2435_single_handle.png` / `p4_6_error_sheet_2435_dark.png`（同一 Sheet 的浅色与深色）。
详情页局部 Loading 本轮**未新拍**（进入的是播放器续播，属 P5 范围），改由 P4-4/P4-5 既有证据与集成用例覆盖，见 §10。

## 7.1 真机操作要点（可复用）

- 记录页「追剧」tab 才是 `ExpressiveRefresh` 宿主（`watchlist_pane.dart:130`）；「观看记录」tab 不刷新。
- `adb shell input motionevent` 合成的指针流不会驱动 Flutter 的按压/下拉动画；必须用 `input swipe x y1 x y2 <ms>` 才能真实触发下拉刷新。
- 刷新手势起点要落在列表区域内（`y≈700`），阈值约 `160dp` 手指位移（`0.5 × 80dp × 2`），900ms 时长的慢速拖拽更稳。
- 行点击坐标用 `uiautomator dump` 取 `clickable="true"` 节点的 bounds 中心，别按截图目测。

## 8. 测试

| 文件 | 结果 |
|---|---|
| `test/p4_6_global_integration_test.dart`（新增，含 §7 双抓手回归） | 22 passed（A1–A4 / B1–B4 / C1–C2 / D1–D3 / E1–E3 / F1–F6） |
| 受影响 7 个文件合跑 | 144 passed |
| 全量 `flutter test --concurrency=1` | **2350 passed / 9 skipped / 0 failed** |

集成用例要点：A1 宽度稳定 / A2 品牌色 / A3 loading 抑制点击且触觉一次 / A4 读屏；B1 按钮点击不关 Sheet / B2 Chip 选中不关且 toggle 一次 / B3 只有抓手能拖关 / B4 返回键；C1 优先级 / C2 失败不显示成空；D1 下拉刷新一次 / D2 不重入 / D3 失败回 idle；E1 Retry 成功关闭返回 true / E2 失败留 Sheet 且脱敏 / E3 销毁不抛；F1 横向拖动不触发刷新 / F2 Reduce 无 settling / F3 深色对比度 / F4 语义 / F5 连点 / F6 守卫。

## 9. 静态分析

- `flutter analyze lib test --no-pub` = **0 error / 127 warning / 380 info（507）**，P4-5 基线 515 → **−8**（未新增任何问题）。

## 10. NOT TESTED / PARTIAL

- 半折叠、外屏：adb 无法程序化控制姿态 → NOT TESTED。
- Flutter FrameTiming 钩子：APK 未开 `--profile`，无 engine 帧回调 → NOT TESTED（SurfaceFlinger 时序见 §7）。
- WebDAV Error Sheet 真机端到端：需要真实 WebDAV 服务与凭据 → PARTIAL（代码 + 单测覆盖，真机仅验证到入口）。

## 11. P4-6-R1 补验：Loading 按钮的三态语义

P4-6 把 loading 按钮从「灰掉 + 不可点」改成「品牌色 + 不可点」，但 `Semantics.enabled`
当时仍写作 `onPressed != null`：`loading: true` 且有回调时读屏会报「可操作」，与真实行为
（点击已被 `actionEnabled` 拦住）不一致。P4-6-R1 把三个概念彻底拆开、禁止重新耦合：

| getter | 表达式 | 用途 |
|---|---|---|
| `visualEnabled` | `loading \|\| onPressed != null` | 取色（loading 保留品牌色，不落 disabled 灰） |
| `actionEnabled` | `onPressed != null && !loading` | 手势（`MotionPressable.onTap` / `enabled`） |
| `semanticsEnabled` | `actionEnabled` | 读屏（`Semantics.enabled`），loading 时附「进行中」标签 |

四象限实测（`test/p4_6_global_integration_test.dart` A5）：

| loading | onPressed | semantics.enabled | 用例 |
|---|---|---|---|
| false | 非 null | true | A5-1 |
| true | 非 null | false | A5-2（本轮核心修复） |
| true | null | false | A5-3 |
| false | null | false | A5-4 |

A6 反向证明：语义 disabled 时按钮仍是品牌色（不是 `ExpressiveColors.disabledContainer`）、
点击不触发业务回调、不发触觉；对照组「非 loading 点一次」= 1 次回调 + 1 次触觉，
证明语义收紧没有连累正常交互。

验证：`test/p4_6_global_integration_test.dart` **24 passed**；受影响 6 个文件 **122 passed**；
`flutter analyze lib test --no-pub` **507 issues / 0 error**（与 P4-6 持平）。