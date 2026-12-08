# MAZHA 动效语言

> 依据：`references/motion.md`、`references/m3-expressive.md`
> 唯一来源：`lib/ui/motion.dart` 的 `AppMotion`。**禁止**在业务代码写 `Duration(milliseconds: N)`。

## 1. 动效只做四件事

1. **确认输入**：按下、切换、选中（≤120ms，用户不该等）。
2. **解释层级**：面板展开/收起、内容推入推出（280ms）。
3. **保持空间连续**：页面转场、海报到播放器的共享元素（300ms）。
4. **表达状态**：缓冲、失败、完成（有明确开始-响应-收敛）。

四件事之外的动画（装饰性呼吸、循环发光、无意义缩放）一律删除。

## 2. Token 表

| Token | 值 | 曲线 | 用途 |
|---|---|---|---|
| `AppMotion.instant` | 120ms | `standard`（easeOutCubic） | 按下反馈、开关、图标切换 |
| `AppMotion.fast` | 200ms | `standard` | 选中态、HUD 显隐、chip 切换 |
| `AppMotion.medium` | 280ms | `standard` | 展开收起、布局重排 |
| `AppMotion.transition` | 300ms | `enter`/`exit` | 页面路由、共享元素 |
| `AppMotion.dialog` | 220ms | `standard` | 弹层进出 |
| `AppMotion.spring` | — | `easeOutBack` | 仅"强调型吸附"，不得连续叠加 |
| `ExpressiveMotion.spatialFast` | 弹簧 | `MaterialSpringMotion.expressiveSpatialFast()` | 按钮按压收角、图标 morph（见 TOKENS §6.1） |
| `ExpressiveMotion.spatialDefault/Slow` | 弹簧 | 同族 | 面板/卡片展开 |
| `ExpressiveMotion.effectsFast/Default` | 弹簧 | 同族 | 颜色/透明度过渡 |


低刷新率环境（如 24Hz 采样窗口）：`fast` 是**下限**，不得再压到 60–90ms 制造"闪一下"；反馈清楚优先于顺滑。

## 3. 每类组件的动效处方

| 组件 | 进入 | 退出 | 备注 |
|---|---|---|---|
| 顶部 app bar | 淡入 200ms | 淡出 160ms | 与滚动联动时用插值，不另起动画 |
| 底部控制层 | 上滑 240ms + 淡入 200ms | 下滑 200ms | 一次显隐，不分段 |
| 手势 HUD | 淡入 120ms | 停留 600ms 后淡出 200ms | 数值变化不重启动画 |
| 面板/底部弹层 | 上推 280ms | 下收 240ms | 不得叠加第二层模态 |
| 选中态（chip/集数格） | 形状 160ms + 底色 160ms | 同 | 不得仅靠颜色 |
| 页面转场 | 共享 X 轴推进 300ms | 反向 | `pageTransitionsTheme` 已统一 |
| 加载 | 骨架微光 1200ms 循环（低对比） | — | 不用旋转 spinner 铺满屏 |

## 4. M3 Expressive 预算

M3 原文警告："If everything is expressive, nothing is emphasized."

MAZHA 每页最多两处 Expressive 时刻（清单见 `MAZHA_M3_ADAPTATION.md` §2.11）。Expressive 必须满足：

1. 强化层级（让用户更快找到主操作）；
2. 有明确起止（开始-响应-收敛），不做无限循环；
3. 减弱后（减少动效/关闭动画）界面仍然可用；
4. 不牺牲识别：按钮仍像按钮，选中仍像选中。

## 5. 减少动效（Reduced Motion）

- 读取 `MediaQuery.disableAnimationsOf(context)`（全仓已有 13 处相关判断）；
- 减少动效时：所有 `medium/transition` → 0ms 或 `instant`；`spring` 一律退化为线性；
- 语义不得依赖动画：状态变化必须同时有静态表达（颜色 + 图标 + 文案）。

## 6. 性能红线

| 红线 | 说明 |
|---|---|
| 不透明动画 | 只用 `Opacity`/`Transform`，不重建子树 |
| 列表内动画 | 长列表（选集、海报墙）禁止每项独立 controller |
| 玻璃/模糊 | `liquid_glass` 只用于少量固定区域，滚动列表内禁用实时模糊 |
| 帧预算 | 低刷新率窗口（≤30Hz）单帧 ≤33ms；连续掉帧即回退为无动画 |

## 7. 录音/录屏证据要求

- 声称"动效通过"必须有连续帧证据（`screenrecord` 或逐帧截图序列）；
- 只有静态截图时，状态写 `PARTIAL`，不得写 PASS；
- 低刷新率设备需记录：窗口尺寸、刷新率采样值、modeId、采样时间、折叠状态。

## 8. 弹簧语义（P3-2 起）

唯一入口：`lib/ui/expressive/expressive_spring_profile.dart`。

页面、组件、播放器都不再自己写 `SpringDescription.with*()` 或 `MaterialSpringMotion.*()`；
需要动效时只用四级语义之一，由 profile 给出物理参数与时长：

| 等级 | 枚举 | motor 令牌 | ratio / stiffness | 实测收敛 | 实测过冲 | 用在哪 |
|---|---|---|---|---|---|---|
| 轻量反馈 | `ExpressiveMotionTier.light` | `MaterialSpringMotion.expressiveSpatialFast()` | 0.6 / 800 | 0.417 s | 9.47% | 按钮按压、图标形变、轻量状态反馈 |
| 标准交互 | `ExpressiveMotionTier.standard` | `MaterialSpringMotion.standardSpatialFast()` | 0.9 / 1400 | 0.333 s | 0.15% | 卡片展开、控件切换、常规页面状态变化 |
| 强调交互 | `ExpressiveMotionTier.emphasis` | `MaterialSpringMotion.expressiveSpatialDefault()` | 0.8 / 380 | 0.529 s | 1.52% | Spring Sheet、弹性面板、封面形变、重要转场 |
| 沉浸转场 | `ExpressiveMotionTier.immersive` | `MaterialSpringMotion.standardSpatialDefault()` | 0.9 / 700 | 0.458 s | 0.15% | 大型页面转场、共享元素、播放器 ↔ 详情 |

实测口径：`ExpressiveSpringProfile.settleSeconds()`（240 Hz 采样 `SpringSimulation.isDone`）与
`ExpressiveSpringProfile.overshoot()`（位移峰值减 1，下限 0）。参数来源与 token 一致，新增等级必须同时改本表。

### 8.1 时长档（与 `AppMotion` 对齐）

`ExpressiveSpringProfile.duration(tier)` 在弹簧不适用（纯淡入淡出、无位移的形变）时使用：
`light`→`AppMotion.instant`(120ms)、`standard`→`AppMotion.fast`(200ms)、
`emphasis`→`AppMotion.medium`(280ms)、`immersive`→`AppMotion.transition`(300ms)。

### 8.2 Reduced Motion

`ExpressiveSpringProfile.reduceMotionOf(context)` 是**全仓唯一**的减少动效判定
（内部 `MediaQuery.maybeDisableAnimationsOf`；`ExpressiveMotionReduce.of`、
`BuildContext.disableAnimations`、`ExpressiveMotion.reduceMotionOf` 都委托它）。

减少动效时不改成 `active: false` 直接跳变，而是换成临界阻尼（ratio 1.0）+ 更高刚度：

| 等级 | 减少动效 stiffness | 实测收敛 | 实测过冲 | 兜底时长 |
|---|---|---|---|---|
| light | 2200 | 0.287 s | 0% | 120 ms |
| standard | 1800 | 0.313 s | 0% | 120 ms |
| emphasis | 1400 | 0.354 s | 0% | 200 ms |
| immersive | 1000 | 0.412 s | 0% | 200 ms |

规则：只保留一次单向到位，不弹、不来回、不位移溢出；按压仍收角（反馈不能丢）。

### 8.3 特例白名单

两类物理参数允许绕过四级语义，但必须登记在 profile 里并写明理由；新增条目要同步本表：

| 登记处 | 条目 | 为什么不能套四级 |
|---|---|---|
| `ExpressiveDockSprings` | 11 条（track / press / follow / lift / travel / jelly / settle / hover / fade / glowIn / glowOut） | Dock 是逐帧 `SpringSimulation`（需要 `SpringDescription` 而非 `Motion`），且镜片跟随、抖动、回弹是它自己的物理语言；`jelly` 是全应用唯一允许明显回弹的地方（实测过冲 25.4%、收敛 2.0 s） |
| `ExpressiveWidgetSprings` | 12 条（markSlide / markFade / alert / droplet / popupOpen / popupCorners / popupUnfold / popupFold / search / searchClose / searchMorph / sortableHandle） | 基础组件库（`lib/ui/{button,dialog,motion,popup,scaffold,sortable}.dart`）的既有手感，P3-2 只收敛入口、不重新调参；数值逐位保留 |

守卫（`test/p3_2_spring_usage_guard_test.dart`）保证：

- `MaterialSpringMotion.` 与 `SpringDescription.with*` 只允许出现在 profile；
- 页面不得直接构造 `SpringMotion(` / `MotionSequence(`；
- 减少动效判定只允许 profile 一处实现（`lib/ui/pan/` 4 处存量留 P4）；
- `active: !reduce` 这类「直接跳变」的旧写法零命中。

## 9. 九级语义触觉（P3-4）

### 9.1 为什么需要自己的一层

P3-4 审计实测：全仓曾有**两套并行入口**加 13 处裸调用——

| 位置 | 内容 | 问题 |
|---|---|---|
| `lib/common/haptics.dart` | `Haptics.tap/select/success/heavy` → `lightImpact/selectionClick/mediumImpact/heavyImpact` | 语义粗，四档 |
| `lib/ui/expressive/expressive_motion.dart` | `ExpressiveHaptics.tap/select/confirm/settle` → `selectionClick/lightImpact/mediumImpact/heavyImpact` | **同名不同义**：`tap` 在两套里映射到不同系统 API |
| 6 个文件 | 直接 `HapticFeedback.selectionClick()` / `heavyImpact()` | 绕过任何入口 |

三条必须自己做的原因：

1. Flutter 只有 6 个原始方法，表达不了「吸附」「展开」；
2. `HapticFeedback` 与 `Vibrator.vibrate()` **都不读系统「触感反馈」开关**（只有 `View.performHapticFeedback()` 会自动尊重），必须自己读 `Settings.System.HAPTIC_FEEDBACK_ENABLED`；
3. 「展开」需要「渐强 + 收尾」两段，用 `VibrationEffect` 的组合表达比连发两次 primitive 稳。

**唯一入口**：`lib/ui/expressive/expressive_haptics.dart` 的 `ExpressiveHaptics`（`abstract final class`，九个静态语义方法 + `play(level)`）。

### 9.2 九级语义

| 级 | 中文 | 触发时机 | Android（API 30+） | Flutter 兜底 | 同级间隔 |
|---|---|---|---|---|---|
| `selection` | 选择切换 | 选项落点、分段控件换档 | `PRIMITIVE_CLICK` 0.6 | `selectionClick` | 45 ms |
| `press` | 普通按压 | 点击类控件「已按下」 | `PRIMITIVE_TICK` 0.55 | `lightImpact` | 60 ms |
| `toggle` | 开关切换 | 开关 / 勾选 / 收藏变化 | `TICK` 0.5 → `CLICK` 0.45 @24 ms | `lightImpact` | 80 ms |
| `drag` | 拖动反馈 | 拖动开始、跨档位（**禁止逐帧**） | `TICK` 0.35 | `selectionClick` | 120 ms |
| `snap` | 吸附归位 | 进度条松手归位、卡槽对齐 | `CLICK` 0.8 | `mediumImpact` | 90 ms |
| `expand` | 展开折叠 | 抽屉弹出、镜片抬起、站源面板 | `SLOW_RISE` 0.6 → `CLICK` 0.55 @60 ms | `mediumImpact` | 110 ms |
| `success` | 成功完成 | 已加入收藏、已复制、已换线路 | `CLICK` 0.7 → `QUICK_RISE` 0.55 @40 ms | `mediumImpact` | 200 ms |
| `warning` | 警告受限 | 需要注意但不致命 | `THUD` 0.75 | `heavyImpact` | 300 ms |
| `error` | 失败错误 | 失败、被拒绝 | `QUICK_FALL` 0.8 → `THUD` 0.6 @70 ms | `heavyImpact` | 300 ms |

全局闸门 **24 ms**：任意两档在同一帧连发时只放行第一档。

### 9.3 平台映射与降级

| Android API | 实现 | 说明 |
|---|---|---|
| 31+ | `VibratorManager.defaultVibrator` | 多振动器设备的默认马达 |
| 30+ | `VibrationEffect.startComposition()` + `PRIMITIVE_*` | 九级用组合表达；`scale` 控制强弱 |
| 26–29 | `VibrationEffect.createOneShot(ms, amplitude)` | 有振幅控制的设备用振幅区分档位 |
| 24–25 | `vibrate(ms)`（deprecated） | 只有时长；档位退化为长短 |

四条降级与开关：

1. **用户关闭 MAZHA 触觉**（`ExpressiveHaptics.setEnabled(false)`）→ 一次不下发；
2. **系统关闭触感**（`Settings.System.HAPTIC_FEEDBACK_ENABLED = 0`，原生侧自检）→ 不震；
3. **无振动硬件**（`hasVibrator = false`，模拟器/部分平板）→ 不震，业务不受影响；
4. **通道不可用**（桌面、通道被摘）→ 回落 `FlutterFallbackHapticsPlatform`，用 `HapticFeedback` 近似九级。

`Vibrator.vibrate()` 的异常一律 `try/catch` 后返回 `false`：触觉失败绝不能影响主操作。

### 9.4 与 Reduced Motion 的关系（互不推导）

| 设置 | 视觉 | 触觉 |
|---|---|---|
| 系统「减少动态效果」 | 位移/时长收敛到临界阻尼（§7） | **不变**：仍按九级震动 |
| 系统「触感反馈」关闭 | 不变 | 不震 |
| MAZHA 触觉开关关闭 | 不变 | 不震 |

理由：减少动态是「少动、快收」，触觉是「确认已响应」。把 Reduced Motion 当成关触觉，会让无障碍用户彻底失去操作确认。`expressive_haptics.dart` 源码里**不出现** `disableAnimations` 与 `reduceMotion`，由 `test/p3_4_haptics_test.dart` 的「模块不读 disableAnimations」守住。

### 9.5 迁移映射（P3-4 实测 189 个调用点 / 63 文件）

| 旧调用 | 新调用 | 处数 |
|---|---|---|
| `Haptics.tap()` / `ExpressiveHaptics.tap()` | `ExpressiveHaptics.press()` | 48 + 2 |
| `Haptics.select()` / `ExpressiveHaptics.select()` | `ExpressiveHaptics.selection()` | 14 + 3 |
| `Haptics.success()` / `ExpressiveHaptics.confirm()` | `ExpressiveHaptics.success()` | 6 + 2 |
| `ExpressiveHaptics.settle()` | `ExpressiveHaptics.snap()` | 2 |
| `Haptics.heavy()`（站源 Dock 长按） | `ExpressiveHaptics.expand()` | 1 |
| 裸 `HapticFeedback.heavyImpact()`（镜片长按） | `ExpressiveHaptics.expand()` | 2 |
| 裸 `HapticFeedback.selectionClick()`（popup / 拖动档位） | `ExpressiveHaptics.selection()` | 5 |

### 9.6 白名单（三处，理由写死）

1. `lib/common/haptics.dart` —— `@Deprecated` 转发 shim。P9 那批**尚未提交**的播放器/关于页改动此刻仍在调 `Haptics.*`，改名会在别人工作区炸掉；P5 播放器收口时连同那批改动一起删除。
2. `FlutterFallbackHapticsPlatform` —— 原生通道缺失时的回落，只能用 `HapticFeedback`。
3. `MethodChannelHapticsPlatform` —— 全仓唯一 import `package:flutter/services.dart` 的行为（除它之外页面不得出现 `HapticFeedback.`）。

### 9.7 验证

| 项 | 结果 |
|---|---|
| `test/p3_4_haptics_test.dart` | **29 passed**（九级唯一/映射/用户开关/系统开关/无硬件/能力异常/执行异常/限流/drag 非逐帧/连点/会话销毁/Reduced Motion 解耦/五条旧调用守卫/通道 mock） |
| `flutter analyze lib --no-pub` | **0 error / 108 warning / 265 info**（与 P3-3 基线逐项持平） |
| 真机 | Fold6 `SM-W9025` / Android 15：构建装机后触发九级，`dumpsys vibrator` 与 logcat 取证见交付报告 |
| 触感本身（强弱是否「好听」） | **NOT TESTED**：只能靠人耳人手感知，日志不能代替 |

### 9.8 实现细节（真机踩出来的四条）

| 事实 | 处理 |
|---|---|
| 原生 `Vibrator.vibrate()` 需要 `android.permission.VIBRATE`；Flutter 的 `performHapticFeedback` 走 View 路径不需要，所以旧实现从没暴露这个缺口 | `android/app/src/main/AndroidManifest.xml` 补 `VIBRATE` 权限（缺它会抛 `SecurityException: enforceCallingOrSelfPermission`，日志标签 `Haptics`） |
| 测试/桌面环境没有 Flutter 引擎，未注册的 MethodChannel **既不回 null 也不抛异常、永远挂着** | `_nativeChannelUsable`：只有 `Android/iOS` 且没有 `FLUTTER_TEST` 环境变量时才用原生通道；其余一律 `FlutterFallbackHapticsPlatform`（本地 `HapticFeedback`） |
| 原生桥万一不回，触觉不能卡住界面 | `channelTimeout = 600ms`，**只对 `MethodChannelHapticsPlatform` 生效**（给本地兜底套 `.timeout()` 只会在测试里留下待触发 Timer） |
| `dumpsys vibrator_manager` 记录里 `reason: performHapticFeedback(constant=N)` 就是「走了 Flutter 兜底」的指纹；走本桥的记录没有这个 reason | 真机取证按这条判读写通了哪条路径 |

两条旧用例按新架构重写（不是删测试）：`test/p3_2_spring_profile_test.dart` 的连点用例改为断言 `m3catvod/haptics` 通道的 `perform` 次数被限流到 1–6 次；`test/p9_expressive_adapter_test.dart` 的按压用例改为断言 `press` 语义下发到原生通道。
