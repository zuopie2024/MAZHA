# THEME-03-C · `theme_style.dart` 主题栈引用审计

- 审计基线：THEME-02 `e0e512c` / THEME-03-A `c7c313b` / THEME-03-A 验收 `a1dfc14` / THEME-03-B `7c83da7` / THEME-03-B 验收 `13ae6ff`
- 审计时 HEAD：`13ae6ff`
- 本阶段性质：**只读**。未改任何生产代码、未替换 import、未重建 APK、未安装、未触碰设备与 Quark 凭据
- 审计对象：`M3CatVod/lib/theme/theme_style.dart`（105 行）

---

## 一、结论先行

| 判定项 | 结论 |
| --- | --- |
| 是否仍用 Flutter SDK 的 Material **Theme API** | **否** |
| 是否创建 / 复制 / 包装 / 覆盖 `ThemeData` | **否**（零处 `ThemeData`） |
| 是否参与主题继承链 | **否**（不产生也不读取 `InheritedTheme`） |
| 是否存在两库类型冲突 | **否**（仅用 `Color` 与 `DynamicSchemeVariant` 两个类型/枚举） |
| 是否会造成 THEME-02 那类「恒定浅色」 | **不会** |
| 是否需要修改 | **不需要**（见第六节：仅一条可选清理建议，非阻塞） |
| **主题栈风险等级** | **低 / 无** |

一句话：这个文件是「枚举 + 常量 + 纯函数」的工具文件，**只剩一个 `Color` 类型来自 `flutter/material`**，而这个类型本身就是 `dart:ui.Color`，两个包指向同一个类，因此不构成第二套主题栈。

---

## 二、import 与 API 实际来源

```dart
// lib/theme/theme_style.dart:1
import 'package:flutter/material.dart' show Color;
// lib/theme/theme_style.dart:2
import 'package:material_ui/material_ui.dart' show DynamicSchemeVariant;
```

- 全程只有 2 个 import，均带 `show` 白名单，**没有把任何一方的 `Theme`/`ThemeData`/`Material` 引进命名空间**。
- `Color`：`flutter/material.dart` 只是把 `dart:ui` 的 `Color` 再导出；`material_ui` 也同样基于 `dart:ui`。两处 `Color` 是**同一个类**，不存在 `A.Color` 与 `B.Color` 两种类型的问题。
- `DynamicSchemeVariant`：只有 `material_ui`（底层是 `material_color_utilities`）提供，用于配色风格枚举映射，与 Theme 继承无关。

### Material API 使用情况（检索结果）

| 检索模式 | 命中数 |
| --- | --- |
| `Theme.of(` | **0** |
| `ThemeData` | **0** |
| `ColorScheme` | **0** |
| `Material(` | **0** |
| `Theme(` | **0** |
| `copyWith(` | **0** |

即：本文件**不读主题、不建主题、不包装主题**。

---

## 三、文件内容结构（105 行，全部为纯数据/纯函数）

| 行 | 声明 | 性质 |
| --- | --- | --- |
| 6 | `enum ColorStyle { vivid, tinted, soft, monochrome }` + `DynamicSchemeVariant get variant` | 枚举 → 映射到 `material_color_utilities` 的 Variant（vivid/tinted→content、soft→tonalSpot、monochrome→monochrome） |
| 26 | `enum LiquidGlassMode { none, standard, ultra }` | 枚举 + label |
| 36 | `enum TabAnimation { slide, fade }` | 枚举 + label |
| 45 | `enum NavigationBarStyle { floating, docked }` | 枚举 + label |
| 56 | `const kDefaultPrimaryColor = 0xFF007AFF` | 颜色常量（int） |
| 58 | `const kDefaultPrimaryColors = <int>[ …12 色… ]` | 颜色常量表（int） |
| 84 | `Color colorOfInt(int value)` | 纯函数 |
| 86 | `int? parseHexColor(String raw)` | 纯函数（#RRGGBB / #AARRGGBB / 裸六位） |
| 96 | `String hexOfColor(Color color)` | 纯函数，`color.toARGB32()` 序列化为 `#AARRGGBB` |
| 99 | `const kFontFamilies = <String?>[...]` | 字体常量 |
| 101 | `String fontFamilyLabel(String? family)` | 纯函数（switch 文案） |

`toARGB32()` 是 `dart:ui.Color` 在 Flutter 3.27+ 的成员方法，与本文件是否 import `material_ui` 无关；当前工程可编译，说明 SDK 满足。

> 说明：PowerShell 控制台以 GBK 打印该文件时中文注释会显示为乱码（`涓婚鐩稿叧` 一类），那是控制台编码问题，**文件本身是 UTF-8**，本阶段未做任何写入。

---

## 四、全仓调用点清单（6 个文件）

检索方式：`Get-ChildItem lib -Recurse -Filter *.dart | Select-String "theme_style.dart"`，再对每个文件统计符号命中行。

| # | 调用点 | 命中行 | 使用的符号 | 分类 |
| --- | --- | --- | --- | --- |
| 1 | `lib/app.dart` | 39, 45, 51 | `ColorStyle`（经 `appearance.colorStyle` 传给 `resolveColorScheme`） | **生产 · 应用根** |
| 2 | `lib/providers/app_providers.dart` | 46 处（18,19,21,22,23,37,39,40,41,46,48,50,56,58,59,60,71,73,74,75,88,90,91,92,116,118,120,121,123,125,126,127,128,130,131,132,133,210,216,217,221,222,224,225,227,228） | `ColorStyle`/`LiquidGlassMode`/`TabAnimation`/`NavigationBarStyle`/`kDefaultPrimaryColors`/`kDefaultPrimaryColor`/`Color` | **生产 · 状态层（设置项与默认值）** |
| 3 | `lib/theme/color_scheme.dart` | 7, 11 | `ColorStyle`（默认参数 `ColorStyle.vivid`）与 `style.variant` | **生产 · 主题构造** |
| 4 | `lib/ui/theme/theme_center_view.dart` | 20 处（114…321） | 四个枚举 + 色板常量 + `hexOfColor`/`parseHexColor` | **生产 · 主题中心页面** |
| 5 | `lib/ui/theme/theme_preview.dart` | 4 处（26,31,36,72） | `ColorStyle`/`LiquidGlassMode` 等 + 颜色格式化 | **生产 · 主题预览组件** |
| 6 | `lib/dev/player_proto/proto_entry.dart` | 31 | 枚举（原型入口） | **调试 · 播放器原型** |

无弹窗（dialog/sheet）直接引用；`quark_tv_login_view.dart`、`grip_scope.dart`、`app_shell.dart` **均未引用本文件**。

---

## 五、主题栈风险判定

THEME-02 的故障机制是：某文件用 `flutter/material` 的 `Theme.of(context)` 去读一个只由 `material_ui.MaterialApp` 提供的 `InheritedTheme`，读不到就回退 `ThemeData.fallback()`（恒定 light）。要复现该机制必须**调用 `Theme.of`**。

本文件：**零处 `Theme.of`**，也不产生 `Theme` 节点，因此：

1. **不会打断继承链**：它不在 widget 树里，也不包裹子树。
2. **不会产生两套主题**：没有 `ThemeData` 构造，也没有第二套 `ColorScheme`。
3. **不会引入类型冲突**：`Color` 是同一个 `dart:ui` 类；`DynamicSchemeVariant` 单一来源。
4. 它被 `color_scheme.dart` / `app_providers.dart` **以值的形式**消费，最终由 `resolveColorScheme()` 交给 `MaterialApp`（material_ui）建立唯一主题 —— 方向是「本文件供数据」，不是「本文件读主题」。

---

## 六、是否需要修改

### 结论：**不需要修改**（BLOCKED 条件未触发）

- 主题 API 来源**明确**：本文件根本不调用主题 API。
- `material_ui` 内部实现已可确认（THEME-02 已核 `_themeBuilder`），本文件也不依赖其主题内部。
- 故本阶段不适用「改动 import」的修法：把 `show Color` 改成 `material_ui` 导入**不会改变任何行为**，因为 `Color` 本来就是同一个类。

### 可选清理（非阻塞、非主题相关）

若将来做统一清理，可把第 1 行替换为不依赖任何 Material 包的等价写法：

```diff
- import 'package:flutter/material.dart' show Color;
+ import 'dart:ui' show Color;
```

- 位置：`lib/theme/theme_style.dart:1`
- 影响：纯类型来源收敛，**零行为变化**；`toARGB32()` 等成员照常可用。
- 风险：极低；但由于本轮纪律禁止替换 import，**本阶段不做**，仅登记。

### THEME-03 剩余 `flutter/material` 清单（供后续批次）

| 文件 | 状态 |
| --- | --- |
| `lib/ui/shell/app_shell.dart` | 已修（`c7c313b`） |
| `lib/ui/pan/quark_tv_login_view.dart` | 已修（`c7c313b`） |
| `lib/ui/pan/pan_login_view.dart` | 已修（`7c83da7`） |
| `lib/ui/pan/pan_web_login_view.dart` | 已修（`7c83da7`） |
| `lib/theme/theme_style.dart` | **本文件，仅类型引用，无风险** |
| `lib/ui/grip/grip_scope.dart` | **待审（影响面最大，唯一真实风险点）** |
| `lib/dev/fold_probe/fold_test_page.dart` | 调试页，可最后处理或标注不修 |

---

## 七、若将来改动本文件，回归范围

1. 主题中心页：配色风格切换（vivid/tinted/soft/monochrome）即时生效、预览卡同步；
2. 主色选择与自定义 hex：`parseHexColor` 边界（`#RRGGBB`、`#AARRGGBB`、裸六位、非法输入返回 null）；
3. 设置持久化：`app_providers` 中四个枚举的读写与重启保留；
4. 全局取色：深浅两套 `resolveColorScheme` 的 seed/variant 结果未变；
5. 字体选择列表与标签文案；
6. 玻璃模式、标签动画、导航栏样式三项枚举的下游行为。

## 八、状态

- 生产代码：**零改动**（`git status` clean）
- APK：未重建、未安装
- 设备 / 账号 / Quark 凭据：未触碰
- 本文档独立提交
- 停止等待审核，不自动进入代码修改
