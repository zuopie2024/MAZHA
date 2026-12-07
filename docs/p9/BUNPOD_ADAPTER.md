# Bunpod → MAZHA Expressive Adapter

本文件记录「Bunpod 的机制」在 MAZHA 里落在了哪一层、哪些页面已经接上、
以及全仓扫描的可信口径。上游事实见 `BUNPOD_SOURCE_INVENTORY.md` 与
`BUNPOD_SCREEN_AND_CONTROL_MATRIX.md`。

## 1. Adapter 分层

| 层 | 位置 | 责任 |
|---|---|---|
| 几何 | `lib/ui/expressive/expressive_shape.dart` | `ExpressiveShapes.cover/focused/coverBorder/pill`，接 `MaterialShapes` + `RoundedSuperellipseBorder` |
| 弹簧 | `lib/ui/expressive/expressive_spring.dart` | `ExpressiveSpringValue`（`SingleMotionBuilder` 包装、尊重减少动效）、`ExpressivePressSurface` |
| 动作 | `lib/ui/expressive/expressive_buttons.dart` | `ExpressiveButton` / `ExpressiveIconButton`（主/次/文字/危险四档，命中区 ≥48） |
| 选择 | `lib/ui/expressive/expressive_chips.dart` | `ExpressiveChip`（selectable / status / meta 三语义，dense 40/32） |
| 容器 | `lib/ui/expressive/expressive_cards.dart` | 卡片、海报卡、列表行 |
| 弹层 | `lib/ui/expressive/expressive_sheets.dart` | `showExpressiveSheet` → `showMazhaSheet` + `MazhaSheetSurface`（补 `Material` 祖先） |
| 轻提示 | `lib/ui/expressive/expressive_snack.dart` | `showMazhaSnack` → Bunpod arch pill（3 层堆叠、去重抖一抖、下滑关闭） |
| 加载 | `lib/ui/expressive/expressive_loading.dart` | `ExpressiveLoadingIndicator`（vendored `LoadingIndicator`）+ `ExpressiveSkeleton` |
| 刷新 | `lib/ui/expressive/expressive_refresh.dart` | `ExpressiveRefresh`（vendored `ExpressiveRefreshIndicator`） |
| 进度 | `lib/ui/expressive/expressive_progress.dart` | `ExpressiveWavyProgress` / `ExpressiveLinearProgress`（播放器 grab=2 档） |
| 触觉 | `lib/ui/expressive/expressive_motion.dart` 等 | `ExpressiveHaptics` 与 `MotionPressable` |
| 令牌 | `lib/ui/expressive/expressive_tokens.dart` | 唯一数值出口；`docs/design-system/MAZHA_DESIGN_TOKENS.md` 是权威 |

对话框保持 `lib/ui/dialog.dart` 的 `CommonDialog`：Bunpod 没有 dialog 实现，
再包一层只会多一套语言，因此**不自造第二套**。

## 2. 全仓扫描（唯一可信口径）

`test/p9_legacy_scan_test.dart` 用 `Directory('lib').listSync(recursive: true)`
递归扫描，允许的例外逐条列名；`Select-String -Path lib\**\*.dart` 在 PowerShell
里**不递归**，不能用来判断「是否还有遗留」。

| 通道 | 结果 |
|---|---|
| `showSnackBar(` / `SnackBar(` | 0 |
| `CircularProgressIndicator(` | 0（Adapter 内部改用 vendored `LoadingIndicator`） |
| `RefreshIndicator(` | 1，仅 `lib/ui/expressive/expressive_refresh.dart` |
| `showModalBottomSheet<` | 4，均为有意例外：Adapter 的不可消失兜底、QR 右侧锚定、播放器锚定面板、订阅成功全屏 |
| 页面里的 `FilledButton` / `TextButton` / `OutlinedButton` / `ChoiceChip` | 0（`lib/ui/{button,card,dialog,input,list,scaffold}.dart` 是 vendored 基础件本体，不算页面） |
| `third_party/bunpod/**` 反向依赖 `m3_catvod` | 0（上游源码逐字保留） |

## 3. 页面迁移状态

| 模块 | 状态 | 说明 |
|---|---|---|
| 点播源 / 搜索 / 记录 | 完成 | 第一批 |
| 发现 / 我的 | 完成 | 第二、三批 |
| 云盘登录 / QR Drawer | 完成（扫码成功路径 NOT TESTED） | 第三批，Quark 原生 Drawer 保留 |
| 订阅源 | 局部（页面入口需清空订阅才能进入） | 第四批 |
| 设置与主题 | 完成 | 第六批 |
| 集数抽屉 / 播出日历 | 完成 | 第七批 |
| Snack / Sheet / Refresh / 播放器时间轴 | 完成 | 全链路收敛 |
| 公司 / 人物 / 合集 / 资料库 / 直播 / 收藏 / 追更 / 播放器错误与缓冲 | 完成（本轮批量收尾） | 27 文件 62 处 |

## 4. 已知缺口

- 五姿态（半折叠竖/横、展开竖/横、外屏）本轮未逐姿态截图；物理折叠仍需手动。
- 减少动效（系统"移除动画"）只做了代码级尊重与单测，未在真机开关验证。
- 播放器「更多设置」面板与 QR 抽屉属有意保留的 Material 锚定面板（各有理由，见上表）。
