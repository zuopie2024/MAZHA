# P6 第一批：导航与基础交互

基线 `d38f07a`（代码 `8f0d8e1`）。本批只做四件事，不碰站源、播放器、TMDB 客户端与夸克授权。

## 1 删除智感握姿

- 删除 `lib/ui/grip/grip_engine.dart`、`lib/ui/grip/grip_scope.dart`（整目录移除）。
- `lib/app.dart` 去掉 `GripScope` 包裹与 import；`lib/ui/shell/app_shell.dart` 去掉 `GripAnchor(distance: 0.17, …)`。
- 折叠/展开不再有传感器驱动的方向推断与布局位移，只按真实窗口尺寸响应。

真机：内屏展开态导航位置稳定（PASS）；折叠态与折叠↔展开切换本机无法构造（NOT_TESTED）。

## 2 长按只在「点播源」

- `NavigationDockDestination` 增可选 `onLongPress`；`app_shell.dart` 只给 `sources` 传回调（按稳定 id 判断，跟随排序与显隐）。
- 长按不再绑在整条 dock 上（此前长按任何一项都会弹站源选择）。
- 手势位置：玻璃把整条栏当成一个命中目标，逐项 `GestureDetector` 收不到指针，长按改由导航条自身的原始指针计时器实现（`_armHold`，480 ms；移动/抬手/取消即取消；触发后本次抬手不再当成点击切页）。

真机（内屏竖排）：长按「点播源」→「切换播放源 · 用 48 个站点 · 点一行立即切换」浮层（PASS）；长按「发现」→ 只切页、不弹浮层（PASS）；普通点击行为不变（PASS）；横排同样逻辑（代码层面共用，本机仅竖排实测 + 横排点击实测，标 PARTIAL）。

## 3 导航栏自定义

- 模型：`kNavItemIds = ['sources','discover','history','search','mine']`；`AppearanceSettings.navOrder` / `navHidden`，JSON 读写带清洗（只留已知 id、去重、补齐），`setNavOrder` / `setNavHidden` 持久化。
- 渲染：`app_shell._dock` 按 navOrder + navHidden 生成可见项，`selectedIndex` 用 `visible.indexOf(index)`，`onSelected` 映射回真实 tab。
- 设置：外观页新增「导航栏自定义」——拖动排序（`ReorderableListView` + 拖动把手）、逐项显示开关、恢复默认；隐藏时保证至少留一项（全部隐藏被拦下）。
- 隐藏只隐藏入口，页面、路由、数据不动；被隐藏页仍可从原路径进入。

真机：隐藏一项后 dock 立即少一项（PASS）；强制结束重启后仍保持（PASS）；拖动排序未在真机拖成功（PARTIAL）。

## 4 横向导航文字闪烁（已修）

**根因**：dock 的按压形变 `_RenderPressTransform._transform` 用 `_pull.dx / panel.width`、`_pull.dy / panel.height` 算拉伸。折叠/窗口尺寸变化或首帧布局时 `panel` 宽高可能为 0，除出 `Infinity`/`NaN`，`Matrix4.diagonal3Values` 得到非法矩阵，engine 每帧打印
`E flutter : [ERROR:flutter/flow/layers/transform_layer.cc(15)] TransformLayer is constructed with an invalid matrix.`
该 `TransformLayer` 子树（导航项文字）整层不绘制 —— 表现为文字闪烁/消失/错位，且 Release 下不抛 Dart 异常，`flutter error` 计数为 0，只有 engine 日志能看到。

**修复**（`lib/ui/navigation_dock.dart`）：
- `_transform` 改 `final stretchX = panel.width > 0 ? _pull.dx.abs() / panel.width * _pullStretch : 0.0;`（Y 同理），返回前再兜一句 `if (!scaleX.isFinite || !scaleY.isFinite || !center.isFinite) return Matrix4.identity();`。
- `_HitSlop` 增 `Axis? inflate`：横向条内相邻项首尾相接，左右各加 8px 会让命中区重叠、点文字边缘落到邻居。`_RenderHitSlop` 按轴只放宽垂直方向（`dx = inflate == Axis.vertical ? 0 : _hitSlop`），横向内层用 `_HitSlop(inflate: Axis.vertical, …)`。HitSlop 本身保留。

真机压测（内屏 1856×2160，展开态）：
- 横向 30 轮＝60 次交替相邻点击（含标签行、图标行、图标与文字交界）→ `invalid matrix=0`、`flutter error=0`，5 个标签全在、Lens 正常。
- 纵向 20 轮＝40 次交替点击 → 同样 0/0，标签无缺失。
- 长按「点播源」在修复后仍弹出站源选择。
- 折叠态与内外屏切换无法在本机构造 → **NOT_TESTED**。

## 3 拖动排序（已修，原因与手势竞技场有关）

`ReorderableListView`、`Draggable` + `DragTarget`、`LongPressDraggable` 三种官方做法在真机都拖不动，加 `onDragStarted` 埋点后日志为空：**手势根本没开始**。同一台设备上 dock 的逐项 `GestureDetector(onLongPress:)` 也收不到事件，说明设置页的嵌套滚动里 Flutter 的手势识别器拿不到指针序列。

改为绕开手势竞技场、只听原始指针（与 dock 长按同一思路）：`_NavOrderEditor` 每行包 `Listener`，`onPointerDown` 记起点，`onPointerMove` 用累计 `dy / 58` 反推目标行并高亮，`onPointerUp` 落位并 `onReorder`。真机日志 `down 4` → `drop from=4 to=1`，dock 顺序立即变化、强制结束重启后保持、隐藏项仍不显示；「恢复默认」回到 点播源/发现/记录/搜索/我的 并恢复隐藏项。

**教训**：多次「拖了没反应」其实是坐标算错——300px 宽截图要先 ×6.19 再当原生坐标，且滚动后必须重新截图取值。

## 校验

- `flutter analyze lib --no-pub`：196 issues / **0 error**。
- 测试：`flutter test test\history_card_test.dart test\aggregate_search_coverage_test.dart --no-pub` → **10 passed**（本批未改这两处行为，仅回归）。
- 真机 APK：`17,297,823 B` / `52CEE82F4B4CD2F6BA9184697685A61E5B206FC0DEF3CD171FE1316B2F1442F4`，装机 `2026-11-12 19:59:07`。
- 证据：`docs/evidence/source_p6_nav/`（`p6_longpress_sources.png`、`p6_longpress_discover.png`、`p6_nav_custom.png`、`p6_nav_hidden.png`、`p6_nav_persist.png`、`p6_reorder_after.png`、`p6_reorder_dock.png`、`p6_reorder_persist.png`、`p6_nav_restore_default.png`、`p6_after_fix_longpress.png`）。
