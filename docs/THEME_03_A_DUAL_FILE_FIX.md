# THEME-03-A · 双文件主题栈统一验收

- 基线：THEME-02 审计 `e0e512c`
- 本阶段代码提交：`c7c313b`
- 范围：仅 `lib/ui/shell/app_shell.dart`、`lib/ui/pan/quark_tv_login_view.dart`
- 未触碰：`app.dart`、`app_providers.dart`、`lib/ui/context.dart`、ThemeMode、动态取色、ThemeCrossFade、颜色 token、其余五个混用文件、Quark OAuth/轮询/exchange/凭据、播放器/订阅源/网盘业务

---

## 一、逐项差异

两个文件各只改 1 行 import：

```diff
- import 'package:flutter/material.dart';
+ import 'package:material_ui/material_ui.dart';
```

| 文件 | 行 | 说明 |
| --- | --- | --- |
| `lib/ui/shell/app_shell.dart` | 4 | 壳层改为 material_ui 主题栈 |
| `lib/ui/pan/quark_tv_login_view.dart` | 5 | 授权卡片/面板改为 material_ui 主题栈 |

`git diff --stat`：2 files changed, 3 insertions(+), 3 deletions(-)（含 1 行空行归位，无其他改动）。

## 二、import 来源核实

1. **API 完整性**：替换后直接编译，无需任何 `show` 局部引入 —— 说明两个文件用到的 Widget / 类型 / 函数 / 扩展 material_ui 全部导出。第一次尝试时仅有我加的探针用了 `context.colorScheme`（该扩展在 `lib/ui/context.dart`，本文件未 import），删掉探针即无错误；与 material_ui 无关。
2. **无命名冲突**：`import 'package:flutter/services.dart'` 保留（`SystemChrome`/`Clipboard` 等），与 material_ui 不冲突。
3. **Theme API 唯一来源**：两文件现在都不再 import `package:flutter/material.dart`，`Theme.of(context)` 只可能解析到 material_ui 的 `Theme`，Flutter SDK 回退路径消失。
4. 反向验证：`grep "ColorScheme get colorScheme"` 全仓仅 `lib/ui/context.dart:52`（material_ui 路径），未新增第二套取色。

## 三、静态检查

| 检查 | 结果 |
| --- | --- |
| `flutter analyze lib/ui/shell/app_shell.dart lib/ui/pan/quark_tv_login_view.dart` | **7 issues found**，与基线**完全相同**（改动前 stash 后跑同一命令亦为 7，且同为那两条 `unused_import`/`unused_field` 警告） |
| 全仓 `flutter analyze` | 210 issues，与基线 210 一致；**0 个 error** |
| 新增 error | 无 |

## 四、编译

```
flutter build apk --release --split-per-abi      # 退出码 0
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
17,006,483 B
SHA-256 C5D2E1442E93BB214B4DB70CE2ED1057D1465C0E2A79277533F6596AC330B634
```

安装：`adb install -r` → `Success`（覆盖安装，**未清除数据、未退出账号**）。

## 五、真机主题验证（SM-W9025，三个 brightness 逐项核对）

探针（验收后已移除，未进入 `c7c313b`）：

- shell：`THEME03 shell br=… schemeBr=… ctxBr=…`
- card：`THEME03 card br=… schemeBr=…`

| 场景 | `Theme.of.brightness` | `colorScheme.brightness` | `context.colorScheme.brightness` | 结论 |
| --- | --- | --- | --- | --- |
| 浅色冷启动 | light | light | light | **PASS** |
| 深色冷启动 | dark | dark | dark | **PASS** |
| 运行中 深→浅 | light | light | light | **PASS** |
| 运行中 浅→深 | dark | dark | dark | **PASS** |

修复前对照（THEME-02 实测）：深色启动为 `br=light schemeBr=light ctxBr=dark` —— 三项不一致。修复后三项恒等。

截图：

- `T3_01_light_shell.png` 浅色壳层
- `T3_02_dark_shell.png` 深色壳层
- `T3_03_dark_card.png` **深色授权卡片**（修复前此处是浅紫卡片浮在深色页面上）
- `T3_04_live_light.png` 运行中切浅色（卡片保持打开）
- `T3_05_live_dark.png` 运行中切深色（卡片保持打开）

## 六、回归检查

| 项目 | 结果 |
| --- | --- |
| AppShell 页面背景 | PASS（深色下为深色底，浅色下为浅色底） |
| 导航栏（底部 pill） | PASS（深浅两态取色正常，选中态对比度正常） |
| Quark 授权卡片 | PASS（深色下为深色容器 + 浅色文字；浅色下为浅紫卡片） |
| 二维码区域 | PASS（白底二维码未被主题染色，可扫） |
| 授权按钮/关闭 X | PASS（深浅两态对比度正常，无灰底灰字） |
| 关闭授权窗口后页面状态 | PASS（未触发 logout，仍为「未登录」，页面回原 tab） |
| Quark OAuth 逻辑差异 | 无（本轮零改动业务代码；卡片仍打出 `startAuth ok`） |

## 七、未通过 / 未测试

- **未测试**：折叠屏合盖后的窄窗底部面板（本轮未合盖操作；面板代码路径 `_buildSheet` 与卡片共用同一 Theme 源，风险低但未取证）。
- **未测试**：其余五个混用文件所在页面（`grip_scope` / `pan_login_view` / `pan_web_login_view` / `theme_style` / `fold_probe`）的深浅表现，属本阶段禁止范围。
- **未测试**：纯黑模式（`pureBlack`）叠加验证。

## 八、是否建议扩大到剩余五个文件

**建议扩大，但按风险分批。**

依据：根因是 import 分裂，剩余 5 个文件仍在用 Flutter 的 `Theme.of`，只要它们渲染可见界面，就仍会拿到 `ThemeData.fallback()` 浅色。

| 文件 | 可见影响 | 建议 |
| --- | --- | --- |
| `lib/ui/pan/pan_login_view.dart` | 网盘登录页（可见） | 优先，第二批 |
| `lib/ui/pan/pan_web_login_view.dart` | 网页登录页（可见） | 优先，第二批 |
| `lib/theme/theme_style.dart` | 主题风格定义（可能被全局引用） | **需先做引用审计**，单独一批 |
| `lib/ui/grip/grip_scope.dart` | 壳层包裹（影响面最大） | **单独一批**，改完必须全页面回归 |
| `lib/dev/fold_probe/fold_test_page.dart` | 调试页，非用户路径 | 可最后，或标注不修 |

## 九、状态与 HEAD

- 代码提交：`c7c313b`（fix）
- 本文档提交：见 `git log`（docs）
- 工作区：clean
- 探针：已全部移除（`git checkout --` 后重新只应用 import 改动）
- 系统主题：已切回浅色

结论：**THEME-03-A PASS**（双文件修复有效，三项 brightness 在四种场景下恒等）。等待审核后再决定是否进入 THEME-03-B。
