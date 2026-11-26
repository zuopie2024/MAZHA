# MAZHA Design Principles

> 适用版本：Material Design 3 UI Skill **v1.1.1**（vendored，MIT，commit `82783f76de4a5b08a60421cae935cf8de7ca1ee8`，2026-10-01）
> 本文件是 MAZHA 设计方法论的第一层：**先决定做什么，再决定长什么样**。
> 上位文件：`docs/design-system/vendor/material-design-3-ui-skill/SKILL.md`

## 1. 为什么引入 M3 Skill

MAZHA 已有的 `docs/design/MAZHA_DESIGN_SYSTEM_M3E.md` 定义了 **Cinema × Expressive** 的产品气质（暖金、玻璃、大圆角、液态导航），但它回答的是"要什么感觉"，不回答"按什么顺序做决定"。

M3 Skill 补的是**决策顺序与验收纪律**：

```
用户目标 → 信息架构 → 层级 → 自适应布局 → 语义 Token
→ 组件 → 状态 → 交互 → 动效 → 无障碍 → 视觉表达
```

引入它是为了约束我们自己，不是为了把界面刷成 Google 的样子。SKILL.md 原文写得很直接：

> Create interfaces that **behave like Material Design 3**, not interfaces that merely look rounded or "Google-like".

这条与 MAZHA 现状正好互补：我们的界面已经有强烈的品牌外观，需要补的是**语义纪律**（Token 化）、**状态完备**（禁用/错误/空）、**自适应正确**（按窗口而非按设备猜）。

## 2. 三条不可让渡的产品原则

### P1 内容优先于装饰

首页/发现页的英雄区、海报墙、详情页的选集与线路，是用户真正在做的事。任何视觉手段（玻璃、发光、渐变、动效）必须回答一个问题：**它让用户更快找到想看的片吗？**

不满足就删。SKILL.md 的 anti-patterns 直接点名了我们最容易犯的三条：

- 每个区块都包圆角卡片（`lib/ui/card.dart` 的滥用）；
- 每个控件都是胶囊（播放器八项曾经的失败尝试）；
- 用 Material Symbols 冒充 M3 合规（我们用 `GlyphIcon` + 自绘 `AppGlyphs`，这一点本来就做得对）。

### P2 一套语义，两套皮

MAZHA 同时存在两套观感来源：vendored 的 `lib/ui`（iOS 27 / FlClash 血统，超椭圆连续圆角、层叠表面、iOS 字阶）与品牌层（暖金、Cinema 暗色）。二者不能各自定义颜色与形状。

规则：
- **语义角色**只有一套：`SurfaceLevel`、`AppCorner/AppRadius`、`AppTextStyle`、`AppMotion`；
- **观感差异**通过主题输入（`seedColor`、`ColorStyle`、`pureBlack`）与少数品牌 Token 表达，不允许页面里出现新的裸色值。

### P3 偏离 M3 必须写理由

允许偏离，但要留痕。每一条偏离都写进 `MAZHA_M3_ADAPTATION.md` 的"偏离登记表"，格式：

```
偏离项 | M3 标准 | MAZHA 做法 | 产品理由 | 复核条件
```

没有登记表的偏离，在 UI Review 中一律按缺陷处理（见 `MAZHA_UI_REVIEW_CHECKLIST.md` 的 D 类）。

## 3. 决策顺序（每个 UI 任务都走这七步）

1. **用户任务**：这个界面用户来干什么？只留一个主任务。
2. **信息架构**：哪些是导航、哪些是动作、哪些是内容；重复控件先合并。
3. **自适应结构**：按**可用窗口**选结构（单栏 / 列表-详情 / 支持面板），不按机型猜。
4. **语义 Token**：先选角色（`surface` / `onSurfaceVariant` / `surfaceContainerHigh`），不选十六进制。
5. **组件语义**：按行为选组件（立即生效的开关 vs 事务性保存），不按长得像选。
6. **状态**：默认/按下/聚焦/选中/禁用/加载/空/错误，逐个写清；错误必须给恢复路径。
7. **无障碍与自适应复核**：48dp 命中、对比度、语义标签、文字放大、折叠/分屏、减少动效。

顺序颠倒的典型症状：先画玻璃卡片，再想里面放什么——这是我们过去几轮播放器返工的根因。

## 4. 与既有文档的关系

| 文档 | 职责 | 是否被本文件取代 |
|---|---|---|
| `docs/design/MAZHA_DESIGN_SYSTEM_M3E.md` | 品牌气质、色彩方向、Expressive 使用边界 | 否，保留为品牌层 |
| `docs/design/MAZHA_UI_ASSET_AUDIT.md` | 视觉资产盘点 | 否，作为输入 |
| `docs/design-system/MAZHA_M3_ADAPTATION.md` | M3 原则 → MAZHA 的映射与偏离登记 | 新增 |
| `docs/design-system/MAZHA_DESIGN_TOKENS.md` | 语义 Token 的唯一清单 | 新增（**唯一权威**） |
| `docs/design-system/MAZHA_ADAPTIVE_LAYOUT.md` | 窗口分类与折叠屏规则 | 新增 |
| `docs/design-system/MAZHA_COMPONENT_RULES.md` | 组件选型与状态矩阵 | 新增 |
| `docs/design-system/MAZHA_MOTION_LANGUAGE.md` | 动效语义与时长 | 新增 |
| `docs/design-system/MAZHA_ACCESSIBILITY.md` | 无障碍基线 | 新增 |
| `docs/design-system/MAZHA_UI_REVIEW_CHECKLIST.md` | 提交前的八维打分 | 新增（**验收唯一入口**） |

## 5. 生效范围

- 生效：所有新增 UI、所有 UI 重构、所有"顺手改一下"的样式改动。
- 不生效：纯业务逻辑、解码/播放内核、数据层。
- 冲突时：本文件 > 单品页面注释 > 个人偏好。若与 SKILL.md 原文冲突，以 SKILL.md 为准并在此文件登记原因。
