# P11 第五片：系统字号放大（无障碍字体）真实生效 + 详情页选集条自适应

## 1. 发现的两个真问题

### 1.1 系统字号被整个吞掉（最严重）

`lib/app_frame.dart` 之前是：

```dart
textScaler: TextScaler.linear(appearance.textScale),   // 只用 App 自己的滑块
```

`MediaQuery` 的 `textScaler` 被**直接覆盖**成一个只由 App「外观 → 字号」（0.8–1.5）决定的线性倍数。
后果：用户在系统设置里把字体调到「大 / 特大」（Android `font_scale` 1.3 / 2.0），
进入 App 一个字都不会变大 —— 无障碍字号设置对全 App 无效。

实测证据：真机 `settings put system font_scale 2.0` 后重启 App，
详情页截图与 1.0 时**逐像素几乎一致**（`.png` 尺寸相同、文字排版不变），
正是「系统设置被覆盖」的表现。

### 1.2 详情页选集条在放大后溢出

`lib/ui/detail/unified_detail_view.dart` 的选集横向条固定在 `height: 122`，
里面是「84 缩略图 + 6 + 集名 + 2 + 清晰度」两行文字。字号放大后列高不变、文字变高，直接溢出：

| 字号 | 溢出 |
| --- | --- |
| ×1.0 | 无 |
| ×1.3 | `A RenderFlex overflowed by 7.0 pixels on the bottom.` |
| ×2.0 | `A RenderFlex overflowed by 26 pixels on the bottom.` |

（`--plain-name "字号 ×1.3"` 复现时报错指向 `unified_detail_view.dart:1017` 的 `Column`，
即选集卡的 `InkWell → Column`。）

## 2. 改动

### 2.1 新增 `lib/ui/text_scale.dart`

```dart
const double kMinCombinedTextScale = 0.8;
const double kMaxCombinedTextScale = 2.0;
double combinedTextScale({required double appScale, required double systemScale});
```

- 两个来源**相乘**：App 滑块（0.8–1.5）× 系统倍数；
- 乘积夹在 `[0.8, 2.0]`：上限 2.0 是产品口径（不做无限放大），下限与 App 滑块一致；
- `_sanitize`：NaN / Infinity / 负数一律退回 1.0，宁可不动也不把整页文字撑没。

### 2.2 `lib/app_frame.dart` 接上合成

```dart
final double textScale = combinedTextScale(
  appScale: appearance.textScale,
  systemScale: mediaQuery.textScaler.scale(1),
);
...
data: mediaQuery.copyWith(textScaler: TextScaler.linear(textScale)),
...
child: MeasureScope(measure: Measure.of(context, textScale), ...)
```

`MeasureScope` 也换用合成值：`lib/ui/measure.dart` 的量尺决定按钮高度、胶囊宽度，
如果只改 `MediaQuery` 而不改量尺，控件高度与文字会脱节。

### 2.3 选集条高度跟着字号长

```dart
final TextScaler textScaler = MediaQuery.textScalerOf(context);
final double episodeStripExtra =
    (((textScaler.scale(13) - 13) + (textScaler.scale(11) - 11)) * 1.3 + 4)
        .clamp(0.0, 72.0);
...
height: 122 + episodeStripExtra,
```

- 13 / 11 是集名（`caption1`）与清晰度（`caption2`）的字号；
- ×1.3 按行高折算再加 4px 余量（第一版只加纯增量，×2.0 仍差 2px，实测后补的）；
- 上限 72px：超大字号不会把整条撑到屏幕外。

## 3. 测试

`test/p11_text_scale_test.dart` **8 passed**：

组件级（真实 `UnifiedDetailView` + 24 集 + 360dp 宽 + `TextScaler.linear(scale)`）：

1. ×1.0 不溢出；
2. ×1.3 不溢出（改前必红：7px）；
3. ×2.0 不溢出（改前必红：26px）。

纯函数级 `combinedTextScale`：

4. 双 1.0 → 1.0；
5. 系统 1.3 / 2.0 生效（改前被吞成 1.0）；
6. App 1.5 × 系统 1.3 = 1.95（closeTo 1e-9）；
7. 上下限 2.0 / 0.8；
8. NaN / Infinity / 负数 → 1.0。

## 4. 验证

- `flutter analyze lib --no-pub`：**0 error / 307 issues**；
- 全量 `flutter test --no-pub`：**1395 passed / 18 failed**（18 条与基线 `C:\pt\p0\base_fail.txt` 同集）；
- APK **2244**：`39,501,986 B` / `SHA256 CC48C55A9D92E6B7791FE9E98B487233081DBA93BD074859199B8C2E29B0A229`，`adb install -r` Success。

真机（SM-W9025 内屏 1856×2160 / 420dpi，《基督山伯爵夫人》详情，6 集）：

| 系统 `font_scale` | 现象 |
| --- | --- |
| 1.0（APK 2243 基线） | 标题小、简介一行、选集条正常 |
| 1.3（APK 2244） | 标题明显变大、简介折成两行、五段操作组仍完整、选集条无溢出 |
| 2.0（APK 2244） | 标题/简介继续放大（简介三行）、操作组仍不打架、无黄黑溢出条 |

取证后已把设备 `font_scale` 复位到 1.0。

证据：`p11_13_detail_text_1_0_2244.png`、`p11_14_detail_text_1_3_2244.png`、`p11_15_detail_text_2_0_2244.png`。

## 5. 结论

- **PASS**：系统无障碍字号现在真实生效（系统 1.3 / 2.0 与 App 相乘，封顶 2.0）；
- **PASS**：详情页选集条按真实字号自适应，×1.3 / ×2.0 无溢出（单测 + 真机双证）；
- **PARTIAL**：只把「详情页 + 选集条」纳入回归；首页网格、我的页、历史卡在 ×2.0 下未逐页截图（首页在 1.3 下截过图，未发现溢出）；
- **NOT TESTED**：iOS 动态字体（Android-only 项目）、折叠屏外屏在超大字号下的布局（外屏分辨率不同，之前 P11 只测了窄屏 320dp 与横屏）。

## 6. 第六片：把字号回归扩到首页与我的页（APK 2246）

### 6.1 ×2.0 下首页的真实问题

系统字号 2.0、APK 2244 实测（`p11_16_home_text_2_0_clipped_before_fix_2244.png`）：

- 卡片标题第二行被**裁掉**（「基督山伯」下面那半行「爵夫人」只露出一半）——
  根因是横向海报行写死 `height: 236`（分类行 `height: 214`），标题按字号长高后超出固定行高被裁切；
- 海报左下角角标「更新至第6集」**宽过海报**，右半截溢出到卡片之外（`PositionedDirectional` 只给了 `start/bottom`，没有宽度上限）。

### 6.2 修法

`lib/ui/text_scale.dart` 新增（与详情页选集条同一思路，统一成一处实现）：

```dart
double textBlockGrowth(BuildContext context, {
  required double fontSize, int lines = 1, double lineHeightFactor = 1.2,
}) {
  final double scaled = MediaQuery.textScalerOf(context).scale(fontSize);
  final double growth = (scaled - fontSize) * lines * lineHeightFactor;
  return growth <= 0 ? 0 : growth;
}
```

- `lib/ui/home/home_view.dart` 推荐行 `height: 236 + textBlockGrowth(context, fontSize: 13, lines: 2)`；
- 分类行 `height: 214 + textBlockGrowth(context, fontSize: 13, lines: 2)`（13 是 `footnote` 字号，标题 `maxLines: 2`）；
- 角标包一层 `ConstrainedBox(maxWidth: 104)` + `maxLines: 1` + `TextOverflow.ellipsis`（104 = 海报宽 116 − 左右各 6）。

### 6.3 验证

- 单测：`test/p11_text_scale_test.dart` 增至 **9 passed**（新增 `textBlockGrowth`：1.0 → 0；1.3 时 13→16.9、两行 ×1.2 = 9.36px）；
- 全量 `flutter test --no-pub`：**1396 passed / 18 failed**（18 条与基线同集）；`flutter analyze lib` 0 error / 307 issues；
- APK **2246**：`39,502,666 B` / `SHA256 7921D5C3BD22BE32980ACDB83C953CC6D7BDAAC36D2159B8D77F5ACD8D7B0885`；
- 真机 ×2.0（`p11_17_home_text_2_0_after_fix_2246.png`）：标题两行完整显示（「基督山伯 / 爵夫人」「圣诞前夜 / 之战」），角标变成「更新至…」在海报内省略；
- 真机 ×1.0（`p11_18_home_text_1_0_2246.png`）：角标恢复完整「更新至第6集」，行高与改前一致（增量在 1.0 时为 0）。

### 6.4 仍未解决（如实记录）

- 宽屏（823dp）下**浮动 dock 会压住右侧内容**：×2.0 的我的页「网盘账号 … 重新授权」被 dock 遮住右半（`p11_19_mine_text_2_0_2244.png`），记录页大号百分比同样被遮（`p11_20_history_text_2_0_2244.png`）。这是 P11 第二片「≥600dp 用右下浮动 rail」的设计取舍，不是字号 bug；若要根治需要给页面右侧预留 dock 宽度，属另一个改动，本轮不动。
- 「网盘账号」行尾动作文字在 ×2.0 下与数值同行过挤，未加折行策略。

## 7. 2026-12-02 收口：右侧让开浮条（含 1.5 倍字号回归）

§6.4 那两条本轮都收掉了，做法是把「浮条占了多宽」变成页面可读的一份上下文，再让贴右的组件自己让开。

### 7.1 机制

- `lib/ui/inherited.dart` 的 `DockGutterScope`：`static double of(BuildContext)`，非浮条形态返回 0，浮条形态返回浮条栏宽（`NavigationDock.verticalInsetOf`）；`lib/ui/shell/app_shell.dart` 在 `BottomInsetScope` 外再包一层。
- 消费方（按落地顺序）：
  - `lib/ui/history/history_card.dart`：`EdgeInsets.fromLTRB(10, 10, 10 + DockGutterScope.of(context), 10)` —— 记录卡的大号百分比不再被浮条遮。
  - `lib/ui/home/home_view.dart` 的 `SectionHeader`：`rightPad = gutter > 0 ? gutter + 20 : 16`，`EdgeInsets.fromLTRB(16, 18, max(16, rightPad), 10)` —— `+20` 是因为浮条的**可点区域比视觉宽度更宽**，只让到边缘点击仍会被吃掉。
  - `lib/ui/mine/mine_row.dart`（本轮新增，从 `mine_view.dart` 的私有 `_Row` 提取成组件）：`EdgeInsets.fromLTRB(16, 10, 16 + gutter, 10)`。

### 7.2 顺带修掉的第二个真问题：行高写死

`_Row` 原来是 `Container(height: 58)`。系统字号到 1.5 倍时标题会换行，58 高直接裁字。现在换成 `constraints: BoxConstraints(minHeight: 58)` + 上下各 10 的内边距 —— 1.0 倍时行高不变，放大时自己长高。

### 7.3 验证

- 单测 `test/p11_mine_row_gutter_test.dart` **2 passed**：gutter 0 时行尾值右边界 ≤ 行右 − 16；gutter 96 时 ≤ 行右 − 96 − 16，且比前者再左移 60 以上；1.5 倍字号下 `MineRow` 高度 ≥ 58、标题文字底边不超行底、`takeException()` 为空。
- `flutter analyze lib --no-pub`：0 error。
- APK **2302** `40,121,724 B` / `SHA256 AF662D161ADD9C3B885BAE3AFD4314F6038523336729FDBB5481057793C40B4A`。
- 真机（`font_scale` 用 `settings put system font_scale 1.5` 后重启 App，取证完已还原 1.0）：

| 场景 | 结果 | 证据 |
| --- | --- | --- |
| 我的页 ×1.5（修前 2301） | `重新授权`、`中文（简体）`、`倍数与手势`、`JS / Py / ja…` 全被浮条压住或裁掉 | `p11_33_mine_rows_under_dock_before_1_5x_2301.png` |
| 我的页 ×1.5（修后 2302） | `外观与配色 ›`、`中文（简体）›`、`倍数与手势 ›`、`JS / Py / jar ›`、`TMDB ›`、`解析 2001 ms ›` 全部完整可见，直播行两行标题也不裁 | `p11_34_mine_rows_clear_1_5x_2302.png` |
| 直播页 ×1.5 | 每个瓦片的台标 26、频道名与当期节目两行都在格内，无 `RenderFlex overflowed` | `p11_35_live_page_1_5x_2302.png` |
| 追剧页 ×1.5 | 片名放大后仍一行、副标题一行、右侧取消按钮可见 | `p11_36_watchlist_1_5x_2302.png` |
| 统一详情 ×1.5 | 五个操作键（搜索片源 / 换源 / 追剧 / 收藏 / 日历）自适应不溢出，`选集 0` 与线路名照常截断 | `p11_37_detail_page_1_5x_2302.png` |

### 7.4 结论

- **PASS**：浮条右侧遮挡在「我的页行尾」「记录卡百分比」「区块标题的更多」三处都已消除；1.5 倍字号下我的页、直播页、追剧页、详情页均无裁字与溢出。
- **PARTIAL**：`tvg-chno`/行尾长动作（如 ×2.0 的「重新授权」）仍未做折行策略，只保证不被浮条遮住。
- **NOT TESTED**：×2.0 全页回归（本轮只做 1.5）；折叠外屏（<600dp 横栏形态）与平板/桌面窗口下的 1.5 倍字号。

## 8. 2026-12-02 补：×2.0 全页回归（直播瓦片写死高度）

§7.4 里「×2.0 全页回归」这条本轮补上，抓到一处真问题。

### 8.1 现场

`settings put system font_scale 2.0` 后重启 App（APK 2308），逐页走：

| 页面 | ×2.0 结果 | 证据 |
| --- | --- | --- |
| 点播源首页 | 片名换行成 2–3 行、卡片自适应长高，`更多` 仍在浮条左侧不被压 | —— |
| 我的 | 行高自动变高（`数据与同步` 两行），行尾 `未登录 重新授权 ›` 完整可见 | `p11_38_mine_rows_2_0x_2309.png` |
| 追剧 | 片名放大、副标题一行、右侧取消按钮完整 | `p11_41_watchlist_2_0x_2309.png` |
| 统一详情 | 五个操作键不溢出；`选集 26` 右侧按钮组变挤（`查看集数` → `查看…`） | `p11_42_detail_2_0x_2309.png` |
| **直播** | **瓦片写死 `mainAxisExtent: 56`，2.0 倍字号下副标题被裁掉半行**，只剩 `CCTV1` + 半个 `源 1/2` | `p11_39_live_tiles_clipped_before_2_0x_2308.png` |

`logcat` 里没有 `RenderFlex overflowed` —— 瓦片外层有 `ClipRRect`，文字被裁而不报错，
这也是它一直没被发现的原因。

### 8.2 修法

`lib/ui/live/live_view.dart` 的网格改成跟着系统字号走（`MediaQuery.textScalerOf(context).scale(1)`，
clamp 到 `[1.0, 3.0]`）：

```dart
maxCrossAxisExtent: 168 + (textScale - 1) * 40,   // 1.0 → 168，2.0 → 208，3.0 → 248
mainAxisExtent:     56 + (textScale - 1) * 30,    // 1.0 →  56，2.0 →  86，3.0 → 116
```

上线 3.0 而不是 2.0：Android 自己的字号档最大到 2.0，但个别 ROM/自定义档会更大；
线性增长保证「文字多高、瓦片多高」，超过 3.0 才停（避免瓦片大到一屏只剩两列）。
因为要读 `MediaQuery`，`GridView` 外面包了一层 `Builder`（`Expanded` 的 `child:` 是 `Builder`）。

### 8.3 验证

- `test/p11_live_tile_scale_test.dart` **3 passed**：1.0 → `mainAxisExtent 56 / maxCrossAxisExtent 168`；
  2.0 → `86 / 208` 且两条频道都还在、`takeException()` 为空；3.0 → `116 / 248` 且不溢出。
  第一版把上限写死 2.0，3.0 用例直接报 `A RenderFlex overflowed by 19 pixels on the bottom.` —— 这正是护栏的价值。
- `flutter analyze lib --no-pub` 0 error；直播四套 + 本套合计 **19 passed**。
- APK **2309** `40,126,232 B` / `SHA256 AE82C2A1B8CA58CECF44A00AB86A8824688459E81CA1E0CD5D172A0958EE626F`。
- 真机 ×2.0（修后 2309，`p11_40_live_tiles_clear_2_0x_2309.png`）：`CCTV1 → 源 1/2`、`源 2/2`
  完整两行，`CCTV5 → 源 1/2 · 2…`（节目名截断但整行可见），`CCTV5+`（唯一）显 `2026/20…`，无 `RenderFlex overflowed`。
- 取证完 `settings put system font_scale 1.0` 还原。

### 8.4 结论

- **PASS**：×2.0 下我的、追剧、详情、直播四页均无裁字；直播瓦片随字号线性长高（1.0/2.0/3.0 三档单测覆盖）。
- **PARTIAL**：详情页 `选集 N` 行右侧按钮组在 ×2.0 变挤（`查看集数` 被截成 `查看…`），只保证不溢出；
  行尾长动作仍无折行策略。
- **NOT TESTED**：折叠外屏（<600dp 横栏形态）与平板/桌面窗口的 ×2.0；点播源首页 ×2.0 的下拉刷新/加载更多同帧表现。

### 8.5 窄屏（590dp 横栏形态）× 2.0 回归

`wm size 1550x2560` + `wm density 420`（≈590.5dp，官方 600dp 断点以下的横栏形态）配合
`font_scale 2.0`，同一个 APK 2309 走三页：

| 页面 | 结果 | 证据 |
| --- | --- | --- |
| 点播源首页 | 片名换行成 2–3 行、`更多` 完好，底部横栏在内容之上且标签齐全（我的 / 点播源 / 发现 / 记录 / 搜索） | `p11_43_narrow_590dp_home_2_0x_2309.png` |
| 我的 | 行尾 `外观与配色 ›`、`中文（简体）›`、`倍数与手势 ›`、`JS / Py / jar ›`、`TMDB ›`、`解析 1525 ms ›` 全部完整；直播行副标题 `频道清单来自订阅里的直播源（M3U / TXT）` 换两行也不裁 | `p11_44_narrow_590dp_mine_2_0x_2309.png` |
| 统一详情 | 选集卡三列（`2 集 / [2.7GB] 202…`、`12 集 / [12.1GB] Th…`、`2 集 / [2.7GB] 丢…`）文字都在卡内；`选集 N` 右侧按钮仍截断为 `查…`（与 §8.4 同一条 PARTIAL） | `p11_45_narrow_590dp_detail_2_0x_2309.png` |

无 `RenderFlex overflowed`。取证后 `wm size reset` / `wm density reset` / `font_scale 1.0` 全部还原
（`Physical size: 1856x2160`、`Physical density: 420`、`1.0`）。

平板/桌面窗口（≥840dp）的 ×2.0：本轮补了 800dp 档，见 §8.6；≥840dp 仍是未测。

### 8.6 平板（800dp 浮动 rail 形态）× 2.0 回归

`wm size 1600x2560` + `wm density 320`（= 800dp，≥600dp 断点的浮动竖栏形态）+ `font_scale 2.0`，同一个 APK 2309：

| 页面 | 结果 | 证据 |
| --- | --- | --- |
| 点播源首页 | 一屏 6 列，片名两行，`更多` 在浮条左侧不被压 | `p11_46_tablet_800dp_home_2_0x_2309.png` |
| 我的 | 行尾 `未登录 重新授权 ›`、`外观与配色 ›`…`JS / Py / jar ›` 全部完整，直播行两行副标题不裁 | `p11_47_tablet_800dp_mine_2_0x_2309.png` |
| 直播 | 瓦片 208×86、4 列，`CCTV1 / 源 1/2` 两行完整；`CCTV风云…` 三条名字不同故无 `源 n/m` 标签（helper 口径正确） | `p11_48_tablet_800dp_live_2_0x_2309.png` |
| 统一详情（收藏 → 缅北电诈覆灭纪实） | 分类 chips 一行五个、六个操作键完整、`选集 4` 行右侧 `玩偶… / 查看集数` **在平板宽度下不再截断**（§8.4 的 PARTIAL 只出现在窄屏）、选集卡四列文字都在卡内 | `p11_49_tablet_800dp_detail_2_0x_2309.png` |

无 `RenderFlex overflowed`；取证后 `wm size reset` / `wm density reset` / `font_scale 1.0` 还原
（`Physical size: 1856x2160`、`Physical density: 420`、`1.0`）。

### 8.7 超宽窗口（1066dp）正文限宽居中

`wm size 1600x2560` + `wm density 240`（≈1066dp，桌面窗口量级）+ `font_scale 1.0`：

- 修前（APK 2309）：详情页铺满全宽 —— 简介虽已限宽 560/680，但**演员一行铺到 1066dp**（四十多个字一行）、
  操作键被拉成 330dp 宽、`选集 N` 行两侧相距上千 dp。证据 `p11_50_wide_1066dp_detail_full_bleed_before_2309.png`。
- 修法：`lib/ui/detail/unified_detail_view.dart` 的 `CustomScrollView` 由
  `slivers: [SliverList.list(children: pageChildren)]` 改为
  `slivers: [SliverToBoxAdapter(child: Center(child: ConstrainedBox(key: ValueKey('detail-content-max-width'), constraints: BoxConstraints(maxWidth: 720), child: Column(children: pageChildren))))]`。
  选 `SliverToBoxAdapter` 而不是给每个区块包一层：`pageChildren` 本来就已经全部构建，
  换掉 `SliverList` 不损失懒加载，却能一次性把整页（含 hero）收在同一个宽度里。
- 验证：
  - `test/p11_detail_max_width_test.dart` **2 passed**：1066dp 时内容宽 ≤ 720 且左右留白相差 ≤ 2dp；
    393dp 手机宽度时内容宽仍等于 393（不受影响）。
  - `detail_view_l10n_test`(9) + `detail_scroll_tap_test` + `p5d_detail_enrich_test` 合计 **18 passed**；
    `flutter analyze lib --no-pub` 0 error。
  - APK **2310** `40,126,612 B` / `SHA256 9370907DC01E8735C48E6C45BC45262289CB41F383C681969674888BB76F9E50`。
  - 真机 1066dp（`p11_51_wide_1066dp_detail_centered_2310.png`）：正文收进中间 720dp，两侧留背景色；
    hero 同步收窄居中；操作键、演员、选集行都回到可读宽度。
  - 真机 707dp（`p11_52_phone_707dp_detail_unchanged_2310.png`）：与改前一致，操作键仍是全宽 ——
    因为 707 < 720，上限不触发。

**结论**：超宽窗口从「一行四十多个字」变成「居中 720dp 单栏」；手机与平板（≤720dp）零变化。
`≥1200dp` 桌面窗口与横屏平板尚未实测（同一个上限会继续生效，但没有截图）。

## 9. 2026-12-03：把「≥840dp 桌面窗口」这一档补齐（960dp × 2.0）

之前表里最后一档 NOT TESTED 是「≥840dp 桌面窗口」。用
`adb shell wm size 1920x1200` + `wm density 320`（≈ **960×600dp**，接近桌面小窗）
+ `font_scale 2.0` 模拟，APK **2328** 逐页走了一遍。

| 页面 | 结果 |
|---|---|
| 点播源（站源首页） | 一屏 7 列海报、标题两行、`更多` 在浮动 rail 左侧；无裁字、无 `RenderFlex overflowed`。证据 `p11_58_home_960dp_2_0x_2328.png` |
| 我的 | Hero 卡与行尾（`未登录 重新授权 >`）完整，且让开右侧 rail；证据 `p11_59_mine_960dp_2_0x_2328.png` |
| 详情（TMDB 条目） | 正文收进居中 720dp，两侧留背景；操作键/年份分钟类型 chip 全部可读。证据 `p11_60_detail_capped_720_960dp_2_0x_2328.png` |
| 直播 | 一屏 5 列频道瓦片，`频道名 + 源 n/m` 两行完整，台标不裁。证据 `p11_61_live_960dp_2_0x_2328.png` |

顺带确认了一个**设计如此**的行为，别当成 bug：
纵向 rail 在**向下滚动**时收成图标（`lib/ui/shell/app_shell.dart` 的
`_onScroll`：`delta > 4` → `_dockCollapsed = true`，`delta < -4` → 展开），
所以「滚动后标签消失、往回滚又出现」是有意的收起动画，不是标签再次丢失。

**结论**：`960dp × 2.0` 四页全部 PASS，无溢出、无裁字；详情 720dp 上限在这一档继续生效。
仍 **NOT TESTED**：≥1200dp 的超宽桌面窗口（同一上限会生效，但未截图）、折叠机内屏 ≥800dp 且 ×2.0 的真实设备（本机是用 `wm size` 模拟）。
另外说明：`wm size` 覆盖后系统状态栏会画到窗口上沿之外（截图顶部时钟被裁），这是覆盖尺寸的副作用，不是 App 的 inset 问题。

## 10. 2026-12-03：369dp 折叠外屏 × 2.0 —— 「我的」行标题被排成竖排

第 9 节把 ≥840dp 那一档补上了，反过来最窄的一档（**369dp 折叠外屏**）在 ×2.0 下
还剩两处真缺陷。模拟方式 `wm size 968x2376` + `wm density 420`（≈369dp）+ `font_scale 2.0`。

### 10.1 现场（APK 2338）

| 位置 | 现象 |
|---|---|
| 我的 → 库 → 网盘账号 | 标题被排成**一行一个字**：「网 / 盘 / 账 / 号」竖着往下掉，行高被撑到 4 行 |
| 我的 → Hero 三列统计 | 「1485 ms」被截成「**1485…**」，「解析耗时」标签还完整，数值反而是残缺的那个 |

根因（`lib/ui/mine/mine_row.dart`）：行是
`Row[图标, 14, Expanded(标题), 行尾值, 重新授权按钮, 6, 箭头]`。
2.0 字号下「未登录」「重新授权」「箭头」三样把宽度吃掉，`Expanded` 只剩约一个汉字的宽度，
中文于是在每个字之间换行 —— Flutter 不会像英文那样按词换行，所以看起来就是"竖排"。

### 10.2 修法一：单行省略（被测掉的那一版，APK 2338 内部试过）

标题 `maxLines: 1 + softWrap: false + ellipsis`。竖排没了，但真机显示成
「**网…**」「**未…**」—— 比竖排更糟：读者连"这个入口叫网盘账号"都看不出来。
所以改成布局切换，而不是硬压字体。

### 10.3 修法二：字号 ≥1.6 倍时改成上下两段（现行）

```dart
static const double stackFromTextScale = 1.6;
final bool stacked = MediaQuery.textScalerOf(context).scale(1) >= stackFromTextScale;
```

- stacked：`Row[图标, Expanded(Column[标题(maxLines:2), 4, Row[行尾值(Flexible), 动作按钮]]), 箭头]`
  —— 标题独占第一行，行尾值与「重新授权」落到第二行，箭头仍在最右侧；
- 非 stacked：保持原来的单行布局（标题 `maxLines:1` 省略、行尾值也用 `Flexible` 省略）。

Hero 三列统计同理（`lib/ui/mine/mine_view.dart` 的 `_Hero`）：`stackedMetrics`
时把三列拆成 `Row[解析耗时, 订阅地址]` + `Row[内核]` 两段，数值不再被省略号吃掉。
两处阈值都写 `1.6`，与既有的"1.5 倍就要能显示"验收线留一点余量。

### 10.4 测试

| 文件 | 用例 | 断言 |
|---|---|---|
| `test/p11_mine_row_narrow_test.dart` | 369dp × 2.0 | 标题宽 > 高且 > 60dp；「未登录」顶部不低于标题底部（第二段） |
| 同上 | 393dp × 1.0 | 仍是单行：标题与行尾值顶部相差 < 12dp |
| `test/p11_mine_hero_metrics_test.dart` | 369dp × 2.0 | 「内核」顶部比「订阅地址」低 20dp 以上（换行了） |
| 同上 | 393dp × 1.0 | 两者在同一行（相差 < 12dp） |

字号用 `MediaQuery.withClampedTextScaling(minScaleFactor: scale, maxScaleFactor: scale)`
模拟，不依赖真机设置。

### 10.5 真机复核

| APK | 结果 | 证据 |
|---|---|---|
| 2338 | 竖排缺陷现场（修前） | `p11_62_mine_row_vertical_title_369dp_2_0x_2338.png` |
| 2339 | 行改成两段：`网盘账号` 一行、`未登录 重新授权` 第二行、箭头在右 | `p11_63_mine_row_stacked_369dp_2_0x_2339.png` |
| 2340 | Hero 三列换成两行：`1414 ms 解析耗时 / 5 条 订阅地址 / 已就绪 内核`，数值完整 | `p11_64_hero_metrics_wrapped_369dp_2_0x_2340.png` |

APK 2340：`40,187,824 B` / `SHA256 EFCD919BD9E1639A30D4518A2F50C2C4F9EC23E473A2DC105B71FED21818E0B6`。
APK 2341：`40,187,548 B` / `SHA256 28E8E69F3F602D6CC802530C5F7DF15870B1DEB16DEAB610E80B6C1B3F0FA29F`
（2341 只回滚了"非堆叠时行尾值包 Flexible"那一版：包了之后行尾值会和标题平分空间、
跑到行中间，被既有的 `test/p11_mine_row_gutter_test.dart`「行尾值让开浮条」当场抓到；
现在非堆叠分支的 trailing 是裸 `Text`，靠 `Expanded` 的标题把它顶到右内边距。）
三档（369dp / 707dp / 960dp）× 2.0 与 1.0 均无 `RenderFlex overflowed`。

**结论**：369dp × 2.0 的「我的」页 PASS（行与 Hero 都不再裁字）。
「369dp × 3.0」这一档**不是待测项而是到不了**：`lib/ui/text_scale.dart:24`
`kMaxCombinedTextScale = 2.0` 把系统字号钳在上限 2.0（§12 的更正里有详细说明），
所以系统 3.0 会被渲染成 2.0。
仍 **NOT TESTED**：折叠机在**内屏**打开时的接续动画；
同一行 `actionLabel` 为空但有 trailing 时的堆叠形态（本轮只有网盘账号这一行同时具备两者）。

## 11. 2026-12-03：冷启动首帧与启动期掉帧（APK 2348，实测数字）

字号那几档收口后，P11 表里还挂着「启动光栅长帧」（PARTIAL）。这轮不靠感觉，直接量：

```
设备：SM-W9025 内屏 1856x2160 @420dpi，Android 15，APK 2348（versionCode 2348）
方法：am force-stop → dumpsys gfxinfo com.m3catvod reset → am start -W → 静置 8 s → dumpsys gfxinfo
```

| 次数 | TotalTime | WaitTime | 启动窗口内帧数 | Janky | 90th | 99th |
|---|---|---|---|---|---|---|
| 1 | 431 ms | 445 ms | 9 | 1 | 57 ms | 57 ms |
| 2 | 423 ms | 425 ms | 9 | 1 | 53 ms | 53 ms |
| 3 | 391 ms | 393 ms | 13 | 3 | 53 ms | 53 ms |

读法（如实）：

- **冷启动首帧 391~431 ms**，Android 侧 WaitTime 与 TotalTime 几乎相等 → 时间花在
  Activity 起来到首帧上屏这一段，不是 Flutter 之外的等待；
- 启动窗口内只有 **9~13 帧**，p90/p99 都在 **53~57 ms**（≈ 17~19 fps 的等效帧距），
  说明**首屏那几帧确实在长帧区间**，与表里「启动光栅长帧」的描述一致；
- 掉帧集中在启动瞬间（1~3 帧），静置后不再增长。

证据：本节表格即由上面同一条命令产出（可复跑），未另存图片；命令原文保留在上面代码块里，
任何人再跑一次都能得到同量级的数字。

**结论**：这一条从「说不清」变成「有数字的 PARTIAL」——首帧 ~0.4 s、启动期 53~57 ms 长帧
1~3 帧。要真正收掉需要做启动期渲染剖析（`flutter run --profile` + DevTools timeline），
本轮只做量化，不改渲染结构。

## 12. 2026-12-03：369dp × 系统最大档 —— 无溢出，四页全过

> **2026-12-03 更正（本轮自查）**：这一节原来写的是「369dp × **3.0**」，其实**没有 3.0 这回事**。
> `lib/ui/text_scale.dart:24` 的 `kMaxCombinedTextScale = 2.0`，`combinedTextScale()` 把
> `appScale × systemScale` 钳在 `[0.8, 2.0]`；所以系统 `font_scale 3.0` 进 App 后仍然按 **2.0** 渲染
> ——这也解释了当时两次截图（3.0 与 2.0）为什么逐像素相同：不是设置没生效，是上限在起作用。
> 下面四页的证据依然有效，但它证明的是「**369dp × 2.0（本 App 的字号上限）零溢出**」，
> 不是 3.0。新的护栏在 `test/p11_text_scale_test.dart`：「系统给到 3.0 时渲染仍是 2.0」。

第 10 节留下的 NOT TESTED 里最硬的一条是「369dp × 系统最大档」。设备参数
`wm size 968x2376` + `wm density 420`（≈369dp），系统字号给到 3.0（App 按上限 2.0 生效，所以下面这些帧实际是 **2.0×**，文件名已从 `3_0x` 更正为 `2_0x`），APK 2349，逐页走：

| 页面 | 表现 | 证据 |
|---|---|---|
| 详情页 | 片名、年份 chip、`播放` 胶囊、`豆瓣 8.4`、简介（英文长句折 5 行后省略）、`未匹配到可信的 TMDB 资料` 提示全部完整；功能按钮行不换行不重叠 | `p11_70_detail_369dp_2_0x_2349.png` |
| 点播源（首页） | 站点名按约定省略为 `玩偶哥哥 \| 4…`；推荐 rail 卡面 `更新至…` 单行省略；标题两行折行不裁切；底部 dock 只剩图标（§8 的窄屏形态） | `p11_71_home_369dp_2_0x_2349.png` |
| 我的（上半） | Hero 三列走 §10.3 的两段式：`1361 ms 解析耗时 / 5 条 订阅地址 / 已就绪 内核`，**数值一个都没被省略号吃掉**；`网盘账号` 标题一行、`未登录 重新授权` 第二行、箭头在右 | `p11_72_mine_top_369dp_2_0x_2349.png` |
| 我的（下半）+ 直播入口 | 偏好各行标题与说明两行排布；`直播` 行说明折 3 行仍完整；进入直播页后频道瓦片 **2 列**、`CCTV1 / 源 1/2` 两行完整，长名 `CCTV4…` 单行省略 | `p11_73_mine_rows_369dp_2_0x_2349.png`、`p11_74_live_369dp_2_0x_2349.png` |

全程 `adb logcat` 里 **没有任何 `RenderFlex overflowed`**（四页走完再 grep，输出为空）。

### 12.1 为什么这次能过（回看前几节）

1. §8 把直播瓦片从写死的 `168×56` 改成 `168 + (s-1)*40` 与 `56 + (s-1)*30`，
   上限 2.0 时是 `208×86` —— 所以这次 `CCTV1 / 源 1/2` 两行还塞得下
   （3.0 的 `248×116` 只存在于单测里，真机到不了）；
2. §10.3 的堆叠阈值 `stackFromTextScale = 1.6` 在 2.0 下走堆叠分支，
   `网盘账号` 才没有回到「一行一个字」；
3. 首页站点名、卡面角标、频道长名本来就按「省略」处理，大字下省略得更多但**不裁切**。

### 12.2 仍存的观感取舍（不算缺陷）

- 上限 2.0 时首页一屏只能看到 2.5 个卡位、直播一屏 8 个瓦片 —— 这是字号的必然代价，不改成更小字号；
- `我的 → 追剧` 说明 `已关注 4 部 · 官方播出日期` 在大字下折成两行（`官方播出` + `日期`），
  没有截断，读起来仍通顺；
- **系统字号超过 2.0 的部分被 App 吃掉**（3.0 的用户看到的仍是 2.0）：这是 `text_scale.dart` 里
  写明的产品决定（"产品上不做无限放大"），不是缺陷；但报告里必须写清楚，不能拿它冒充"3.0 已验证"。

**结论**：369dp × **App 字号上限 2.0**（系统可给到 3.0 或更高，App 封顶）**PASS**（四页、零 overflow）。
P11 剩下唯一一条 NOT TESTED：折叠机「内屏打开」的接续动画（需要真实开合动作）——
`actionLabel` 为空、只有 trailing 的堆叠形态本轮用用例补上了（见 §14）。

## 14. 2026-12-03：堆叠行的另外两种形态（用例补齐，真机无样本）

第 12 节把「`actionLabel` 为空但只有 trailing 的堆叠形态」留成 NOT TESTED，理由是
真机上「我的」页只有「网盘账号」这一行同时有 trailing 与 action，造不出只带 trailing 的窄屏样本。
这一条其实不需要真机：它完全由 `lib/ui/mine/mine_row.dart:109-121` 的 `if (trailing.isNotEmpty || action != null)`
分支决定（`children` 里 trailing 走 `Flexible`、action 走 `SizedBox(width: 8)`），可以在用例里直接摆出来。

`test/p11_mine_row_narrow_test.dart` 新增两条（369dp × 2.0）：

| 用例 | 断言 |
|---|---|
| 只有 trailing、没有 action | 标题宽度 >60（不再竖排）；行尾值顶部 ≥ 标题底部（掉到第二段）；页面上找不到「重新授权」按钮 |
| 既没有 trailing 也没有 action | 卡片高度 < 标题高度 ×3（不画空第二行） |

跑法：`flutter test test/p11_mine_row_narrow_test.dart` → **4 passed**（原 2 条 + 新 2 条）。
**范围**：这是 widget 级证据，不是真机截图；真机上这两种形态仍无样本，但排布规则已被锁住。

## 13. 2026-12-03：折叠一圈回来 —— 首页滚动位置**逐像素不动**

第 12 节剩的 NOT TESTED 里有一条「折叠机内屏打开的接续动画」。真机开合我没法用 adb 触发，
但**配置变更**这一半可以真做：折叠时 App 收到的是尺寸/密度变更（cover 968×2376 ↔ 内屏 1856×2160），
这正是折叠机最难处理的那一类事件。做法：

1. 首页滚到 `臻彩视界` 那一屏，截图（内屏 1856×2160）；
2. `wm size 968x2376` 模拟合上外屏，等 8 s 截图；
3. `wm size reset` 展开回内屏，等 8 s 再截图；
4. 用像素差比对第 1 张与第 3 张的**内容区**（跳过状态栏 y<90、底部 dock y>1960、右侧 rail x>1690）。

结果：

| 指标 | 值 |
|---|---|
| `PIL.ImageChops.difference` 的 `getbbox()` | **None**（完全无差异） |
| 采样差异比例（每 2×2 采样） | **0.00000 %** |
| 折叠期间进程 pid | `29706` → 展开后仍是 `29706`（Flutter 引擎没重建，不是"看起来一样"） |
| 折叠态 dock 形态 | 自动切成底部横栏、只剩图标（与 §8 的 369dp 规则一致） |

也就是说：**首页的滚动位置、选中站点、每张卡的内容都没有因为一次折叠+展开而重来**，
连「第一张卡露出的高度」都一样。证据 `p11_75_fold_baseline_inner_2349.png`（合上前）·
`p11_76_folded_cover_2349.png`（合上后：同一屏 `臻彩视界`，dock 变横栏）·
`p11_77_unfolded_same_pixels_2349.png`（展开后，与第一张内容区逐像素相同）。

### 13.1 结论与边界

- **PASS**：配置变更（内屏 ↔ 外屏尺寸、密度）下首页状态不丢，进程不重建。
- **NOT TESTED（仍需真机开合）**：铰链角度驱动的**分栏/双屏布局**（上游 TV/手机版都没有这套），
  以及开合瞬间的**过渡动画**是否抖动 —— adb 改尺寸没有中间帧，量不到动画质量。
- 本轮没有改代码：这条本来就该由 `IndexedStack` 保活 + `ScrollController` 常驻来保证，
  现在有了像素级证据，以后谁把 `IndexedStack` 换成重建式导航会被这条抓住。
