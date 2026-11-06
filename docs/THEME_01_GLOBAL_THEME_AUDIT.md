# THEME-01 全局主题响应异常 · 只读诊断报告

- 代码基线：`7232eed`（工作区未改一行生产代码）
- 上一轮诊断提交：`31143a3`
- 设备：Samsung SM-W9025（折叠屏），Android 15（One UI）
- 包：`com.m3catvod` versionName `0.1.0`
- 本轮性质：**只读诊断**。临时日志已全部移除，`git status` 为空；未重建/安装正式 APK；未扫码、未登录、未退出账号、未清除凭据。

---

## 一、结论先行（TL;DR）

1. **`ThemeMode.system` 的解析没有坏。** 根节点实测 `mode=ThemeMode.system`、`platformBrightness=dark`，MaterialApp 子树（`ThemeCrossFade`）拿到的 `Theme.of(context).brightness` **已经是 `Brightness.dark`**。
2. **断裂点在 MaterialApp.builder 与 AppShell 之间**：同一帧、同一进程，`ThemeCrossFade` 读到 dark，而它子树里的 `AppShell` 读到 **light**，且 `colorScheme.brightness` 同时为 **dark**。
3. 这意味着：不是「没切主题」，而是**壳层拿到的 ThemeData 与色板不自洽**（brightness=light 而 colorScheme 是 dark），并且 `ThemeCrossFade` 的跨主题淡入把这一帧的浅色快照**画了出来**，于是观感上「页面变暗、组件不变」。
4. 因此 31143a3 的判断（「平台 dark 时 MaterialApp 仍用 light theme」）**只对了一半**：MaterialApp 选对了，是**下游有一层把 ThemeData 换成了浅色**。

## 二、诊断日志（深色冷启动，`uimode night yes`，force-stop 后启动 3.5s 内）

```
I flutter : THEME root mode=ThemeMode.system plat=Brightness.dark hasMQ=true
I flutter : THEME fade snapshot=false progress=0.00 brightness=Brightness.dark
I flutter : THEME shell brightness=Brightness.light plat=Brightness.dark scheme=Brightness.dark
```

字段含义：

| 日志 | 位置 | 含义 |
| --- | --- | --- |
| `THEME root` | `lib/app.dart` `M3CatVodApp.build` | 主题偏好 = system；根 context 拿到的平台亮度 = dark；根上确实有 MediaQuery |
| `THEME fade` | `lib/ui/theme_cross_fade.dart` `ThemeCrossFade.build` | 快照不存在、进度 0、**Theme 已是 dark** |
| `THEME shell` | `lib/ui/shell/app_shell.dart` `AppShell.build` | **Theme brightness = light**，而 `context.colorScheme.brightness = dark` |

## 三、状态流转图（实测标注）

```
Android platformBrightness = dark
        │  ✔ 已监听（MediaQuery 有值）
        ▼
app_providers.appearance.themeMode = ThemeMode.system      ✔ 值正确（root 日志）
        │  ✔ 未落盘成固定 light（持久化里也是 system）
        ▼
app.dart MaterialApp(themeMode: system, theme: light, darkTheme: dark)
        │  ✔ material_ui _themeBuilder 正确判定 useDarkTheme=true
        ▼
ThemeCrossFade  Theme.of(context).brightness = DARK        ✔ 实测
        │
        ├── GripScope → AppFrame → Stack
        │        │
        │        ▼
        │   Navigator → AppShell   Theme.of(context).brightness = LIGHT   ✘ 断裂点
        │                          context.colorScheme.brightness = DARK  ✘ 不自洽
        ▼
Quark 授权卡片 / 各页面：沿用 AppShell 侧的浅色 ThemeData
```

**ThemeCrossFade 绘制路径（读码结论）**

- `_snapshot` 只在 `pushImage()` 里赋值，`_handleStatus(completed) → _drop()` 立即 `dispose` 并置空；`_controller.forward(from: 0)` 驱动。
- `build()` 只把 `snapshot/progress` 传给 `_ThemeCrossFadeLayer`；`_RenderThemeCrossFade` 在 `snapshot == null` 时不绘制任何东西。
- 实测 `snapshot=false progress=0.00`：**没有旧主题快照常驻**，快照不遮挡、不改色。窗口期仅动画进行中，且结束后释放。
- 所以 ThemeCrossFade **不是**本次变色的来源，它只是**忠实呈现**了下游那层浅色。

## 四、ThemeMode 是否被错误解析成固定 light？——否

- `lib/providers/app_providers.dart:16` 默认 `themeMode = ThemeMode.system`，`:113` 反序列化 `pick(ThemeMode.values, json['themeMode'], ThemeMode.system)` 有兜底。
- 根日志 `mode=ThemeMode.system` 直接证明运行期值正确。
- `material_ui-1.8.0/lib/src/app.dart` `_themeBuilder()`：`useDarkTheme = mode == dark || (mode == system && platformBrightness == dark)`；`MediaQuery.platformBrightnessOf(context)` 在根 context 拿到 **dark**（`hasMQ=true`）。
- 结论：枚举解析、库逻辑、平台亮度输入**三者都对**。

## 五、为什么「Theme 是浅的、画面却是暗的」

实测像素（同点位、深浅两次截图）：

| 采样点 | night=yes | night=no |
| --- | --- | --- |
| (200,1300) | Y=20 | Y=246 |
| (1700,300) | Y=56 | Y=217 |
| (150,400) | Y=99 | Y=162 |

页面底色确实变暗。结合 `AppShell` 里 `Material(color: SurfaceLevel.page.colorOf(colorScheme))` —— 它取的是 **colorScheme（dark）**，所以底色暗；而按钮/文字/卡片取的是 `Theme.of(context)`（light）的 surface/onSurface —— 于是「底暗、控件亮」。

**这就是 31143a3 里 Quark 卡片保持浅紫、与深色页面并存的完整解释**：不是卡片不跟随，是**它跟随了一个 brightness=light 但 colorScheme=dark 的畸形 ThemeData**。

## 六、根因候选（按可能性排序，均需下一轮一条探针确认）

| # | 候选 | 依据 | 验证方式 |
| --- | --- | --- | --- |
| H1 | 某层把 `ThemeData` 用 `theme.copyWith(brightness: ...)` 或只换 `colorScheme` 而没同步 `brightness`，造成 brightness/colorScheme 不一致 | shell 日志两者矛盾（light vs dark），这是**唯一能同时解释两者**的机制 | 在 `AppShell` 上溯逐个祖先打印 `Theme.of(context).brightness` + `scheme.brightness`，定位第一次出现矛盾的层 |
| H2 | MaterialApp 的 `AnimatedTheme` 在 `themeAnimationStyle: AnimationStyle.noAnimation` 下仍做了 lerp，导致首帧给的是 light，后续帧应为 dark；但 `ThemeCrossFade` 的 RepaintBoundary 把首帧浅色**缓存**住了 | fade 首次读到 dark、shell 首次读到 light，方向相反，能解释首帧错位 | 在 shell 里延时 1s 再打一次亮度；若变成 dark 即为瞬时态，若仍 light 则 H2 排除 |
| H3 | `context.colorScheme` 不是 `Theme.of(context).colorScheme`，而是自定义扩展（动态取色 provider） | 若扩展直接读 provider，则 colorScheme 的 dark 与 Theme 无关，brightness 才是真值 | 打印 `identical(context.colorScheme, Theme.of(context).colorScheme)` |

H1 与 H3 互斥；H2 可与两者共存。

## 七、最小修复建议（**未实施**，等批准）

- 若 H3（扩展取色）：把 `context.colorScheme` 收敛为 `Theme.of(context).colorScheme`，一处改，风险低。
- 若 H1（畸形 ThemeData）：定位那处 `copyWith`，让 `brightness` 与 `colorScheme.brightness` 同源（`ThemeData(colorScheme: scheme)` 时不要再传 `brightness`）。
- 若 H2（首帧缓存）：`ThemeCrossFade` 在 `progress==0` 且 `snapshot==null` 时不要单独包 RepaintBoundary，或让 shell 依赖的 Theme 直接从 MaterialApp 取，避免被首帧缓存。
- 不建议改 `themeMode` 解析（已验证正确），不建议删动态取色，不建议重构主题系统。

## 八、影响范围与回归计划

受影响面：**所有用 `Theme.of` 取色、用 `context.colorScheme` 取底色的组件**——即整站。回归清单（深浅各一遍）：

1. 首页（推荐位卡片、渐变头图）
2. 记录页
3. 搜索页
4. 我的页面（含各行 actionLabel）
5. Quark 授权卡片（展开）与窄窗底部面板
6. 播放器（控制层、面板、结束态）
7. Dialog / BottomSheet / SnackBar
8. 折叠屏展开 ↔ 合盖切换
9. 纯黑模式（`pureBlack`）叠加验证

## 九、验收矩阵

| 项目 | 结果 |
| --- | --- |
| ThemeMode 配置值 | PASS（`system`） |
| 平台亮度是否变化 | PASS（`night yes/no` 均正确上报） |
| MaterialApp 是否重建 | PASS（日志每次冷启动各打一次） |
| ThemeData 是否切换（根层） | PASS（ThemeCrossFade 读到 dark） |
| ThemeData 是否切换（壳层） | **FAIL**（AppShell 读到 light） |
| brightness 与 colorScheme 自洽 | **FAIL**（light vs dark） |
| ThemeCrossFade 快照常驻 | PASS（`snapshot=false`，结束后释放） |
| 是否为 Android 强制深色 | 否（页面底色由 colorScheme 驱动变暗，非系统强制） |
| Quark 卡片跟随 | **BLOCKED**（受上游畸形 ThemeData 影响） |
| 运行中浅↔深互切 | NOT_TESTED（本轮只做冷启动取证，避免再触发账号相关路径） |
| 修复实施 | 未实施（等批准） |

## 十、交付与状态

- 本次仅新增本文档；`lib/app.dart`、`lib/ui/shell/app_shell.dart`、`lib/ui/theme_cross_fade.dart` 的临时 `debugPrint` 已用 `git checkout --` 还原，`git status` 为空。
- 未重建正式 APK；设备上残留的是诊断构建（行为与 `7232eed` 一致，仅多三行日志，下次正式构建覆盖）。
- 系统已切回浅色（`cmd uimode night no`）。

停止，等待批准后再进入修复。
