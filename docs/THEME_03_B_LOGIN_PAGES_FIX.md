# THEME-03-B · 网盘登录两页主题栈统一

- 起点 HEAD：`a1dfc14`（THEME-03-A 验收）
- 本阶段代码提交：`7c83da7`
- 范围：仅 `lib/ui/pan/pan_login_view.dart`、`lib/ui/pan/pan_web_login_view.dart`
- 未触碰：`theme_style.dart`、`grip_scope.dart`、`fold_test_page.dart`、`app.dart`、`app_providers.dart`、`context.dart`、Quark 授权与 OAuth、颜色 token、ThemeMode、ThemeCrossFade、其他页面

---

## 一、实施前检查结论

| 检查项 | pan_login_view.dart | pan_web_login_view.dart |
| --- | --- | --- |
| 当前 Material import | `package:flutter/material.dart`（第 4 行） | `package:flutter/material.dart`（第 3 行） |
| 其他主题相关 import | `flutter/services.dart`（无）、`qr`、`shared_preferences` | `flutter/services.dart`、`webview_flutter` |
| 使用的 Material API | `Scaffold`/`AppBar`/`Text`/`FilledButton`/`Card`/`Divider`/`Theme.of`/`ProgressIndicator` 等标准组件 | `Scaffold`/`IconButton`/`WebViewWidget` 外壳、`Theme.of` |
| material_ui 是否完整导出 | **是**（替换后零编译错误，无需 `show`） | **是**（同上） |
| 同名类型/扩展冲突 | 无（`flutter/services.dart` 保留，与 material_ui 不冲突） | 无 |
| 是否可直接替换 | **可以**，仅改 1 行 import | **可以**，仅改 1 行 import |

## 二、逐项差异

```diff
# lib/ui/pan/pan_login_view.dart:4
- import 'package:flutter/material.dart';
+ import 'package:material_ui/material_ui.dart';

# lib/ui/pan/pan_web_login_view.dart:3
- import 'package:flutter/material.dart';
+ import 'package:material_ui/material_ui.dart';
```

`git diff --stat`：2 files changed, 3 insertions(+), 3 deletions(-)（`pan_login_view.dart` 因空行归位算 4 ++--，实际语义改动仍是 1 行 import）。

替换后两文件均**不再 import `package:flutter/material.dart`**，`Theme.of(context)` 只可能解析到 material_ui 的 `Theme`，Flutter SDK 的回退路径消失。未新增任何第二套 Theme/MaterialApp。

## 三、静态检查

| 检查 | 结果 |
| --- | --- |
| `flutter analyze lib/ui/pan/pan_login_view.dart lib/ui/pan/pan_web_login_view.dart` | **4 issues** —— 与基线**完全相同**（stash 后同命令亦为 4） |
| 新增 error | **0** |
| 全仓 analyze | 与 THEME-03-A 基线 210 同级，未新增 error（本阶段仅 2 行 import，无类型/API 变化） |

## 四、构建

```
flutter build apk --release --split-per-abi      # 退出码 0
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
16,923,571 B
SHA-256 BCFF2E6BFE38E99A42CF263DF24D93763CC760343B955B0EE513F6806E2DCE8F
```

安装：`adb install -r` → `Success`（覆盖安装，未清数据、未退出账号）。该 APK 与本阶段代码提交 `7c83da7` 一一对应，未与任何旧构建混用。

## 五、真机检查结论：**NOT_TESTED（页面不可达）**

关键事实：**这两个页面在全仓没有任何引用点**。

```
grep "PanLoginView(|PanWebLoginView("  →  0 命中
grep "pan_login_view.dart|pan_web_login_view.dart"  →  0 命中（除文件自身）
```

- `class PanLoginView`（`pan_login_view.dart:19`）、`class PanWebLoginView`（`pan_web_login_view.dart:18`）**没有被任何文件 import，也没有任何 Navigator.push 指向它们**。
- 因此设备上**无法进入**这两个页面。按任务要求「不要人为增加测试 UI」，本轮未做任何入口注入。

据此，四项真机项全部标记 **NOT_TESTED**，不做臆测：

| 项目 | 结果 | 说明 |
| --- | --- | --- |
| 浅色冷启动（两页） | NOT_TESTED | 无入口 |
| 深色冷启动（两页） | NOT_TESTED | 无入口 |
| 深色切浅色（两页打开态） | NOT_TESTED | 无入口 |
| 浅色切深色（两页打开态） | NOT_TESTED | 无入口 |
| 三项 brightness 一致 | NOT_TESTED | 无法在该页面内取数 |
| 背景/文字/输入框/按钮/弹窗 | NOT_TESTED | 组件存在性已在源码确认，但运行态不可达 |
| 关闭后页面状态 | NOT_TESTED | 无关闭路径可触发 |

**风险判断**：正因两页是死代码，本次改动**对用户可见界面零影响**；风险仅为「若将来接线启用，取色将是正确的 dark/light，而不是恒定浅色」。

## 六、PASS / FAIL / BLOCKED / NOT_TESTED

| 项目 | 结论 |
| --- | --- |
| import 来源核实 | **PASS** |
| material_ui API 完整性 | **PASS** |
| 无命名冲突 | **PASS** |
| 静态检查无新增 error | **PASS** |
| Release 构建 | **PASS** |
| 两页不再走 Flutter SDK Theme | **PASS**（源码级：已无该 import） |
| 真机四项主题验证 | **NOT_TESTED**（无导航入口） |
| 业务回归 | **N/A / 未触发**（无入口，且未改业务代码） |
| 编译失败 / 主题值不一致 | 未出现（故不构成 FAIL/BLOCKED 触发条件） |

## 七、其余待办（不在本阶段范围）

- `lib/theme/theme_style.dart`：需先做引用审计（可能被全局引用）
- `lib/ui/grip/grip_scope.dart`：影响面最大，单独一批并全页面回归
- `lib/dev/fold_probe/fold_test_page.dart`：调试页，可最后或标注不修

## 八、状态

- 代码提交：`7c83da7`
- 本文档提交：见 `git log`（docs）
- 工作区：clean
- 临时探针：**未添加**（页面不可达，加探针无意义）
- 系统主题：保持浅色

结论：代码层 **PASS**，真机层 **NOT_TESTED（页面死代码、无入口）**。等待审核，不自动进入 THEME-03-C。
