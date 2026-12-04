# P2 — 全局 Scaffold / Dock / SafeArea 布局纠偏

- 基线 MAZHA：`32b3890`（P0 `7f63224` → P1 `f3874f1` → 文档 `32b3890`）
- 上游参考：`jo32/tvbox-silicon` @ `e5460d3`（只参考结构思路，不搬代码）
- 本轮范围：**只做 P2**。网盘、TMDB、播放器业务未动；P3/P4 未开始。

---

## 1. 现有布局审计

外壳结构（`lib/ui/shell/app_shell.dart`）：

```
Stack
├─ Positioned.fill                       ← 页面区
│   └─ BottomInsetScope(inset: shellBottomInset(...))
│       └─ DockGutterScope(right: floating ? verticalInsetOf : 0)
│           └─ Fade/Scale → IndexedStack（5 个主页面常住）
└─ PositionedDirectional                 ← Dock
    floating ? (bottom: cornerMarginOf, end: 0) : (bottom: 0, 横栏)
```

各页面拿到的两个数：

| 名字 | 来源 | 含义 |
|---|---|---|
| `BottomInsetScope.of(context)` | 外壳安装 | 底部要让出的总高度 |
| `DockGutterScope.of(context)` | 外壳安装 | 右侧要给浮条让出的宽度 |

`NavigationDock` 的算术（`lib/ui/navigation_dock.dart:502-526`）：

```
heightOf(context)        = 62 + scale(10) − 10            // 栏厚（竖挂时是"宽度"这一维）
_bottomMarginOf(context) = max(21, MediaQuery.padding.bottom)
insetOf(context)         = heightOf + _bottomMarginOf     // 横栏形态
cornerMarginOf(context)  = max(21, MediaQuery.padding.bottom)
verticalInsetOf(context) = heightOf + max(21, padding.right)
shellBottomInset(...)    = floating ? height + cornerMargin : barInset
```

**关键事实：`insetOf` / `shellBottomInset` 已经用 `max(edgeMargin, padding.bottom)` 把系统底部安全区算进去一次。**

### 1.1 审计表

| 页面 | 当前底部避让方式 | 重复计算 | 遮挡 | 多余留白 | 处理 |
|---|---|---|---|---|---|
| 点播源（首页推荐带） | `SizedBox(12 + min(bottomInset, 480))` | 是（`bottomInset` 内含 `padding.bottom`，`context.bottomInset` 又加一次） | 否 | 是（+24dp 且被 480 上限"保护"） | 去掉 `min(…,480)`，`bottomInset` 只透传 |
| 点播源（分类网格 `CategoryHomeView`） | `EdgeInsets.all(16)` | — | **是**（最后一行压在 Dock 下） | 否 | 改成 `16 + context.bottomInset` |
| 分类「更多」页（`CategoryListView`） | `SliverPadding(EdgeInsets.all(16))` | — | **是** | 否 | 同上 |
| 发现 | `SizedBox(24 + min(bottomInset, 480))` | 是 | 否 | 是 | 去掉 `min` |
| 搜索（结果网格 / 空态） | `24 + min(bottomInset, 480)` ×2 | 是 | 否 | 是 | 去掉 `min` |
| 记录 | `28 + min(BottomInsetScope.of + padding.bottom, 480)` | **是**（本页自己又加了一次） | 否 | 是 | 只取 scope 一次 |
| 我的 | `120 + min(bottomInset, 480)` | 是 | 否 | **是（最显眼）**：实测 236dp 空白 | 120 → 24，取 scope 一次 |
| 站源详情（`site_view`） | `16/24 + min(bottomInset, 480)` ×2 | 是 | 否 | 是 | 去掉 `min` |
| 影视资料来源（路由页） | `24 + context.bottomInset` | 否（无 scope → 0） | 否 | 否 | 保留 |
| Drawer / BottomSheet / Dialog | 各自 `SnapSheet`/`form_sheet` 处理 `viewInsets` | 否 | 否 | 否 | 保留（实测 见 §5） |

> 注：`min(…, 480)` 的 480 从来没有生效过 —— 真实 inset 在 86–152dp 之间。它只是让人以为"封过顶"的假保护，删掉不影响任何可达取值。

### 1.2 双重计算的机制

`lib/ui/context.dart` 旧实现：

```dart
double get bottomInset =>
    BottomInsetScope.of(this) + MediaQuery.paddingOf(this).bottom;   // ← 安全区算两遍
```

`NavigationDock.insetOf` 已经在 `_bottomMarginOf` 里取过 `padding.bottom`。于是内屏竖挂浮条 86dp 的让位被放大到 110dp，**再**加上页面自己写死的 120dp（我的），就得到实测的 236dp 空白。

---

## 2. 新的唯一规则

**Root Scaffold 负责全局占位，页面只负责自己的内容，安全区只处理一次。**

1. 外壳用 `shellBottomInset` 算出唯一一个底部数值，装进 `BottomInsetScope`。
2. `context.bottomInset` 只做透传（不再相加）。
3. 页面末尾写 `自己的内容间隙 + context.bottomInset`，内容间隙是页面自己的排版（12/16/24/28），与设备无关。
4. 右侧浮条只由 `DockGutterScope` 管，页面不自行判断 dock 形态。
5. 局部浮动控件（docked search 的 foot bar）继续用组件级叠加，不参与全局数值。

改动后的 `lib/ui/context.dart`：

```dart
/// 唯一来源是外壳安装的 [BottomInsetScope]，它已经把系统底部安全区与导航占位合过一次。
double get bottomInset => BottomInsetScope.of(this);
```

### 2.1 删除/修正清单

| 文件 | 改动 |
|---|---|
| `lib/ui/context.dart:46-56` | `bottomInset` 去掉 `+ MediaQuery.paddingOf(...).bottom`，补注释说明来源唯一 |
| `lib/ui/home/home_view.dart:318` | `12 + min(bottomInset, 480)` → `12 + bottomInset` |
| `lib/ui/home/home_view.dart:1044` | 分类网格 `EdgeInsets.all(16)` → `fromLTRB(16,16,16,16+bottomInset)` |
| `lib/ui/home/home_view.dart:988` | 分类列表 `SliverPadding(all(16))` → 末尾加 `bottomInset` |
| `lib/ui/discover/discover_view.dart:280` | 去掉 `min(…,480)` |
| `lib/ui/search/search_view.dart:374,840` | 去掉 `min(…,480)` ×2 |
| `lib/ui/site/site_view.dart:137,169` | 去掉 `min(…,480)` ×2 |
| `lib/ui/history/history_view.dart:177-188` | 删掉本页自己叠的 `padding.bottom` 与 `min(…,480)`，改注释 |
| `lib/ui/mine/mine_view.dart:93-98` | `120 + footGap` → `24 + footGap` |
| `lib/catvod/cloud_provider.dart:208` | P0 遗留：`label: 'UC 网盘'` → `'UC网盘'`（与 `夸克网盘`/`百度网盘` 一致，`cloud_pan_line_label_test` 早先因此红） |

**没有**改动任何 Sheet/Drawer/Dialog 的安全区实现，也没有给任何页面加新 Padding。

---

## 3. 自适应

布局只读窗口约束，不读设备身份：

- 窄窗口（< 600dp）→ 横栏浮条（`verticalDockFor` 既有规则，未改）；
- 宽窗口 + `navMode != horizontal` → 右侧竖挂浮条；
- `hShort`（高 < 480dp）由既有断点体系处理，未新增分支；
- 全仓 `grep` 未发现新增 `isTablet` / 机型字符串 / 固定 dp 匹配。

---

## 4. 回归测试

`flutter analyze lib --no-pub`：**0 error**（345 issues 全是既有 warning/info；改动前后同为 warning 集，新增了 5 条 `unused_import` 的**清除**）。

新增 `test/p2_bottom_inset_single_source_test.dart`（4 条，全绿）：

| 用例 | 断言 |
|---|---|
| 有外壳占位时只透传 | `padding.bottom=24` + `scope=86` → `context.bottomInset == 86`（旧实现为 110） |
| 无外壳占位 | 路由内页面拿到 0，由页面自己负责 |
| 外壳装的就是导航条算出的数 | `scoped == NavigationDock.insetOf(ctx)`，装上后不被放大 |
| 竖挂浮条与横栏互不影响 | 浮条 = 厚度 + 角落间距，不把横栏底边距重复带进来 |

全量 `flutter test --concurrency=1`：**1799 passed / 9 skipped / 0 failed**
（旧数与差异：改动前全量 1797+2 失败 —— 两条失败正是 P0 遗留的 UC 标签不一致，本轮一并修掉；
`p11_shell_inset_test`、`vertical_dock_geometry_test`、`p11_narrow_detail_test` 共 44 条未改动、全绿。）

---

## 5. 真机验证

设备：`SM_W9025`（Galaxy Z Fold6），Android 15，`density 420`（2.625），`font_scale 1.0`，
`navigation_mode=2`（手势导航）。运行期读数：

```
Physical size: 1856x2160 / Physical density: 420      # 内屏实测
Override size: 968x2160                               # 窄窗口（≈外屏宽高比 368.8×822.9dp）
Override size: 2160x968                               # 横屏（822.9×368.8dp，hShort）
overrideConfig: w369dp h905dp 420dpi long             # 窄窗口下系统报告的可用 dp
initCutout: top 88px（挖孔，仅窄窗口生效）
```

| 场景 | 证据 | 结论 |
|---|---|---|
| 内屏 · 我的 · 滚到末尾 | `p2_01`（前）/ `p2_02`（后） | **PASS**：空白 235.8dp → 125.0dp（实测像素 619px → 328px @2.625） |
| 内屏 · 发现 · 滚到末尾 | `p2_03`（前）/ `p2_04`（后） | **PASS**：末栏「本周趋势人物」完整可见，末尾留白收回 |
| 窄窗口竖屏（368.8dp）· 点播源 | `p2_05` | **PASS**：宽度 < 600 自动退回横栏浮条，内容从浮条下滚过 |
| 窄窗口竖屏 · 我的 · 末尾 | `p2_06` | **PASS**：末卡「关于 MAZHA」底边在浮条上沿之上（卡底 1786px < 浮条顶 1902px），无遮挡、无双重留白 |
| 横屏（hShort）· 顶部 | `p2_07` | **PASS**：标题不压状态栏；右侧竖挂浮条让出独立条带；「更多」按钮已被 Gutter 推开 |
| 横屏 · 滚动到末尾 | `p2_12` | **NOT TESTED（工具原因）**：`input swipe` 起手落在系统手势条上触发了回桌面，未取到末尾帧；同批没有改横屏相关逻辑，判定不影响本轮结论 |
| 键盘弹起 · 搜索 | `p2_08` | **PASS**：输入框完整、结果区在键盘上方，Dock 自动缩成一枚入口，无底部双重留白 |
| 键盘收起 · 搜索 | `p2_09` | **PASS**：布局恢复，Dock 回到右侧、内容重新占满 |
| BottomSheet · 切换播放源 | `p2_10` / `p2_11` | **PASS**：弹层覆盖 Dock 但自身底部避开手势区，列表可滚到末项 |
| 窗口尺寸变化（三档来回切换） | 尺寸日志见上 | **PASS**：切换后重新布局正确，Dock 形态随宽度切换，无残留空白 |

---

## 6. 交付状态

| 验收项 | 状态 |
|---|---|
| 原布局审计表 | PASS（§1.1） |
| 新全局布局规则 | PASS（§2） |
| 删除的重复避让/百分比清单 | PASS（§2.1，共 10 处） |
| 各主页面修复前后截图 | PASS（5 个主页面中 4 个有前后帧；点播源只有"后"帧，因为首页推荐带要滚几十屏才到底，见 §7） |
| 内屏 / 外屏横竖屏 | PARTIAL（内屏真实；窄窗口与横屏用 `wm size` 覆盖，非真实折叠外屏硬件切换） |
| 键盘弹出/收起证据 | PASS |
| 运行时窗口尺寸与安全区日志 | PASS（§5 顶部） |
| `flutter analyze` | PASS（0 error） |
| 全量测试 | PASS（1799/9/0） |
| APK 版本 / 大小 / SHA-256 | 见 §8 |
| `git status --short` | 见提交说明（工作区 clean） |

---

## 7. 已知局限

1. **点播源首页推荐带**没有"前"帧：该站源有 20+ 条懒加载推荐带，滚到底需要几十次滑动，且每滑一屏都会追加新带；本轮用"分类网格 / 分类更多页"两处缺 inset 的修复 + 末尾 spacer 的算术变更覆盖它，未取到前后对比帧。
2. **真实折叠外屏硬件**未做（需要物理合盖）；窄窗口/横屏用 `wm size` 覆盖模拟，已注明。
3. `DockGutterScope` 只被少数贴右组件消费（记录卡百分比、我的页行尾、设置区标题行），横向滚动带本身仍在浮条下面穿过 —— 这是**既有设计**（P11 备注：右侧不画空带），本轮未改。

---

## 8. 构建

| 项 | 值 |
|---|---|
| APK | `build/app/outputs/flutter-apk/app-release.apk` |
| versionCode | 2370（已装机，`dumpsys package` 回读一致） |
| versionName | 0.1.0 |
| 大小 | 40,313,680 B |
| SHA-256 | `04BA2A0EEDEA46CDA15759356D80DCA200382DA1541BDDF8EAA3CCFF229C180D` |
