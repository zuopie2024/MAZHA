# MAZHA Expressive Adapter（Bunpod 机制落地契约）

> 本文记录 MAZHA 如何**复用 Bunpod 源码**，以及每个 Adapter 的对外契约、白名单理由与真机证据。
> 上游：`kamranbekirovyz/bunpod` @ `09b5fd6f2123fedf7bca8d131aef079d855e350f`（Apache-2.0）。
> 源码清单见 `docs/p9/BUNPOD_SOURCE_INVENTORY.md`，页面/控件矩阵见 `docs/p9/BUNPOD_SCREEN_AND_CONTROL_MATRIX.md`。

## 1. 隔离策略

| 层 | 位置 | 规则 |
|---|---|---|
| 第三方源码 | `third_party/bunpod/<pkg>`（6 个包，`lib/**` 与上游逐字一致） | 只允许改 `pubspec.yaml`（放宽 `material_ui` 到 `>=1.8.0 <2.0.0`、去 `cupertino_ui`、`expressive_shapes` 加 `meta`/`vector_math`）；不改 `lib/` |
| Adapter | `lib/ui/expressive/expressive_*.dart` | 只从这里进入业务代码；业务页面**不得**直接 `import 'package:expressive_*/...'` |
| 许可 | `third_party/bunpod/LICENSE_BUNPOD`、`NOTICE_BUNPOD`、各包自带 `LICENSE` | 六包许可不统一：shapes/loading/wavy = MIT，refresh = BSD-3-Clause（含 Flutter 派生），sheet/snack 上游**无 LICENSE 文件**（按仓库根 Apache-2.0 处理并在 NOTICE 说明） |

依赖注入方式：`pubspec.yaml` 的 6 条 `path:` 依赖，未发布到 pub，未引 Bloc / GetIt / Drift / just_audio。

## 2. Adapter 契约（13 项目标，当前 8 项已落地）

| # | Adapter | 文件 | 底层 Bunpod 源码 | 契约要点 | 状态 |
|---|---|---|---|---|---|
| 1 | 形状 | `expressive_shape.dart` | `MaterialShapeBorder` / `MaterialShapes` / `Morph` | `ExpressiveShapes.cover`（clover4Leaf）、`.focused`（cookie7Sided）、`coverBorder(t)` 用 `ShapeBorder.lerp`（`lerpTo` 是 `@protected`，外部不可用）、`pill(radius)` = `RoundedSuperellipseBorder` | PASS |
| 2 | 弹簧 | `expressive_spring.dart` | `motor` 的 `MaterialSpringMotion` / `SingleMotionBuilder` | `ExpressiveSprings.press/enter/exit/effects`；`ExpressiveSpringValue(value:, builder:(ctx,t), animateWhen:)`；减少动效时 `active=false` 直接落值 | PASS |
| 3 | 按压面 | `expressive_spring.dart` | 同 2 + `RoundedSuperellipseBorder` | `ExpressivePressSurface(restRadius:, pressedRadius:, haptic:)`：按下弹簧收角 + `Haptics.tap()` | PASS |
| 4 | 载入 | `expressive_loading.dart` | `LoadingIndicator`（7 形状 morph、650ms 循环） | `ExpressiveLoadingIndicator(size:, contained:)`；`ExpressiveSkeleton` 保留 | PASS |
| 5 | 进度 | `expressive_progress.dart` | `WavyLinearProgressIndicator` | `ExpressiveWavyProgress(value:, grab:)`：`strokeWidth 4+2·grab`、`amplitude 3·(1-grab)`、减少动效时 `waveSpeed=0`。**播放器恒传 grab=0 波幅**（参考帧是平条，且禁止波浪干扰定位） | PASS |
| 6 | 弹层 | `expressive_sheet.dart` | `showExpressiveSheet`（500/350ms 弹簧 route） | `showMazhaSheet` + `MazhaSheetSurface`（最大宽 520dp、高 0.92、top 圆角 28、抓手）；**补 `Material(type: transparency)`**（Bunpod route 无 Material 祖先，`InkWell` 会抛错）；`barrierColor` 上游写死 `Colors.black54`，暂不覆盖 | PASS |
| 7 | 轻提示 | `expressive_snack.dart` | `showExpressiveSnack`（arch pill、3 层堆叠、去重抖动） | `showMazhaSnack(context, message:, icon:, duration:)`；`ExpressiveFeedback.show/success/warning/error/info` 全部转发到这里 | PARTIAL（见 §5） |
| 8 | 下拉刷新 | `expressive_refresh.dart` | `ExpressiveRefreshIndicator` | `ExpressiveRefresh(onRefresh:, child:)` + `ExpressiveLoading` | PASS |
| 9 | 按钮 | `expressive_buttons.dart` | Bunpod `ExpressiveActionButton` 的按压形态 | `ExpressiveButton`（filled/tonal/text、loading、icon）、`ExpressiveIconButton` | PASS（沿用，未改契约） |
| 10 | 分组按钮 | 待做 | — | 相邻按钮共享容器、中点分隔 | NOT TESTED |
| 11 | 卡片 / 封面卡 | `expressive_cards.dart` | Bunpod `ExpandableCover` / `ExploreMorphCard` 的形变思路 | 目前只有静态 `ExpressiveCard`/`PosterCard`，未接形状 morph | PARTIAL |
| 12 | 触觉 | `common/haptics.dart` + `expressive_spring.dart` | Bunpod `HapticsHelper`（success/warning/error/light/medium/heavy/selection/soft/rigid） | MAZHA 侧为 `Haptics.tap/select/success/heavy` + `ExpressiveHaptics`（`select`/`settle`），**映射未覆盖全部 9 档** | PARTIAL |
| 13 | 动效令牌 | `expressive_tokens.dart` | `MaterialSpringMotion.*` | `durationInstant/Fast/Medium/Transition/Dialog` + `pressedCornerOf()` | PASS |

## 3. 全链路替换结果（本次）

| 旧通道 | 替换为 | 数量 | 白名单 |
|---|---|---|---|
| `ScaffoldMessenger…showSnackBar(SnackBar(…))` | `ExpressiveFeedback.info\|error(…)` → Bunpod pill | 16 处 / 11 文件（另手工 1 处 cascade） | `expressive_feedback.dart`、`expressive_snack.dart` |
| 裸 `showModalBottomSheet<`（内容抽屉） | `showExpressiveSheet<` | 10 个文件 | `player_stage.dart`（锚定整宽面板，尺寸由播放器决定）、`pan_qr_login_drawer.dart`（右侧锚定、0.42 遮罩，与 Bunpod 居中抽屉语义不同）、`subscription_success_sheet.dart`（不可消失、需抢占 back 键） |
| `RefreshIndicator(` | `ExpressiveRefresh(` | 3 处 | `expressive_refresh.dart` |
| 播放器 `RefProgressBar` 手绘细条 | `ExpressiveSpringValue` 驱动 grab 3→6dp + 刻度触觉 | 1 处（`ref_progress.dart` 重写） | 无（波浪在播放器恒 0） |

守卫测试 `test/p9_bunpod_convergence_test.dart` 固化以上四条通道，并断言 Adapter 必须 import vendored 包（防止"空壳适配器"）。白名单每项都在测试里写明理由。

## 4. 验证

| 项 | 命令 / 证据 | 结果 |
|---|---|---|
| 静态分析 | `flutter analyze lib --no-pub` | **0 error**（364 条存量 info/warning） |
| 全量测试 | `flutter test --concurrency=1` | **1943 passed / 9 skipped / 0 failed** |
| Adapter 单测 | `test/p9_expressive_adapter_test.dart` | 7 passed（形状插值、按压触觉、loading 真用 `LoadingIndicator`、grab 幅宽、sheet 打开、snack 文案、令牌） |
| 收敛守卫 | `test/p9_bunpod_convergence_test.dart` | 6 passed |
| 抽屉 Material 修复 | 故意先不包 `Material` 时 `detail_episode_sheet_paging_test` 抛 `No Material widget found` | 修后全绿 |
| 真机：时间轴 grab | `n2_player_idle_2401.png` vs `n6_player_grab_2401.png`，PIL 判色（x 200–1600, y 1920–2040，`r>55 ∧ r>b+10`） | 空闲 9px（≈3.4dp）/ 拖动 16px（≈6.1dp），`n7_bar_grab_zoom_2401.png` 可见拇指 |
| 真机：抽屉 | `n8_source_sheet_2401.png` | 抓手、28 圆角、`Material` 修复后行内 `InkWell` 正常 |
| 真机：轻提示 | `n10_snack_2401.png`、`n11_snack_settled_2401.png` | arch pill 与图标正确，**垂直位置待定**（§5） |

## 4.1 本轮修掉的两个真实布局缺陷（真机暴露）

1. **`ExpressiveChip` / `ExpressiveButton` 在松约束里会撑满一行**：两者都是
   `ConstrainedBox(minHeight: 48) → Center → MotionPressable`，而 `Center` 在**有界 maxWidth**
   下会横向铺满（`Align` 的 `widthFactor` 为 null）。放在 `Wrap` 里时每个 chip 独占一行、
   按钮变成整宽 —— 2403 真机在「外观 → 字体 / 配色风格」一眼可见（`s4_theme_style_2403.png`）。
   修法：`Center` → `Align(alignment: center, widthFactor: 1, heightFactor: 1)`，命中区仍 ≥48dp。
   回归测试：`test/p9_expressive_adapter_test.dart` 的「标签与按钮在 Wrap 里不会撑满一行」。
2. **未选中 chip 的 hairline 描边在 squircle 收角下几乎不可见**：1px 边被 `ShapeBorderClipper`
   裁到亚像素，真机上只剩四个角的弧线（`t3_theme_chips_2404.png`）。改为软底
   `surfaceContainerHigh`（未选中/元信息），保留选中态 `secondaryContainer`。

## 5. 已知问题与未完成

1. **轻提示垂直位置（已解释，保留观测记录）**：早期两张截图（`n10_snack_2401.png`、`n11_snack_settled_2401.png`）里 pill 出现在屏幕顶部，看起来与 `snack_stack.dart` 的 `SafeArea → Align(bottomCenter)` 矛盾。后续在 2403 用「分享/复制作品信息」复现（`t2_share_snack_2403.png`）：**Bunpod pill 正常贴在底部**，而同一帧顶部那条灰底提示是 **Android 12+ 的系统剪贴板 Toast**（同样是圆角深色条，容易被误读成我们的组件）。因此结论是：pill 锚定正确；顶部那条不是 MAZHA 的 Snack。先前那次"收藏"提示的顶部位置未能复现，登记为观测差异，不阻塞。状态：**PASS（附一次未复现观测）**。
2. **按钮分组（#10）** 未实现；**卡片形状 morph（#11）**、**触觉 9 档（#12）** 只做了部分映射。
3. `barrierColor` 无法从 Adapter 覆盖（上游写死 `Colors.black54`）；若要 0.42 遮罩需改 vendored 源码或提 issue，本次按"不改 lib"的约束保留现状并在此登记。
4. `snack`/`sheet` 两包上游无 `LICENSE` 文件，已在 `third_party/bunpod/README.md` 与 `NOTICE_BUNPOD` 说明许可来源。
