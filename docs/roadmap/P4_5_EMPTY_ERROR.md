# P4-5 — Expressive Empty & Error 全局迁移

> 本文件记录 P4-5 的实测基线、BunPod 审计结论、MAZHA 调用点矩阵、新 API、
> 迁移决策与验证结果。所有数字都来自本轮命令输出，不引用旧报告。

## 0. 一句话

把"空"和"错"拆成两套类型：`ExpressiveEmptyState`（五类语义）与
`ExpressiveErrorState`（五级严重度），并用 `ExpressiveStateView` 把
**loading → error → empty → content** 的顺序变成机械保证；错误一律可带
真实 Retry、技术详情默认收起且强制脱敏，错误详情模态复用 P4-2 的
`MazhaSheetRoute`，不新建第二套状态机。

## 1. 开工基线（实测）

| 项 | 值 |
|---|---|
| HEAD | `e925975fe34b227ec6647d9b0f736543a003b182`（P4-4） |
| 分支 | `main` |
| origin/main | `a0ff32fb729a287d9cf8d22879dd058fb44c99fd` |
| ahead / behind | **13 / 0** |
| `git status --short` | 23 行（10 M + 13 未跟踪，全部 P9） |
| `git diff --stat` | `10 files changed, 408 insertions(+), 59 deletions(-)` |
| P9 保护清单 | `C:\pt\p4\p9_manifest_before.txt`（27 条） |
| P9 复核 | **SAME 27 / BAD 0** |
| `e925975` 在历史中 | 命中 1 |

## 2. BunPod 源码审计（B 节）

vendored 目录只有 6 个包、31 个 dart 文件：

```
expressive_loading_indicator/  expressive_refresh_indicator/  expressive_shapes/
expressive_sheet/              expressive_snack/              material_wavy_progress_indicator/
```

对 `EmptyState|ErrorState|NoData|NoResult|Retry|retry|Empty|errorWidget|placeholder`
做全量标识符扫描，只命中两处无关结果：

- `third_party/bunpod/expressive_shapes/lib/src/shapes/morph.dart` 的参数名 `placeholder`
- `third_party/bunpod/expressive_shapes/lib/src/shapes/rounded_polygon.dart` 的形状名 `Empty`

**结论：vendored 集合里没有任何 Empty / Error 组件。** 上游把这些放在 App 层
（未 vendored），所以 P4-5 无从"抄视觉"，只能复用两条反馈通道：

| 通道 | 位置 | 本阶段用法 |
|---|---|---|
| 轻提示 pill | `lib/ui/expressive/expressive_snack.dart`（BunPod `expressive_snack`） | 不打断流程的轻微失败 |
| 模态 Sheet | `lib/ui/expressive/expressive_sheet.dart`（P4-2 自研 `MazhaSheetRoute`） | 需要决策 / 看详情 / 重试的错误 |

因此 B 节的诚实表述是：**机制上借用两条通道，语义与视觉全部由 MAZHA 设计**，
不声称"照搬 BunPod 空/错态"。

## 3. MAZHA 全仓调用点矩阵（C 节）

扫描工具：`test/support/dart_source.dart` 的 `DartCodeView`（P3-5 标识符级，
注释与字符串不参与匹配），覆盖 `lib/` + `test/` + `docs/`，共 **723** 个 dart 文件。

### 3.1 现状总量

| 符号 | 定义 | 生产调用 | 测试/预览 |
|---|---|---|---|
| `NullStatus(` | `lib/ui/null_status.dart` | 6 文件 16 处（history 1、home 6、search 3、site 4、subscription 2） | — |
| `NullStatusSwitcher(` | 同上 | **0**（死代码） | — |
| `ExpressiveEmptyState(` | `lib/ui/expressive/expressive_state.dart`（P4-5 迁移后） | discover 1、pan_login_center 1 | dev 1、test 1 |
| `ExpressiveErrorState(` | 同上 | home 4、site 2 | test |
| `ExpressiveErrorSheet` | 同上 | 0（本轮只有 API 与测试） | test |
| `showExpressiveSheet(` | P4-2 | 13 | — |
| `showDialog(` | Flutter 原生 | 10 文件 | — |
| `hasError`（AsyncValue） | Flutter | 7 文件 | 2 |

### 3.2 真实缺陷与处置

| # | 位置 | 当前实现 | 业务语义 | 问题 | 决策 | 迁移后 |
|---|---|---|---|---|---|---|
| 1 | `lib/ui/home/home_view.dart:191` | `NullStatus(label: '订阅解析失败', description: '$error')` | 错误 | 用空状态组件承载错误 + 直接暴露异常原文 | REWRITE | `ExpressiveErrorState(recoverable)` + retry=`invalidate(subscriptionProvider)` |
| 2 | `lib/ui/home/home_view.dart:221` | `NullStatus('该源无响应', '$error')` | 网络错误 | 同上 | REWRITE | `ExpressiveErrorState(network)` + retry=`invalidate(homeContentProvider(siteKey))` |
| 3 | `lib/ui/home/home_view.dart:1034` | `NullStatus(label: '分类加载失败', '$error')` | 错误 | 同上 | REWRITE | `ExpressiveErrorState(recoverable)` + retry |
| 4 | `lib/ui/home/home_view.dart:442` | `on Object { setState(_loadingMore=false) }` | 分页失败 | **静默吞错**，用户只看到一个没反应的箭头 | REWRITE | `_loadMoreFailed=true` + 尾部 `IconButton('加载失败，点此重试')`，Retry 真的再拉一页 |
| 5 | `lib/ui/home/home_view.dart:405` | 首屏分类 catch 只 `debugPrint` | 加载失败 | 整块内容消失，错误被显示成"没有内容" | REWRITE | `_error` 记录 + 分类条渲染 `ExpressiveErrorState(inline)`（可重试） |
| 6 | `lib/ui/home/home_view.dart:451` | `if (!_loading && _items.isEmpty) return SizedBox.shrink()` | 无数据 | 空分类整块消失，布局塌陷 | REWRITE | 保留标题 + `ExpressiveEmptyState(inline)`，高度与列表一致 |
| 7 | `lib/ui/site/site_view.dart:85` | `NullStatus('这个站源没响应', '$error')` | 网络错误 | 同 1 | REWRITE | `ExpressiveErrorState(network)` + retry |
| 8 | `lib/ui/site/site_view.dart:154` | `NullStatus('订阅解析失败', '$error')` | 错误 | 同 1 | REWRITE | `ExpressiveErrorState(recoverable)` + retry |
| 9 | `lib/ui/site/site_view.dart:130` | `NullStatus('这个源没有内容')` | 无数据 | 空状态用旧插图组件 | ADAPT | `ExpressiveEmptyState(inline)` |
| 10 | `lib/ui/search/search_view.dart:223` | `asyncSession.hasError && !asyncSession.hasValue` | 错误/空 | **写法正确**（错误与空分开判定） | KEEP（作参照） | — |
| 11 | `lib/ui/history_view.dart` 等 4 处 `NullStatus` | 页面级空态 | 无数据 | 依赖 `NullStatusIllustration` 的 20 种手绘插图，新组件无此资产 | KEEP（本轮） | 记入后续（插图迁移需单独一轮） |
| 12 | `NullStatusSwitcher` | 空状态开关 | — | **零调用**（死代码），其"防 Loading 误显示空"的职责已由 `ExpressiveStateView` 接管 | 保留类型（无调用不删） | — |

> 定义 / 测试 / 开发预览 / 生产分开统计：`ExpressiveEmptyState` 定义 1、生产 2、
> 测试 1、dev 1；`NullStatusSwitcher` 定义 1、生产 0。

## 4. 语义与 API（D 节）

### 4.1 空状态五类

| 类型 | 用途 | 关键约束 |
|---|---|---|
| `page` | 整页没有内容（无收藏、无记录） | 标题 + 原因 + 主操作，不塞错误 |
| `inline` | 局部区域为空 | 只占当前区域，不制造整页空白 |
| `search` | 搜索成功但无匹配 | 显示当前条件，可改词 |
| `filter` | 筛选导致为空 | 区分原始空 / 筛选空，保留用户选择 |
| `config` | 尚未配置 | 说清缺什么 + 配置入口 |

### 4.2 错误五级

| 类型 | 可 Retry | 用途 |
|---|---|---|
| `inline` | ✓ | 局部模块失败，其他区域照常 |
| `recoverable` | ✓ | 可重试恢复 |
| `network` | ✓ | 网络不可用 / 超时 / 服务端失败 |
| `business` | ✗ | 业务拒绝（导入、解析、授权失败） |
| `fatal` | ✗ | 无法在本页恢复，只给出口 |

`retryable` 是**类型属性**而不是调用方开关：调用方即使传了 `onRetry`，
`business`/`fatal` 也不会渲染 Retry 按钮（测试钉住）。

### 4.3 状态优先级

```dart
ExpressiveStateView(
  isLoading: ..., error: ..., isEmpty: ...,
  loading: ..., empty: ..., child: ...,
)
```

顺序固定 `loading → error → empty → content`。这条顺序就是"加载中不得
提前显示空状态""失败不得显示成空"的机械保证。

### 4.4 脱敏

`sanitizeErrorText()` 做四件事：折叠换行、去 `Exception:`/`Error:` 前缀、
脱敏（URL userinfo、URL 查询串、`token|password|cookie|secret|api_key|sign|
authorization|session` 等键值）、截断。技术详情默认收起，展开后仍走同一函数。

### 4.5 错误详情 Sheet

`showExpressiveErrorSheet(context, title:, message:, kind:, onRetry:, details:)`
→ `showMazhaSheet<bool>` + `MazhaSheetSurface`（P4-2）。行为：

- Retry 成功 → `maybePop(true)`，底层页面按新状态重绘；
- 失败 → 留在 Sheet 内显示脱敏错误，不关闭、不抛；
- `business`/`fatal` 不渲染 Retry；
- `AnimatedPadding(viewInsets)` 在 Reduced Motion 下 `Duration.zero`。

## 5. 文件与规模（E 节）

| 文件 | 变化 |
|---|---|
| `lib/ui/expressive/expressive_state.dart` | **新增** 600 行（Empty / Error / StateView / ErrorSheet / sanitize） |
| `lib/ui/expressive/expressive_feedback.dart` | 删旧 `ExpressiveEmptyState`，改为 re-export（51 行） |
| `lib/ui/home/home_view.dart` | 5 处错误语义改写 + 分页失败态 + 空分类态 + import |
| `lib/ui/site/site_view.dart` | 2 处错误语义改写 + 1 处空态 + import |
| `test/p4_5_empty_error_test.dart` | **新增** 26 个用例 |

## 6. P3 / P4 体系接入（F 节）

| 体系 | 接入点 |
|---|---|
| Spring | 错误 Sheet 的 `AnimatedPadding` 走 `ExpressiveSpringProfile.reduceMotionOf`；动画时长取自 `ExpressiveTokens.durationFast` |
| Geometry | 图标容器 `RoundedSuperellipseBorder(cornerLg)`；详情块 `cornerMd`；全部取自 Token |
| Haptics | 模块内**零**触觉调用（自动状态变化不震）；Retry 的按压反馈由 P4-1 `ExpressiveButton` / `MotionPressable` 负责 |
| Reduced Motion | `reduceMotionOf(context)` 唯一入口，Sheet 内边距动画归零 |
| Button | Retry / 关闭 / 主操作全部用 P4-1 `ExpressiveButton` |
| Sheet | 复用 P4-2 `showMazhaSheet` + `MazhaSheetSurface`，**无第二套状态机** |
| Chip | 未改动（P4-3 体系保持） |
| Loading | `ExpressiveStateView` 的 loading 分支由页面注入 P4-4 的 `ExpressivePageLoading` |

## 7. 测试与反向守卫（G 节）

`test/p4_5_empty_error_test.dart` — **26 passed**，分组：

1. 脱敏 ×3（键值 / URL / 折叠截断兜底）
2. 空状态 ×3（密度、五类共存、主操作与自定义字形）
3. 错误状态 ×6（分级、Retry 真跑、Retry 防重复、失败回显脱敏、详情收起、fatal 无 Retry）
4. 状态优先级 ×3（loading 压 error/empty、error 压 empty、empty 压 content）
5. 错误 Sheet ×5（打开/关闭返回值、Retry 成功返回 true、失败留在原位、详情脱敏、fatal 无 Retry）
6. 可访问性与动态色 ×2（深浅色对比度 ≥4.5、Reduce 下状态照常切换）
7. 反向守卫 ×4（`NullStatus(... $error)` 伪装错误 = 0、ErrorSheet 仅一套且入口唯一、home 分页有显式失败态且旧吞错写法消失、`ExpressiveEmptyState` 仅一处定义）

## 8. 全量测试与静态分析（H / I 节）

| 项 | 实测 | 基线（P4-4 `e925975`） |
|---|---|---|
| 新增 `test/p4_5_empty_error_test.dart` | **26 passed** | — |
| 受影响既有测试（8 个文件） | **189 passed** | — |
| 全量 `flutter test --concurrency=1` | **2328 passed / 9 skipped / 0 failed**（exit 0） | 2303 / 9 / 0 |
| `flutter analyze lib --no-pub` | **0 error / 107 warning / 265 info（372）** | 373 |
| `flutter analyze lib test --no-pub` | **0 error / 132 warning / 383 info（515）** | 516 |

分析总数比基线少 1，原因是 `lib/ui/home/home_view.dart` 迁移后删掉了一个不再使用的 import；
没有任何新增 lint。

## 9. 真机（J 节）

设备：SM-W9025 / Android 15 / 内屏 1856×2160（`adb devices` = RFCX61NMQQM）。
APK **2433** = `40,432,284 B` / SHA-256 `EDDF577D52B9DB17845C9AA7AE4041FCE05F27FD0DC03AE8B092FB6254A40193`。

已取证的真实业务页面：

- **搜索页的真实失败聚合**（`docs/evidence/p4/p4_5_search_failures_2433.png`）：
  一次真实搜索后页面顶部显示「1 源有结果 · 15 无结果 · 1 超时 · 1 原因未知 · 6 需授权 · 9 暂时不可用」，
  证明「无结果 / 超时 / 失败 / 未知 / 需要授权」在真实数据里是**五种不同状态**，不是一句「加载失败」。

未能在真机上取到的项（原因见 §10）：页面级空状态、局部错误态 + Retry、Error Sheet。

## 10. NOT TESTED / PARTIAL（K 节）

- **搜索无结果（真机）**：本机订阅源里 AI 频道对任意关键词都返回结果，
  输入 `zzqqxx` 仍出列表 → 该状态在真机 **NOT TESTED**（widget 测试覆盖）。
- **站源错误态 + Retry（真机）**：需要把一个真实站源切成无响应源，会改动用户当前的源与缓存，
  本轮不执行 → **NOT TESTED**。
- **Error Sheet（真机）**：生产代码暂无调用方（组件与入口已就绪），→ **NOT TESTED**。
- **按钮/分页加载的真机时延、帧耗时采样**：未采 → **NOT TESTED**。
- 外屏（968×2376）与半折叠姿态：adb 无法程序化控制，**NOT TESTED**。
- 页面级空状态的插图迁移（`NullStatusIllustration` 20 种手绘字形）：本轮 **KEEP**，未做资产迁移。
- `showDialog` 10 处原生对话框：本轮不动（属页面级交互重写，非 Empty/Error 语义）。
- **P4-4-R1（独立待办）**：真机下拉刷新完整手势链路验收（下拉 → armed → 释放 →
  onRefresh → 成功/失败 → 回弹）。本轮不修改 Refresh 状态机。

## 10. NOT TESTED / PARTIAL（K 节）

- 外屏（968×2376）与半折叠姿态：adb 无法程序化控制，**NOT TESTED**。
- 页面级空状态的插图迁移（`NullStatusIllustration` 20 种手绘字形）：本轮 **KEEP**，未做资产迁移。
- `showDialog` 10 处原生对话框：本轮不动（属页面级交互重写，非 Empty/Error 语义）。
- **P4-4-R1（独立待办）**：真机下拉刷新完整手势链路验收（下拉 → armed → 释放 →
  onRefresh → 成功/失败 → 回弹）。本轮不修改 Refresh 状态机。
