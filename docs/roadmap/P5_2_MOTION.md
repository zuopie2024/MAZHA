# P5-2 — Spring / Morph / 按压状态（交付文档）

> 一句话：把播放器控件层的「时长、形变、按压回弹、触觉」四处自由发挥收成**一条**参数来源，
> 并证明减少动效不是跳变、也不是原样照搬。

## 1. 基线（实测）

| 项 | 值 |
|---|---|
| HEAD | `12e5a98`（P5-1） |
| 分支 / 上游 | `main` / `origin/main a0ff32f` |
| ahead / behind | **17 / 0** |
| 工作区 | `git status --short` **23 行**（全部 P9，暂存区空） |
| P9 清单 | `C:\pt\p4\p9_manifest_before.txt` 27 条 → 26 条字节一致；`lib/ui/player/stage_v2/ref_player_stage.dart` 是**载体**（工作区保留 P9 标记，提交里只有 P5 hunk） |

## 2. 审计：四个自由发挥点

| # | 位置（改动前） | 现状 | 问题 |
|---|---|---|---|
| 1 | `lib/ui/player/stage_v2/ref_player_stage.dart:300` | `AnimatedOpacity(duration: 180ms, curve: Curves.easeOut)` | 毫秒写死，不读 profile，也不看 Reduce Motion |
| 2 | `ref_player_stage.dart:617` | `AnimatedSwitcher(duration: ExpressiveTokens.durationFast, …)` + 缩放 0.86 | 时长走的是「token 快捷值」而不是语义等级；减少动效下**照样缩放** |
| 3 | `ref_progress.dart:86/88` | 直接调两个触觉捷径，返回的 Future 丢弃 | 双入口、写死切档、禁用态也发 |
| 4 | `ref_progress.dart:149` | `ExpressiveSpringValue(value: _dragging ? 1 : 0)` | 本身已接 profile（正确），但没有任何测试钉住「按下 → 1、松手 → 0、减少动效仍到达」 |

`lib/ui/player/widgets/player_stage.dart:736` 的 `_startBoost` 触觉在 **P9 保护域**内，本轮不动（见 §7）。

## 3. 改动

### 3.1 唯一时长入口

`lib/ui/expressive/expressive_spring_profile.dart` 新增：

```dart
static Duration durationFor(
  BuildContext context, {
  ExpressiveMotionTier tier = ExpressiveMotionTier.light,
}) => reduceMotionOf(context) ? reducedDuration(tier) : duration(tier);
```

它回答的是「**当前上下文**这个组件该动多久」，而不是「light 档多长」——后者已有 `duration(tier)`，
前者缺的是「把 `MediaQuery.disableAnimations` 也算进来」。减少动效走 `reducedDuration`
（120ms / 200ms 档），**不是 0**：跳变会让用户怀疑手势没被识别，这与仓里既有的
`motionFor()` 注释是同一个理由。

### 3.2 播放器控件层

| 位置 | 改动 |
|---|---|
| `ref_player_stage.dart:298` | `duration: ExpressiveSpringProfile.durationFor(context, tier: standard)`（正常 200ms / 减少 120ms，替换写死的 180ms） |
| `ref_player_stage.dart:616` | `duration: durationFor(context)`；曲线改 `AppMotion.enter` / `AppMotion.exit`（登记过的进出场曲线） |
| `ref_player_stage.dart:620` | `transitionBuilder` 里判 `reduceMotionOf(context)`：减少动效只保留 `FadeTransition`，**不再 ScaleTransition** |

### 3.3 进度条

`ref_progress.dart`：

- 触觉收成**一个出口** `_hapticFor`：`ExpressiveHaptics.play(edge ? snap : selection)`，
  `unawaited(...)` 显式丢弃；`if (!widget.enabled) return;` —— 禁用态不再发。
- 语义保留（两端 snap / 刻度内 selection），跨刻度去重仍由 `_lastTick` 保证。

## 4. 文件与规模

| 文件 | 变更 |
|---|---|
| `lib/ui/expressive/expressive_spring_profile.dart` | +13 |
| `lib/ui/player/stage_v2/ref_player_stage.dart` | +21 / −9（并删除因改动失效的 `expressive_tokens.dart` 导入） |
| `lib/ui/player/stage_v2/ref_progress.dart` | +14 / −9 |
| `test/p5_2_motion_test.dart` | 新增 459 行 / 17 条 |

## 5. 测试

`flutter test test/p5_2_motion_test.dart` → **17 passed**：

1. `durationFor`：正常 light=120ms、standard=200ms（AppMotion 令牌相等断言）。
2. `durationFor`：减少动效 light/standard=120ms、emphasis=200ms，且 standard **不等于** 200ms 原值。
3. 控制层 `AnimatedOpacity.duration` == standard 时长，且**不存在**任何 180ms。
4. 减少动效下控制层 == `reducedDuration(standard)`。
5. `AnimatedSwitcher.duration` == light 时长；进出场曲线 == `AppMotion.enter/exit`。
6. 正常动效形变含 `ScaleTransition`（0.86 → 1）。
7. 减少动效形变**不含** `ScaleTransition`，仍有 `FadeTransition`。
8. 拖动跨三刻度只发三次（并断言「按下本身不成立拖动、故不发」这一真实手势语义）。
9. 拖到最左/最右分别按 snap 收束（`['snap','selection','snap']`）。
10. 同一刻度内反复移动不重发（只 1 次）。
11. 禁用态零触觉、零 seek。
12. 点击最左端只发一次 snap。
13. grab 弹簧：按下 → 1、松手 → 0（容差 0.02）。
14. 减少动效下 grab 仍能到 1 与回到 0（临界阻尼，不是跳变也不是不动）。
15–17. 三条反向守卫：播放器层不得再写死 180ms / `durationFast`，必须走 `durationFor(`；
进度条不得出现触觉捷径调用、必须有 `unawaited(`；各播放器文件不得自建 `static Duration durationFor`。

连带回归：`p5_1_icon_button_test` + `ref_player_ui_test` + `p4_2_sheet_state` +
`p4_6_global_integration` + `p4_button_geometry` + `p4_3_chip`（7 文件）= **135 passed**。

全量：`flutter test --concurrency=1` = **2386 passed / 9 skipped / 0 failed**（P5-1 基线 2369 +
本轮新增 17 条；`PATH` 必须包含 `flutter_js-0.8.7\windows\shared`，否则 `p4_host_dsl_test` 30 条失败——
那是 JS 引擎 dylib 找不到，不是代码问题）。

P9 收敛守卫 `test/p9_bunpod_convergence_test.dart` 同步更新（不是放宽）：原先断言
「图标切换用令牌时长」= `ExpressiveTokens.durationFast` 存在；P5-2 之后正确契约是
「走 `ExpressiveSpringProfile.durationFor(`、不再直接用某一档令牌、不再写裸 180ms」，
三条断言一增一减一增，合跑 `p9_bunpod_convergence` + `p9_legacy_scan` = **17 passed**。

## 6. 静态分析

`flutter analyze lib test --no-pub` → **507 issues / 0 error**（与 P5-1 基线逐项持平；中途因新测试
引入 3 条 lint 已清零：多余 import、多余 const ×3、`prefer_is_empty`）。

## 7. P9 保护与例外

- `lib/ui/player/stage_v2/ref_player_stage.dart` 是 P9 载体：用 `difflib` 只把 P5-2 的 hunk
  `git apply --cached --recount` 进索引；索引内无 P9 标记（`ScrubPreviewBubble`、`scrubFrame`、
  `ValueListenableBuilder<ScrubPreviewFrame?>`、`clipBehavior: Clip.none`、`barLeft`），工作区保留 P9。
- `lib/ui/player/widgets/player_stage.dart:736` 的 `_startBoost` 触觉：**在 P9 保护域内，未动**。
  它属于旧暂停层（与 `ref_player_stage` 并行存在），P5-6 删除死代码时一并处理。

## 8. 未解决

- `ref_player_stage.dart` 的 `../controller/player_facade.dart` 未用导入是 P9 遗留（P5-1 已记录），
  不在本轮范围。
- `expressive_spring_profile.dart:1` 的 `unnecessary_import`（`flutter/animation.dart`）为存量，
  与 P5-2 无关，未动。

## 9. 构建与真机（Fold6，SM-W9025 / Android 15 / 内屏 1856×2160）

- APK **2437** = `40,445,728 B` / SHA-256 `58ADFC209CAB0DA4BA10BBE22AC62EFF3481DA88183999EF778B74DA01DEBF8E`
  （`versionCode=2437`，`adb install -r` 成功）。
- 证据（`docs/evidence/p5/`）：
  | 文件 | 证明了什么 |
  |---|---|
  | `p5_2_controls_2437.png` | 控制条完整可见：左上关闭、右上屏幕比例/设置、中央 10 秒回退/播放/10 秒前进、底部进度条与锁定/字幕/音频 |
  | `p5_2_morph_pause_2437.png` | 点中央播放键**之后 150ms**：图标已从 `‖` 换成 `▶`（形变终态） |
  | `p5_2_morph_paused_2437.png` | 1 秒后同一画面：图标稳定 `▶`、时间**冻结在 01:05**（真的暂停了，不是只换图标） |
  | `p5_2_reduced_motion_2437.png` | `animator_duration_scale=0 / transition_animation_scale=0` 后控制条与 `▶` 仍在（减少动效不跳变、也不丢状态） |
  | `p5_2_drag_grab_2437.png` | 拖动进度条过程中的一帧：控制条正在淡出（`AnimatedOpacity` 走 `durationFor` 的 200ms 档），时间随拖动到 01:06 |
  | `p5_2_vibrator_2437.txt` | `dumpsys vibrator_manager` 原文：拖动跨刻度时 `Primitive=TICK(scale=0.55)`、`reason: null`（原生通道、单次），`CLICK(scale=0.60)` 为按钮按压 |
- 真机结论：**形变与时长在真机上按 P5-2 的契约工作**（终态 + 时间冻结 + 拖动淡出 + 触觉单次）。
  曲线/缩放是否**逐帧**符合弹簧参数，静态截图无法证明——那部分由 §5 的 17 条单测钉住参数与结构。

## 10. NOT TESTED

- 真机逐帧测量 `AnimatedSwitcher` 形变（静态截图无法证明动画曲线；单测已钉住参数与结构）。
- 触觉「每种手势各取一次」的完整矩阵：本轮只取了拖动跨刻度（TICK）与按钮按压（CLICK）两例，
  其余手势（回退/前进、锁定、字幕切换）留 P5-7 统一汇总。
- 外屏 / 半折叠下的控件层动效（P5-5 统一验收）。
