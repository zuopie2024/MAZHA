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
