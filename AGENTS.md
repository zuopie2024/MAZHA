# AGENTS.md — MAZHA 项目规则（含 UI 设计方法论接入）

> 本文件是 DeepSeek Harness / 任意编码 Agent 在本仓库工作的**项目级规则入口**。
> 它不替代 `docs/` 下的规范，只负责"什么时候读哪一份、什么不允许做"。

## 0. 仓库速览

- Flutter 应用（Dart 330 文件 / 生产 309），Android 目标：Samsung W25 折叠屏（外屏 368.8×905.1dp，内屏 707.0×822.9dp）。
- 主题与组件来源：`lib/theme/**`（主题装配）+ `lib/ui/**`（vendored 组件库，iOS 27 / FlClash 血统 + 品牌层）。
- 开发原型（不参与发布）：`lib/dev/**`（`player_studio`、`player_proto`、`fold_probe`）。

## 1. UI / UX 任务的强制读取顺序

任何涉及界面、样式、动效、布局、图标的请求，**先读规范，再动代码**：

| 步骤 | 读取文件 |
|---|---|
| 1 | `docs/design-system/MAZHA_DESIGN_PRINCIPLES.md`（决策顺序） |
| 2 | `docs/design-system/MAZHA_M3_ADAPTATION.md`（M3 映射 + 偏离登记） |
| 3 | `docs/design-system/MAZHA_DESIGN_TOKENS.md`（**唯一 Token 权威**） |
| 4 | 按需：`MAZHA_ADAPTIVE_LAYOUT.md` / `MAZHA_COMPONENT_RULES.md` / `MAZHA_MOTION_LANGUAGE.md` / `MAZHA_ACCESSIBILITY.md` |
| 5 | 交付前：`docs/design-system/MAZHA_UI_REVIEW_CHECKLIST.md` 逐项打勾 |

需要 M3 原始依据时读 vendored 技能：`docs/design-system/vendor/material-design-3-ui-skill/SKILL.md` 与其 `references/`（v1.1.1，MIT）。

## 2. 硬约束（违反即返工）

1. **不得**把 Jetpack Compose API 搬进 Flutter；只借语义，不借类型名。
2. **不得**使用默认 Material 紫 `#6750A4` 当品牌色。
3. 颜色/形状/字阶/间距/时长必须来自 `MAZHA_DESIGN_TOKENS.md` 登记项；新增裸值必须同步登记。
4. **不得**用大圆角 + 阴影 + Material Symbols 冒充"M3 化"（详见 vendor `references/anti-patterns.md`）。
5. 折叠屏判定**只能**用窗口尺寸 + 宽高比 + 折叠状态；禁用 `displayId`、刷新率、`modeId`、机型字符串。
6. 交互目标 ≥48×48dp；图标按钮必须有 `Semantics` 标签。
7. 偏离 M3 必须写进 `MAZHA_M3_ADAPTATION.md` §3 偏离登记表（ID / 理由 / 复核条件）。
8. 结论只用 `PASS / PARTIAL / BLOCKED / NOT TESTED / UI_ONLY / CORE_ONLY`；静态截图不得冒充动效或真机验收。
9. 不修改与本任务无关的页面；不批量替换 Widget；不升级 Flutter/依赖（除非任务明确要求）。

## 3. 交付自检（每个 UI 任务）

1. `MAZHA_UI_REVIEW_CHECKLIST.md` 八维打分 ≥14/16，且"组件语义/状态与反馈/无障碍"无 0 分项。
2. `flutter analyze lib --no-pub` 无 error。
3. 相关测试通过；界面改动至少补一条 widget 测试。
4. 真机证据注明：窗口尺寸、方向、折叠状态、刷新率采样（如有）、采样时间。
5. `git status` 干净；保护目录（`lib/ui/player`、`lib/theme`、`pubspec.yaml`、`android/catvod`、`spider`）diff 需在交付说明中逐条解释。

## 4. 目录约定

```
docs/design-system/                      # 设计方法论（本规则的主文档）
  MAZHA_DESIGN_PRINCIPLES.md
  MAZHA_M3_ADAPTATION.md
  MAZHA_DESIGN_TOKENS.md
  MAZHA_ADAPTIVE_LAYOUT.md
  MAZHA_COMPONENT_RULES.md
  MAZHA_MOTION_LANGUAGE.md
  MAZHA_ACCESSIBILITY.md
  MAZHA_UI_REVIEW_CHECKLIST.md
  MAZHA_DESIGN_AUDIT_2026-11-26.md
  vendor/material-design-3-ui-skill/     # 原始技能快照（MIT，含 LICENSE）
docs/design/                             # 既有品牌层文档（M3E 气质、资产盘点）
docs/evidence/                           # 真机截图与日志证据
```

## 5. 与既有工程约定的关系

- `lib/ui/surface.dart` 注释里提到的 `.agents/surfaces.md` **当前不存在**（审计 G-15，见审计报告 §2.6 说明）：表面层级以 `docs/design-system/MAZHA_DESIGN_TOKENS.md` §7 为准。
- 商业/播放内核相关的规则不在此文件；以仓库既有说明为准。

## 6. Skill 接入方式说明（诚实声明）

- 上游仓库 `skydashnet/material-design-3-ui-skill` 是 **Agent Skill 格式**（`SKILL.md` + `references/` + 安装脚本）。
- 本环境（DeepSeek Harness）**没有**验证过其原生 skill 安装流程（`install.sh` / `install.ps1` 面向 Claude Code 等目录结构）。
- 因此采取**项目规则接入**：原始文件整体 vendored 进 `docs/design-system/vendor/`，由本 `AGENTS.md` 规定读取顺序与硬约束。这样任何 Agent（含无 skill 机制的环境）都能读到同一份规则。
- 若后续 Harness 支持原生 skill 目录，可直接把 `vendor/material-design-3-ui-skill/` 挂到其 skills 路径，无需改动文档。
