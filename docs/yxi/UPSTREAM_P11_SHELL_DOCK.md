# P11 · 宽窗口竖挂浮条压住内容（底部让位 + 右侧留白）

宽窗口（可用宽度 ≥ 600dp）时导航是「右下角竖挂浮条」。它在 `lib/ui/shell/app_shell.dart`
里 `PositionedDirectional(bottom: cornerMargin, end: 0)` 浮在页面之上，而页面当时拿到的
`BottomInsetScope.inset` 是 **0**（注释写的是「内容从 dock 下方滑过，右侧留白会形成空带」）。
结果两处真实可见：

- 我的页滚动到底：「关于 MAZHA」这一行紧贴浮条，最后一行与浮条重叠；
- 记录页的大号百分比（`95% / 98% / 99%`）被浮条整块挡住，只剩一半。

## 1 底部让位

新增 `lib/ui/shell/shell_inset.dart`：

```dart
double shellBottomInset({
  required bool floating,
  required double dockHeight,
  required double cornerMargin,
  required double barInset,
});
```

- 横栏（`floating == false`）：原样返回 `barInset`（`NavigationDock.insetOf`）。
- 竖挂浮条：返回 `dockHeight + cornerMargin`；`dockHeight` 取不到或 ≤ 0 时只留角落间距，
  绝不返回负值。

`app_shell.dart` 用它替换原来的 `floating ? 0 : insetOf`。

## 2 右侧留白（只给贴右的组件）

全局加右留白会画出一条空带（这是原注释的取舍），所以改成按需：

- `lib/ui/inherited.dart` 新增 `DockGutterScope{right}`，`right = floating ? NavigationDock.verticalInsetOf(context) : 0`；
  由 `app_shell.dart` 包在页面外层。
- `lib/ui/history/history_card.dart` 的卡片内边距改成
  `EdgeInsets.fromLTRB(10, 10, 10 + DockGutterScope.of(context), 10)` —— 只有这张卡把
  大号百分比放在最右边，所以只有它消费这个值。

## 3 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `test/p11_shell_inset_test.dart` | 4 | 横栏沿用 inset；浮条 = 高度 + 角落间距；NaN/负数不产生负值；两种形态互不影响 |
| `test/p11_dock_gutter_test.dart` | 2 | gutter=0 时百分比贴右；gutter=96 时百分比右边界 ≤ 卡片右边 − 96，即不再压在浮条下 |

## 4 验证

- `flutter analyze lib --no-pub`：**0 error**（316 issues，均为既有 info 级）。
- 全量 `flutter test --no-pub`：**1460 passed / 18 failed**，失败集与基线 `C:\pt\p0\base_fail.txt` 完全一致。
- APK **2262**（仅底部让位）：`39,997,128 B` / `SHA256 FF0EF54DAEB92FAB0962461E23D1AC19BB87DC47A4BD233E486341ED20FCCB19`；
  真机我的页滚到底，「关于 MAZHA」整行停在浮条上方（`p11_23_mine_bottom_above_dock_2262.png`）。
- APK **2263**（含右侧留白）：`39,997,468 B` / `SHA256 698746A0177A010A5A4B13F0CA32F5188CC1B646162EFBF3381C8A048A8DC738`；
  真机记录页 6 张卡的百分比（95% / 98% / 99% / 31% / 2% / 0%）全部完整可见
  （`p11_22_history_percent_cleared_2263.png`，对比修复前 `p11_21_history_percent_under_dock_before_2262.png`）。

## 5 结论

- **PASS**：底部让位（浮条高度 + 角落间距）与记录卡右侧留白都已生效，真机两处可见问题消失。
- **PARTIAL**：只有记录卡消费 `DockGutterScope`；其它「内容贴最右」的组件（发现页横向卡片末端、
  点播源列表尾部）没有逐一改造，仍是浮条下方的老样子。
- **NOT TESTED**：折叠外屏（968×2376，宽度 < 600dp 走横栏）与平板/桌面窗口的回归。

## 6 页面末尾让出底部导航（2026-12-02 追加）

第 1 节的 `shellBottomInset` 只把值放进 `BottomInsetScope`，真正消费它的是
`lib/ui/context.dart:49` 的 `context.bottomInset`。三个列表页各自写死底部留白，
所以窄屏（折叠外屏 968×2376 / 420dpi ≈ 369dp，导航是**横栏**）滚到末尾时，
最后一条推荐带会被横栏压住，宽屏（707dp，**竖挂浮条**）时最后一张卡的标题压在浮条下。

三处改成按 `context.bottomInset` 追加，并统一钳到 480dp（防止极端值把列表尾巴拉空）：

| 文件 | 改动 |
| --- | --- |
| `lib/ui/home/home_view.dart` | 尾部 `const SliverToBoxAdapter(SizedBox(height: 12))` → `SizedBox(height: 12 + math.min(context.bottomInset, 480))` |
| `lib/ui/mine/mine_view.dart` | `padding: EdgeInsets.fromLTRB(20, 12, 20, 120)` → 底部 `120 + footGap`，`footGap = math.min(context.bottomInset, 480)` |
| `lib/ui/history/history_view.dart` | `_historyBody` 里算 `bottomFoot = BottomInsetScope.of(context) + MediaQuery.paddingOf(context).bottom`，列表底部 `28` → `28 + math.min(bottomFoot, 480)` |

### 验证（APK 2264，`39,999,388 B` / `SHA256 BCC6D89CF4FDD90AF6B04AC701FD7A22B502A685E67CD5157DBCA2C3AAE92318`）

- 窄屏 369dp：`wm size 968x2376` + `wm density 420`，首页连滑到底 —— 修复前最后一条推荐带的海报与标题被横栏切掉
  （`p11_24_home_end_under_bar_before_2263.png`），修复后整条带完整停在横栏上方
  （`p11_25_home_end_cleared_narrow_369dp_2264.png`）；`logcat` 无 `A RenderFlex overflowed`。
- 宽屏 707dp：`wm size reset` / `wm density reset` 后同样连滑到底，最后一张卡的标题完整可见
  （`p11_26_home_end_cleared_wide_707dp_2264.png`）；浮条仍浮在右下角，只是不再压住文字。
- `flutter analyze lib --no-pub`：0 error（316 issues 不变）。

## 7 发现页与点播源页同样让出末尾（2026-12-02 追加）

第 6 节只改了首页 / 我的 / 记录页。同样的「末尾贴底」问题还在两处：

| 文件 | 改动 |
| --- | --- |
| `lib/ui/site/site_view.dart` | 站源首页 feed 尾部 `const SliverToBoxAdapter(SizedBox(height: 16))` → `16 + math.min(context.bottomInset, 480)`；`SiteGridView` 的 `padding: const EdgeInsets.fromLTRB(16, 8, 16, 24)` → 底部 `24 + math.min(context.bottomInset, 480)` |
| `lib/ui/discover/discover_view.dart` | `CustomScrollView` 的 sliver 列表末尾新增 `SliverToBoxAdapter(SizedBox(height: 24 + math.min(context.bottomInset, 480)))` |

### 验证（APK 2265，`39,999,256 B` / `SHA256 FCE3A8041E9F1DD9D3C384E829A79460A94D6E6BCE0156C8E9DC603E6B068A70`）

窄屏 369dp（`wm size 968x2376` + `wm density 420`，导航为横栏）：

- 点播源首页连滑到底：最后一条推荐带与横栏之间留出空隙，海报与标题不被切
  （`p11_27_site_feed_end_cleared_narrow_2265.png`）；
- 发现页连滑到底：「本周趋势人物」圆头像整排停在横栏上方
  （`p11_28_discover_end_cleared_narrow_2265.png`）；
- `logcat` 无 `A RenderFlex overflowed`；`flutter analyze lib --no-pub` 0 error；
  全量 **1460 passed / 18 failed**（与基线同集）。

## 8 搜索页末尾 + 平板/横屏宽度回归（2026-12-02 追加）

搜索页两处列表补同样的末尾让位（`lib/ui/search/search_view.dart`）：
结果网格 `padding` 底部 `24` → `24 + math.min(context.bottomInset, 480)`；
最近搜索列表同改。

### 宽度回归（APK 2266，`40,000,040 B` / `SHA256 392E42F30B6DDAD76AC9E3BA7904E20F67BD8F2D29DB742D8D0343C1A8D4317C`）

| 形态 | 设置 | 结果 |
| --- | --- | --- |
| 平板 800dp | `wm size 1600x2560` + `wm density 320` | 导航**竖挂浮条**贴右下，推荐带按宽度铺满 6–7 张卡，无溢出、无裁切（`p11_29_tablet_800dp_2266.png`） |
| 横屏 1280×800dp | `wm size 2560x1600` + `wm density 320` | 横屏后横向推荐带一屏 9–10 张，浮条仍在右下，`logcat` 无 `A RenderFlex overflowed`（`p11_30_landscape_1280x800_2266.png`） |

取证后已 `wm size reset` / `wm density reset` 复位。

`flutter analyze lib --no-pub`：0 error；全量 **1460 passed / 18 failed**（与基线同集）。

已知仍存在（PARTIAL）：浮条模式下最右一列海报的标题会被浮条压住一角（竖挂浮条是角上的浮动件，
`DockGutterScope` 目前只有记录卡与列表末尾消费）。

## 9 600dp 过渡带（2026-12-02 追加）

导航形态由可用宽度决定（`VerticalDockGeometry` / `app_shell`），临界在 600dp。此前这两档没测过，
本轮用 `wm size` / `wm density` 卡在临界两侧各测一次（APK 2266）：

| 形态 | 设置 | 实际 dp | 结果 |
| --- | --- | --- | --- |
| 临界上 | `wm size 1600x2560` + `wm density 420` | 609.5 | 导航是**竖挂浮条**：`发现` 等五项同 x=1458、y 递增（1458/1510 → 1458/2376），推荐带按宽度铺满（`p11_31_band_609dp_floating_dock_2266.png`） |
| 临界下 | `wm size 1550x2560` + `wm density 420` | 590.5 | 导航是**底部横栏**：五项同 y=2424、x 递增（216 → 1334），横栏半透明玻璃浮在内容之上（`p11_32_band_590dp_bottom_bar_2266.png`） |

两档 `logcat` 均无 `A RenderFlex overflowed`；取证后 `wm size reset` / `wm density reset` 复位。

说明：横栏是玻璃材质（`_DockSurface` → `LiquidGlass`），滚动中内容会从它后面透出，
这是既有视觉语言（`app_shell.dart` 注释里的取舍），本轮不改材质，只保证**滚到末尾**时内容停在栏上方
（第 6–8 节的 foot inset）。
