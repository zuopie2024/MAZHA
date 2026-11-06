# THEME-02 · ThemeData 祖先链定位审计（只读）

- 代码基线：`7232eed`（生产代码零改动）
- 上一阶段：THEME-01，提交 `3063fcc`
- 设备：Samsung SM-W9025，Android 15（One UI）；包 `com.m3catvod` `0.1.0`
- 本轮：只加临时探针，结束后已全部移除，`git status` 为空；未重建/安装正式 APK；未扫码、未登录、未动账号与凭据、未改应用设置。

---

## 一、结论：根因不是 ThemeData 畸形，是**两套 Material 主题栈并存**

`THEME-01` 判定「壳层拿到 brightness 与 colorScheme 不自洽的 ThemeData」。本轮探针证明更准确的原因是：

> **同一个 widget 里，`Theme.of(context)` 和 `context.colorScheme` 走的是两个不同库的 Theme。**
> - `context.colorScheme` → `lib/ui/context.dart:52` 的扩展 → **material_ui** 的 `Theme.of(this).colorScheme` → 读到真正的 **dark** 主题。
> - `Theme.of(context)`（文件里 import 的是 `package:flutter/material.dart`）→ **Flutter SDK** 的 `Theme.of` → 上游根本没有 Flutter 的 `InheritedTheme`（全站主题由 material_ui 的 `MaterialApp` 提供）→ **静默回退到 `ThemeData()` 默认浅色**。

所以不存在「被改坏的 ThemeData」，而是**取错了主题源**：底色（走 material_ui）正确变深，控件（走 Flutter）永远是浅色。

## 二、探针证据

### P1/P2 探针（`AppShell.build` 内，临时）

```dart
final colorScheme = context.colorScheme;              // material_ui 路径
final ThemeData self = Theme.of(context);             // flutter/material 路径
debugPrint('THEME02 t0 br=${self.brightness} schemeBr=${self.colorScheme.brightness} '
    'ctxBr=${colorScheme.brightness} ident=${identical(self.colorScheme, colorScheme)} m3=${self.useMaterial3}');
Future<void>.delayed(const Duration(seconds: 2), () { /* 同样打一遍 t2 */ });
```

### 深色冷启动实测（`cmd uimode night yes`，force-stop 后启动）

```
THEME02 t0 br=Brightness.light schemeBr=Brightness.light ctxBr=Brightness.dark ident=false m3=true
THEME02 t2 br=Brightness.light schemeBr=Brightness.light ctxBr=Brightness.dark ident=false
```

三条硬事实：

1. `ctxBr=dark`、`schemeBr=light` **同帧共存** → 两条取色路径不同源。
2. `ident=false` → `context.colorScheme` **不是** `Theme.of(context).colorScheme` 那个对象（若同源必然 identical）。
3. `t2`（2 秒后）依旧 light → **不是动画瞬时态**，是持续状态，排除 THEME-01 的 H2（AnimatedTheme 首帧 lerp）。

### 祖先链采样（30 层，逐层一致）

```
anc[0]  MediaQuery                 br=light sch=light
anc[1]  KeyboardInsetHold          br=light sch=light
anc[2]  Semantics                  br=light sch=light
anc[3]  Builder                    br=light sch=light
anc[4]  RepaintBoundary            br=light sch=light
...
anc[10] FadeTransition             br=light sch=light
anc[27] SharedAxisTransition       br=light sch=light
anc[28] _PageTransitionsThemeTransitions br=light sch=light
anc[29] ListenableBuilder          br=light sch=light
```

30 层全是 light —— 因为 `visitAncestorElements` + Flutter 的 `Theme.of` **始终在找 Flutter 的 InheritedTheme，而它一路都不存在**，于是每层都拿到同一个 fallback。这本身就是「取错主题源」的旁证：**祖先链上没有任何一个节点能把 brightness 变成 dark**，因为真正的 dark 主题在另一套继承树里。

## 三、`context.colorScheme` 的真实实现

```
lib/ui/context.dart:52
ColorScheme get colorScheme => Theme.of(this).colorScheme;
```

- 文件头：`import 'package:material_ui/material_ui.dart';`
- 因此该 `Theme.of` 是 **material_ui** 的 `Theme`，能命中 `MaterialApp` 提供的 `_InheritedTheme`，读到 dark。
- 全仓仅此一处 `ColorScheme get colorScheme`，无第二个定义覆盖。**H3（扩展取色来自 provider）排除**，但「扩展取色走另一套 Theme」这一点成立，是现象的直接来源。

## 四、ThemeData 构造/复制位置清单（只读审计）

| 位置 | 内容 | 是否可能制造 brightness 矛盾 |
| --- | --- | --- |
| `lib/app.dart:68-77` | `buildAppTheme(colorScheme: lightScheme/darkScheme, brightness: light/dark)` 分别给 `theme` / `darkTheme` | 否（成对传入，material_ui 侧解析正确） |
| `lib/theme/app_theme.dart:35 buildAppTheme` | 无硬编码色，按参数组装 | 否 |
| `lib/ui/surface.dart:123` | `Theme(data: Theme.of(context).elevated, child: child)` | 否（继承自 material_ui，dark 时抬升色阶；但它产出的仍是 material_ui Theme，Flutter 侧依旧看不到） |
| `lib/ui/navigation_dock.dart:726`、`lib/ui/null_status.dart:231`、`lib/ui/scaffold.dart:2278`、`lib/ui/snap_sheet.dart:843` | 局部 `Theme(...)` 包按钮主题 | 否 |
| `lib/ui/form_sheet.dart:58`、`popup.dart:299`、`dialog.dart:629` 等 | `XxxTheme(...)` 组件级主题 | 否 |
| 全仓 `ThemeData.light()` / `ThemeData.dark()` / `copyWith(brightness:` | **无命中** | — |

结论：**没有任何一处复制/覆盖 ThemeData 造成 brightness 与 colorScheme 不一致**。畸形观感完全由「两套 Theme 并存」合成。

## 五、真正的根因：两套主题栈的 import 分裂

| 库 | 引用文件数 | 说明 |
| --- | --- | --- |
| `package:material_ui/material_ui.dart` | **100** | App 实际使用的 M3 Expressive 实现；`MaterialApp`、`Theme`、`ThemeData`、`ThemeMode` 全来自它 |
| `package:flutter/material.dart` | **7** | 混入的 Flutter SDK Material；其 `Theme.of` 拿不到 material_ui 的主题 |

7 个混用文件：

```
lib/dev/fold_probe/fold_test_page.dart
lib/theme/theme_style.dart
lib/ui/grip/grip_scope.dart
lib/ui/pan/pan_login_view.dart
lib/ui/pan/pan_web_login_view.dart
lib/ui/pan/quark_tv_login_view.dart      ← Quark 授权卡片就在这里
lib/ui/shell/app_shell.dart              ← 壳层
```

`quark_tv_login_view.dart` 与 `app_shell.dart` 都在其中 —— 这与「页面变暗、授权卡片保持浅紫」的现象**完全对齐**：这两个文件用 Flutter 的 `Theme.of` 组装控件，自然拿到 `ThemeData()` 默认浅色。

Flutter 的 `Theme.of` 在找不到 `Theme` 祖先时会回退 `ThemeData.fallback()`（light、`useMaterial3=true`），正好解释了日志里的 `br=light m3=true`。

## 六、根因候选裁决

| 候选 | 结论 | 依据 |
| --- | --- | --- |
| H1 畸形 ThemeData（copyWith 不一致） | **排除** | 全仓无 `copyWith(brightness:`、无 `ThemeData.light()/dark()`；material_ui 侧 theme/darkTheme 成对正确 |
| H2 AnimatedTheme 首帧 lerp | **排除** | `t2`（2s 后）仍 light，非瞬时 |
| H3 扩展取色走 provider | **排除** | 扩展就是 `Theme.of(this).colorScheme` |
| **H4 双 Material 主题栈（import 分裂）** | **确认** | `ident=false` + `ctxBr=dark/schemeBr=light` 同帧共存；30 层祖先全 light；7 个文件 import 了 Flutter 的 material |
| ThemeCrossFade 遮挡 | **排除** | 前一轮已验：`snapshot=false`，结束即释放 |

## 七、最小修复建议（未实施，明确到文件）

**核心**：统一主题来源，让所有 `Theme.of` 落到同一套实现上。

方案 A（推荐，改动最小、风险最低）
1. 把上述 7 个文件的 `import 'package:flutter/material.dart';` 改为 `import 'package:material_ui/material_ui.dart';`（该库已 export `flutter/widgets.dart`，常规组件齐全）。
2. 若某文件确实依赖 Flutter 独有的 Material 组件（如 `RefreshIndicator` 的私有类型），改为「主 import 用 material_ui + 局部 `import 'package:flutter/material.dart' show Xxx;`」，但**不要**让 `Theme.of` 走到 Flutter 侧。
3. `lib/ui/context.dart:52` 保持不变（它已走 material_ui）。

方案 B（兜底，仅当方案 A 编译不通过时）
- 在 `app.dart` 的 `MaterialApp.builder` 里，用 Flutter 的 `Theme(data: <material_ui 当前主题>)` 再包一层，给 Flutter 侧补一个同值 InheritedTheme。
- 缺点：双份主题树，重建成本高，且容易再次不同步；**不推荐**。

预估改动：7 行 import（方案 A）；不触碰颜色、不触碰 `ThemeMode`、不删动态取色。

## 八、回归矩阵

| 场景 | 浅色 | 深色 | 运行中互切 |
| --- | --- | --- | --- |
| 首页 | 待验 | 待验 | 待验 |
| 记录 / 搜索 / 我的 | 待验 | 待验 | 待验 |
| Quark 授权卡片（展开） | 待验 | 待验 | 待验 |
| Quark 窄窗底部面板 | 待验 | 待验 | 待验 |
| 播放器（控制层/面板/结束态） | 待验 | 待验 | 待验 |
| Dialog / BottomSheet / SnackBar | 待验 | 待验 | 待验 |
| 折叠屏展开 ↔ 合盖 | 待验 | 待验 | 待验 |
| 纯黑模式（pureBlack） | — | 待验 | — |

本轮验收状态：

| 项目 | 结果 |
| --- | --- |
| P1 祖先链逐层采样 | PASS（30 层，全 light，构成取错主题源的旁证） |
| P2 取色扩展身份验证 | PASS（`ident=false`，`ctxBr=dark` 与 `schemeBr=light` 并存） |
| P3 构造/复制位置清单 | PASS（无 ThemeData 复制，H1 排除） |
| P4 深色冷启动复验 | PASS |
| P4 浅色冷启动 | NOT_TESTED（本轮只做深色对照，避免重复拉起页面） |
| P4 运行中浅↔深互切 | NOT_TESTED（需交互，按禁止事项未进入其他业务页面） |
| 首次矛盾节点定位 | **PASS：import 分裂（7 文件）** |
| 生产代码改动 | 无 |
| 工作区 | clean |

## 九、交付状态

- 探针已用 `git checkout -- lib/ui/shell/app_shell.dart` 还原；`git status` 为空。
- 未重建正式 APK；设备上为诊断构建（行为同 `7232eed`，仅多两行日志，下次正式构建覆盖）。
- 系统已切回浅色。

停止，等待批准后按方案 A 实施。
