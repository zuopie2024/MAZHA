# 播放器四形态与剩余时间（正式规则 + 本轮实测）

> 基线：`1275017` → 本轮实现提交 `903bd01`（形态判据 + 剩余时间）、`3a038c5`（Expressive 令牌对齐）、
> 以及详情页/组件层的 Expressive 接入（见 `docs/design/BUNPOD_EXPRESSIVE_RESEARCH.md`）。
>
> 判定输入**只有**窗口约束与折叠状态：`MediaQuery` 尺寸、方向、`displayFeatures` 铰链、
> Android 上报的物理姿态。代码里没有机型名、没有固定 dp、没有 `displayId`。

## 1. 四形态定义（本轮纠正后的口径）

| 形态 | 判定 | 视频 | 镜像倒影 | 控件布局 |
|---|---|---|---|---|
| 横屏（完整展开） | 宽 ≥ 高 且 未半折叠 | 铺满，字幕压在下沿 | **无** | 参考图 `_1_1(2).jpg`：四周浮层控件 |
| 竖屏 | 宽 < 高 且 未半折叠 | 居中 16:9，上下留黑 | **无** | 参考图 `_1_1.jpg`：整屏浮层控件 |
| 半折叠 | `posture == halfOpen`，或（姿态未知时）**横向铰链** | 上半屏，保留字幕 | **有**（实时镜像） | 参考图 `_1_1(1).jpg`：下半屏镜像 + 控件 |
| 外屏 / 小窗口 | `posture == folded` 或窗口很窄 | 铺满（横屏版式） | **无** | 与横屏同一套 |

旧实现的错误：`split = (layout == PlayerLayoutState.foldedCinema)`。
外屏因为"窗口窄"被启发式判成 `foldedCinema`，于是错误地渲染了镜像。

现在的判据在 `lib/ui/player/player_window.dart`：

```dart
bool get wantsVideoMirror {
  if (posture == PlayerPhysicalPosture.halfOpen) return true;
  // 姿态拿不到时的几何兜底：只有横向铰链把窗口上下切开才算半折叠
  if (!postureKnown && fold == FoldPresence.hinge && hingeAxis == HingeAxis.horizontal) {
    return true;
  }
  return false;
}
```

`player_stage.dart` 只用这一处判定：`final bool split = window.wantsVideoMirror;`。

## 2. 剩余时间（任务书 §4）

`lib/ui/player/stage_v2/ref_time.dart` 是唯一实现：

| 情况 | 输出 |
|---|---|
| 正常 | `-01:07:27`（有小时带小时段；无小时 `-08:55`） |
| 时长未知 / 未 ready | `--:--`（不猜数字） |
| 位置越过时长 | `-00:00` |
| 拖动进度条 | 立即用拖动位置计算（`preview`） |
| 切换集数 | `duration` 变化 → 下一帧自然重算 |

左侧仍是当前位置 `00:16`，右侧不再显示总时长。回归：`test/player_form_and_time_test.dart`（9 条）。

## 3. 控件（Cinema × Expressive）

| 区域 | 控件 | 实现 |
|---|---|---|
| 左上 | 退出 | `RefGlyphIcon(close)` + `MotionPressable`（squircle 收角） |
| 右上 | 显示模式 / 设置 | 同上，`AnimatedSwitcher` 150ms 切换图标 |
| 中央 | -15s / 播放暂停 / +15s | 手绘 glyph（无底片），`filled` 表达播放/暂停态 |
| 底部左 | 来源 Logo | 配置 `logo` 存在时显示，缺失不伪造 |
| 底部中 | 时间 + 进度条 + 剩余 | `RefProgressBar`，**唯一**动态取色处（Logo→海报→品牌色） |
| 底部右 | 锁定 / 字幕 / 音轨 | 手绘 glyph |

按压与命中区：`MotionPressable`（`restRadius = touch/2`，按下收到 `pressedRadius = 14`，
`squircle` 裁剪、`minTapTarget 48`），与 `lib/ui/expressive/expressive_motion.dart` 同源。

## 4. 真机实测（APK `2382`）

| 项 | 结果 | 证据 |
|---|---|---|
| 竖屏播放 + 控件 | PASS | `docs/evidence/expressive/e2_remaining_time_2382.png`（`00:16` / `-56:36`） |
| 剩余时间 | PASS | 同上；切窗口后 `-56:01`（`e3_…png`） |
| 小窗口/外屏类窗口**无镜像** | PASS | `e3_no_mirror_small_window_2382.png`（`wm size 968x2160`：全屏版式，无下半镜像） |
| 横屏（完整展开） | PASS | 同上（宽 2160 × 高 968 时同一版式） |
| 半折叠镜像 | PARTIAL | 组件级回归 `ref_player_ui_test.dart`「下半屏是镜像而不是纯色面板」通过；**物理半折叠未在 adb 下重现**（adb 不能把机身折成 V 形），故真机未测 |
| 暂停冻结 / 切集同步 | NOT TESTED | 需要真机在半折叠态复测 |
| Logo 取色 | NOT TESTED | 当前订阅配置 `logo` 为空，走海报/品牌色回退（见 `e2` 的粉色渐变已播段） |
| 海报取色 | PASS（观感） | `e2` / `e3` 已播段为海报主色粉，且不外溢到按钮/文字 |

## 5. 未做的（如实）

* 参考图里的 `PiP/画中画` 按钮本轮未接入（现有播放器没有画中画能力，加一个空按钮等于假功能）。
* 「来源 Logo」在无配置时留空，没有用占位图冒充。
* 半折叠下的镜像性能（内存/延迟）只有架构论证（同一 `textureId`，不新建 controller），未做长时间压测。
