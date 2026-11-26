# MAZHA 自适应布局规范（窗口 / 折叠屏 / 平板）

> 依据：`references/adaptive-design.md`（"Design for the available window, not a guessed device category"）
> MAZHA 的落地形式：`ViewportProfile`（先由 Player Studio 验证，再提升为全站能力）

## 1. 铁律：只看窗口，不看设备身份

M3 原文：*A single physical device can cross size classes because of rotation, split screen, resizing, or folding.*

MAZHA 在 2026-11-26 的实测教训（写进规范，避免重犯）：

| 错误做法 | 后果 |
|---|---|
| 用 `displayId` 判断内外屏 | 同一台 W25 两次 `dumpsys` 读数对调（一次 `0=968×2376`，一次 `1=968×2376`），据此写的分支必然错 |
| 用刷新率判断面板 | 刷新率是**当前显示模式**属性：`1856×2160` 读到 24Hz/modeId 6，`968×2376` 读到 60Hz/modeId 10；反过来也读到过 |
| 用 `width >= 880` 判断外屏 | 外屏横屏 905.1dp、平板 900dp、内屏分屏 880dp 都会命中，误判率极高 |
| 把一次 dumpsys 记成设备常量 | 读数随模式/方向/面板变化，常量必然过期 |

**结论**：判定输入只允许 —— ① 实际可用窗口逻辑尺寸；② 宽高比；③ 尺寸区间（含容差）；④ 可用时的折叠状态（`FoldingFeature` / Android fold 状态）。**禁止** displayId、刷新率、modeId、机型字符串。

## 2. 宽度分级（M3）与 MAZHA 的补充

M3 宽度类：Compact `<600` / Medium `600–839` / Expanded `840–1199` / Large `1200–1599` / XL `≥1600`。

MAZHA 必须在 M3 分级之上加**高度维度**，因为折叠屏外屏横屏是"宽但极矮"：

| 窗口 | 尺寸（dp） | M3 宽度类 | 高度类 | MAZHA Profile |
|---|---|---|---|---|
| W25 外屏竖屏 | 368.8 × 905.1 | Compact | 高 | `outerPortraitUnsupported` |
| W25 外屏横屏 | 905.1 × 368.8 | Expanded | 极矮（<420） | `outerLandscape` |
| W25 内屏竖屏 | 707.0 × 822.9 | Medium | 高 | `innerPortrait` |
| W25 内屏横屏 | 822.9 × 707.0 | Medium | 中 | `innerLandscape` |
| 普通手机 | 360–430 宽 | Compact | 高 | `genericCompact` |
| 平板 / 桌面窗口 | ≥600 宽且高度充足 | Medium+ | 充足 | `genericExpanded` |

## 3. ViewportProfile 契约

```dart
enum ViewportProfile {
  outerLandscape, outerPortraitUnsupported,
  innerPortrait, innerLandscape,
  genericCompact, genericExpanded,
}
```

每个 Profile 管理五件事（定义见 `lib/dev/player_studio/viewport_profile.dart`）：

1. `reference`：设计参考尺寸（dp），仅作图面基准，**不作身份判据**；
2. `density`：布局密度系数；
3. `controlScale`：控件缩放（胶囊、主键）；
4. `edgePadding` / `hudInset`：安全边距与 HUD 内边距；
5. `supportsPortrait`：该视口是否提供竖屏播放器布局。

### 3.1 选择算法（唯一实现）

```
输入：Size(window)
1. landscape = width >= height
2. 若 landscape 且 |w-905.1|<=24 且 |h-368.8|<=24 → outerLandscape
3. 若 !landscape 且 |w-368.8|<=24 且 |h-905.1|<=24 → outerPortraitUnsupported
4. 若 !landscape 且 |w-707.0|<=24 且 |h-822.9|<=24 → innerPortrait
5. 若 landscape 且 |w-822.9|<=24 且 |h-707.0|<=24 → innerLandscape
6. 否则：w<600 或 h<400 → genericCompact；
          宽高比>1.7 且 h<480 → genericCompact；
          其余 → genericExpanded
```

容差 `kViewportTolerance = 24dp`：吸收系统栏、圆角安全区、窗口装饰带来的漂移。

### 3.2 使用规则

- 页面 **不得**自行写宽度阈值；一律 `resolveViewport(size)` 取 Profile。
- Profile 只决定**布局参数**，不决定业务能力（例如是否可播放、是否显示弹幕）。
- 外屏竖屏：`supportsPortrait == false` → 提示"请横屏使用"，**不新增竖屏播放器布局**。

## 4. 结构模式（M3 canonical patterns）

| 场景 | 紧凑窗口 | 展开窗口 |
|---|---|---|
| 首页/发现 | 单列海报墙 | 双列 + 支持面板（详情预览） |
| 详情页 | 全屏滚动 | 列表-详情（左侧集数/线路，右侧简介与操作） |
| 设置 | 单列分组 | 双栏（左分类、右条目），条目宽度上限 720dp |
| 播放器 | 全屏 + 覆盖控制层 | 同左（沉浸优先，**不**并排信息栏） |
| 我的 | 单列 | 双栏 |

宽屏的收益必须是"更多上下文/对比/持续导航"，不是"把手机画布拉宽"（M3 anti-patterns）。

## 5. 折叠/展开与状态保持

1. 折叠状态变化视同**窗口尺寸变化**：重新解析 Profile，重建布局，不重建页面状态。
2. 必须保持：选中项、滚动位置、输入内容、播放进度、正在打开的面板（若该面板在新窗口仍合法）。
3. 折叠瞬间不得触发"返回上一层"或关闭播放器。
4. 铰链遮挡：跨折叠线的双栏布局必须让内容避开铰链区域（`MediaQuery.displayFeatures`）。

## 6. 模拟视口（仅开发）

用途：设备展开时验证外屏布局，避免频繁折叠。

规则：
1. 入口只在 Studio/调试构建出现，**不得进入 Release**；
2. 模拟尺寸必须是 `905.1 × 368.8`（实测参考值，禁止取整）；
3. 舞台上必须有可见边界 + 标注 `SIMULATED OUTER LANDSCAPE`；
4. 退出即恢复真实窗口约束；
5. 不修改 `wm size` / 分辨率 / DPI / 刷新率 / displayId；
6. 模拟截图**不得**替代真机外屏验收。

## 7. 刷新率

- 只作**运行时采样**记录（配合 modeId、采样时间、窗口尺寸、折叠状态），用于评估动效；
- 不参与布局分类，不写死"外屏 24Hz / 内屏 60Hz"；
- 动效在低刷新率下优先"反馈清楚、响应及时"，禁连续弹簧与装饰性缩放；高刷新率下保留自然过渡；
- 没有录屏/连续帧证据时，不得宣称动效观感通过。

## 8. 验收矩阵（每次自适应改动都要跑）

| 维度 | 最少验证点 |
|---|---|
| 尺寸 | 断点下沿、断点值、断点上沿 |
| 方向 | 竖屏、横屏 |
| 形态 | 折叠、展开 |
| 输入 | 触摸；有键盘/遥控时补焦点遍历 |
| 文字 | 100%、130%、200% 缩放 |
| 系统 | 状态栏隐藏/显示、键盘弹出、手势导航区 |
