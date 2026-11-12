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

## 4 横向导航文字闪烁

本批未改动，仍是未解决项（NOT_TESTED）。已知线索：折叠态下 Lens 捕获区域与相邻项 HitSlop 可能重叠，文字测量使用 `_measureLabel` 的 TextPainter，需在折叠/展开切换时对齐缩放与命中矩形。下一步单独排查，不靠关闭 Lens 或隐藏文字掩盖。

## 校验

- `flutter analyze lib --no-pub`：197 issues / **0 error**。
- 测试：本批未改被测试覆盖的行为，沿用既有 28 passed。
- 真机 APK：见交付记录（大小 / SHA256 / 装机时间）。
- 证据：`docs/evidence/source_p6_nav/`（`p6_longpress_sources.png`、`p6_longpress_discover.png`、`p6_nav_custom.png`、`p6_nav_hidden.png`、`p6_nav_persist.png`）。
