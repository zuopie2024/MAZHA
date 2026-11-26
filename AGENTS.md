# AGENTS.md — MAZHA 项目规则（含 UI 设计方法论接入）

> 本文件是 DeepSeek Harness / 任意编码 Agent 在本仓库工作的**项目级规则入口**。
> 它不替代 `docs/` 下的规范，只负责"什么时候读哪一份、什么不允许做"。

## 0. 仓库速览

- Flutter 应用（Dart 330 文件 / 生产 309）；当前测试机为 **Samsung Galaxy Z Fold6**（`ro.product.model = SM-W9025`，Android 15，420dpi / 2.625）：内屏 `1856×2160 px = 707.0×822.9 dp`，外屏 `968×2376 px = 368.8×905.1 dp`。
- **这些数字只是样本记录**（详见 `docs/design-system/MAZHA_DEVICE_REFERENCE.md`），**不是**布局输入，也不许写进生产代码分支。
- 主题与组件来源：`lib/theme/**`（主题装配）+ `lib/ui/**`（vendored 组件库，iOS 27 / FlClash 血统 + 品牌层）。
- 开发原型（不参与发布）：`lib/dev/**`（`player_studio`、`player_proto`、`fold_probe`）。

## 1. UI / UX 任务的强制读取顺序（渐进式，不必全读）

任何涉及界面、样式、动效、布局、图标的请求，**先读规范，再动代码**：

| 步骤 | 读取文件 | 何时必读 |
|---|---|---|
| 1 | `docs/design-system/MAZHA_DESIGN_PRINCIPLES.md`（决策顺序 + 产品气质） | 任何 UI 任务 |
| 2 | `docs/design-system/MAZHA_M3_ADAPTATION.md`（M3 → Flutter 映射 + 偏离登记） | 任何 UI 任务 |
| 3 | `docs/design-system/MAZHA_DESIGN_TOKENS.md`（**唯一 Token 权威**） | 任何 UI 任务 |
| 4 | `MAZHA_ADAPTIVE_LAYOUT.md` | 涉及布局、断点、折叠屏、分屏、横竖屏 |
| 5 | `MAZHA_COMPONENT_RULES.md` | 新增/替换组件、对话框、抽屉、列表、状态 |
| 6 | `MAZHA_MOTION_LANGUAGE.md` | 动效、转场、按压/焦点反馈 |
| 7 | `MAZHA_ACCESSIBILITY.md` | 交互控件、语义标签、字号缩放 |
| 8 | `MAZHA_VIEWPORT_HARNESS.md` | 需要多尺寸验证、模拟视口、写回归用例 |
| 9 | `MAZHA_DEVICE_REFERENCE.md` | 需要在报告里写"当前设备实测参数" |
| 10 | `MAZHA_UI_REVIEW_CHECKLIST.md` | **交付前**逐项打勾 |

需要 M3 原始依据时读 vendored 技能：`docs/design-system/vendor/material-design-3-ui-skill/SKILL.md` 与其 `references/`（v1.1.1，MIT）。`references/` 按主题单篇引用，不要整目录灌进上下文。

## 2. UI 任务的十步工作流（缺一步即返工）

1. 明确页面任务与信息层级（用户来干什么、第一眼看到什么）。
2. 对照 `MAZHA_DESIGN_PRINCIPLES.md`：是否符合 Cinema × Expressive，而不是通用模板。
3. 选择组件语义（`component-selection`：动作 / 选择 / 容器 / 输入 / 反馈 / 导航），**不按外观选组件**。
4. 取 Token（颜色、形状、字阶、间距、时长）——全部来自 `MAZHA_DESIGN_TOKENS.md`。
5. 决定当前窗口策略：`LayoutBuilder` 约束 + insets + 折叠/铰链 → 栏数与密度（`MAZHA_ADAPTIVE_LAYOUT.md`）。
6. 定义完整交互状态：默认 / 按下 / 聚焦 / 选中 / 禁用（含禁用原因）/ 加载 / 空 / 错误。
7. 实现视觉与动效（动效必须解释状态变化，不是装饰）。
8. 无障碍：命中区 ≥48×48dp、语义标签、对比度、字号缩放、减少动效偏好。
9. 多窗口尺寸自检：至少 3 组宽度 + 1 组"宽且矮"，用视口实验台或真机分屏。
10. 真机验收 + 评审清单打分（八维 ≥14/16，组件语义 / 状态与反馈 / 无障碍不得 0 分）。

## 3. 硬约束（违反即返工）

1. **不得**把 Jetpack Compose API 搬进 Flutter；只借语义，不借类型名（`Scaffold`/`Card`/`FilledButton` 等映射见 `MAZHA_M3_ADAPTATION.md`）。
2. **不得**使用默认 Material 紫 `#6750A4` 当品牌色。
3. 颜色/形状/字阶/间距/时长必须来自 `MAZHA_DESIGN_TOKENS.md` 登记项；新增裸值必须同步登记。
4. **不得**用大圆角 + 阴影 + Material Symbols 冒充"M3 化"（详见 vendor `references/anti-patterns.md`）。
5. 布局判定**只能**用：当前窗口可用尺寸、宽高比、高度档、折叠/铰链状态；禁用 `displayId`、刷新率、`modeId`、机型字符串、固定 dp 匹配。
6. **不得**把某台设备（含 Fold6）的分辨率/dp 写成全局设计尺寸；新增页面不得出现 `if (width == 905.1)` 这类分支。
7. 交互目标 ≥48×48dp；图标按钮必须有 `Semantics` 标签。
8. 偏离 M3 必须写进 `MAZHA_M3_ADAPTATION.md` §3 偏离登记表（ID / 理由 / 复核条件）。
9. 结论只用 `PASS / PARTIAL / BLOCKED / NOT TESTED / UI_ONLY / CORE_ONLY`；静态截图不得冒充动效或真机验收；模拟视口截图不得冒充真机。
10. 不修改与本任务无关的页面；不批量替换 Widget；不升级 Flutter/依赖（除非任务明确要求）。

## 4. 交付自检（每个 UI 任务）

1. `MAZHA_UI_REVIEW_CHECKLIST.md` 八维打分 ≥14/16，且"组件语义/状态与反馈/无障碍"无 0 分项。
2. `flutter analyze lib --no-pub` 无 error。
3. 相关测试通过；界面改动至少补一条 widget 测试。
4. 真机证据注明：**窗口尺寸（dp）、方向、折叠状态、insets、刷新率采样（如有）与采样时间**；不得只写 displayId。
5. `git status` 干净；保护目录（`lib/ui/player`、`lib/theme`、`pubspec.yaml`、`android/catvod`、`spider`）diff 需在交付说明中逐条解释。

## 5. 目录约定

```
docs/design-system/                      # 设计方法论（本规则的主文档）
  MAZHA_DESIGN_PRINCIPLES.md
  MAZHA_M3_ADAPTATION.md
  MAZHA_DESIGN_TOKENS.md
  MAZHA_ADAPTIVE_LAYOUT.md               # 三层维度 + 内容驱动断点（自适应唯一权威）
  MAZHA_COMPONENT_RULES.md
  MAZHA_MOTION_LANGUAGE.md
  MAZHA_ACCESSIBILITY.md
  MAZHA_UI_REVIEW_CHECKLIST.md
  MAZHA_VIEWPORT_HARNESS.md              # 任意尺寸模拟视口（开发工具规范）
  MAZHA_DEVICE_REFERENCE.md              # 当前测试设备样本记录（非标准）
  MAZHA_DESIGN_AUDIT_2026-11-26.md       # 全项目只读审计 + 差距矩阵
  vendor/material-design-3-ui-skill/     # 原始技能快照（MIT，含 LICENSE + VERSION.md）
docs/design/                             # 既有品牌层文档（M3E 气质、资产盘点）
docs/evidence/                           # 真机截图与日志证据
```

## 6. 与既有工程约定的关系

- `lib/ui/surface.dart` 注释里提到的 `.agents/surfaces.md` **当前不存在**（审计 G-15）：表面层级以 `docs/design-system/MAZHA_DESIGN_TOKENS.md` §7 为准。
- `lib/dev/player_studio/viewport_profile.dart` 的 `resolveViewport()` 是**开发工具**的预设标签器（按参考尺寸 ±24dp 匹配），**不得**被生产页面用来决定布局（见 `MAZHA_ADAPTIVE_LAYOUT.md` §6）。
- 商业/播放内核相关的规则不在此文件；以仓库既有说明为准。

## 7. 这份规则是怎么被真正加载的（不是"写了就算接好"）

DeepSeek Harness 的项目指令由 `@deepseek-ai/dsh-agent-instructions` 负责发现与注入：

| 机制 | 事实 | 出处 |
|---|---|---|
| 候选文件名 | `AGENTS.md`、`CLAUDE.md`，局部覆盖 `AGENTS.local.md`、`CLAUDE.local.md` | `DEFAULT_INSTRUCTION_FILE_CANDIDATES` / `DEFAULT_LOCAL_INSTRUCTION_FILE_CANDIDATES` |
| 用户全局 | `<agentsHome>/AGENTS.md` 优先 | `USER_GLOBAL_FILE = "AGENTS.md"` |
| 项目根 | 从 cwd 向上找含 `projectRootMarkers`（如 `.git`）的目录 | `findProjectRoot` + `ancestorChain(projectRoot, cwd)` |
| **子目录（关键）** | 触达某子目录下的文件时，该子目录的 `AGENTS.md` 会在"嵌套发现"阶段被加入 | `descendantDirsBetween()` + `allExistingInstructionFiles()` |
| 预算 | 注入内容有 `maxBytes` 上限，超预算会截断并给出 marker | `renderInstructionContext(files, maxBytes, style)` |

对本仓库的含义：

1. 本文件位于 `M3CatVod/`（cwd `ANDMD3` 的子目录），因此它是**嵌套规则**：只有任务真的碰到 `M3CatVod/**` 的文件时才会被注入——这正是我们想要的"按需加载"，避免无关任务背上全部 UI 规范。
2. 若希望某个任务无条件加载，可把副本放到 `ANDMD3/AGENTS.md`（cwd 根）；不建议，会把设计规范压给非 UI 任务。
3. **验证方法**（每轮可复现）：让 Agent 在 `M3CatVod/` 下读一个文件并回答"你的项目规则要求 UI 任务先读哪三份文档"；若答出第 1 节的三份文件与硬约束编号，说明注入生效。仅看到文件存在不算接入成功。
4. **本轮实测验证（2026-11-26，可复现）**：本文件被修改保存后，Harness 在同一会话内立即推送了 `system-reminder: Updated instructions from: M3CatVod\AGENTS.md`，并附上完整新内容——证明它确实参与当前会话的指令注入，而不是躺在磁盘上的文档。若要再次验证：改本文件任意一行 → 观察是否收到同类 reminder；或在 `M3CatVod/` 下起新会话，问"UI 任务先读哪三份文档"，答出 §1 的 1–3 即生效。

## 8. Skill 接入方式说明（诚实声明）

- 上游仓库 `skydashnet/material-design-3-ui-skill` 是 **Agent Skill 格式**（`SKILL.md` + `references/` + 安装脚本）。
- 本环境（DeepSeek Harness）**没有**验证过其原生 skill 安装流程（`install.sh` / `install.ps1` 面向 Claude Code 等目录结构）。
- 因此采取**项目规则接入**：原始文件整体 vendored 进 `docs/design-system/vendor/`，由本 `AGENTS.md` 规定读取顺序与硬约束。这样任何 Agent（含无 skill 机制的环境）都能读到同一份规则。
- 若后续 Harness 支持原生 skill 目录，可直接把 `vendor/material-design-3-ui-skill/` 挂到其 skills 路径，无需改动文档。
