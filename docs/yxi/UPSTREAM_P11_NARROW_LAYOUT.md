# P11 第一片：窄屏适配（回归测试抓到的真实溢出）

## 1. 怎么发现的

不靠肉眼。新增 `test/p11_narrow_detail_test.dart`，把真实 `UnifiedDetailView` 放进 **320 / 360 / 412 dp** 三种宽度（dpr 2.0）渲染，站源名故意给到 30 个字，作品 24 集：

```dart
final TvBoxSite site = TvBoxSite(
  key: '玩偶',
  name: '玩偶哥哥 | 4K弹幕 | 这是一个特别长的站源名字用来挤爆标题行',
  type: 3,
  api: 'csp_WoGG',
);
```

第一次运行（修前）：

```
00:00 +0: 宽度 320dp 不溢出
Expected: null
  Actual: FlutterError:<A RenderFlex overflowed by 75 pixels on the right.>
00:01 +0 -1: 宽度 320dp 不溢出 [E]
00:01 +0 -1: 宽度 360dp 不溢出
Expected: null
```

## 2. 根因

`lib/ui/detail/unified_detail_view.dart:911` 的选集标题行：

```dart
final Widget episodeHeader = Row(children: <Widget>[
  Text(_s(context).id('选集')), const SizedBox(width: 8), Text('${firstEpisodes.length}'),
  const Spacer(), episodeActions,
]);
```

`episodeActions` 是 `ConnectedButtonGroup(height: 34, showLabels: true, compact: true, …)`。`compact` 只让它用 `MainAxisSize.min` **按内容宽度**排，段内 `Text` 虽然有 `overflow: TextOverflow.ellipsis`，但外层 `_Segment` 拿到的是无界宽度约束 —— ellipsis 永远不会触发，整行只能溢出。

站源名此前只按**字数**截断（10 字 + `…`），10 个汉字 ≈ 140dp，加图标与另两段，320dp 宽度下必然放不下。

## 3. 修法（两处，都很小）

1. `lib/ui/widgets/connected_button_group.dart` 新增 `final bool shrinkToFit`（默认 false，其它紧凑组行为不变）：为 true 时每段包 `Flexible(fit: FlexFit.loose, child: segmentAt(i))`，段因此拿到有界 maxWidth，段内 `Flexible` 文本才会真的 ellipsis。
2. `lib/ui/detail/unified_detail_view.dart`：选集组的 `compact: true` 旁加 `shrinkToFit: true`；标题行里 `episodeActions` 改为 `Flexible(child: episodeActions)`，让它吃掉剩余宽度并向内压缩。

**没有**删掉任何入口、没有把文字改成图标兜底、没有用 `FittedBox` 缩放文字 —— 宽度够时标签照旧显示。

## 4. 验证

修后：

```
00:00 +0: 宽度 320dp 不溢出
00:01 +1: 宽度 360dp 不溢出
00:01 +2: 宽度 412dp 不溢出
00:01 +3: All tests passed!
```

- 详情相关五套（`detail_scroll_tap`、`detail_view_l10n`、`detail_episode_media`、`p2e_expressive`、`p10_resume_button`）**34 passed**
- 全量 `flutter test --no-pub`：**1289 passed / 18 failed**（18 条为仓库既存失败，集合不变）
- `flutter analyze lib --no-pub`：**0 error**

真机（SM-W9025，`adb shell wm size 640x1280` + `wm density 320` ≈ 320 dp）：

| 宽度 | 结果 |
| --- | --- |
| 320dp 首页 | 两列正常，无溢出条纹 |
| 320dp 详情 | 选集行右侧组自动压缩为图标形态，`选集 0` 与组都在屏内，无 overflow |
| 恢复 1856×2160 / 420dpi | 同一页右侧组**标签完整显示**（`站源｜AI剧|弹幕` + `查看集数`） |

取证后已 `wm size reset` / `wm density reset` 恢复物理分辨率。

## 5. 产物

- 改动文件：`lib/ui/widgets/connected_button_group.dart`、`lib/ui/detail/unified_detail_view.dart`、新增 `test/p11_narrow_detail_test.dart`
- APK **2221**：`39,345,606 B` / `SHA-256 3924001DFC4721E0AE9F34420B77221321F6EA5F1B9B0672BAA5FCFF04484AD4`，`versionCode=2221`，装机 Success（2220 是同一逻辑的未格式化构建，最终交付以 2221 为准）
- 证据：`docs/evidence/upstream_p11/p11_1_narrow_320dp_home_2221.png`、`p11_2_narrow_320dp_detail_group_compressed_2221.png`、`p11_3_full_width_detail_labels_intact_2221.png`

## 6. 如实标注

- **PASS**：320/360/412dp 详情页不再溢出；宽度充足时标签不被牺牲；单测可复现（修前必红、修后必绿）。
- **PARTIAL**：320dp 下右侧组退化为纯图标（文字被 ellipsis 吃掉），可点可读语义仍在 `Semantics.label`，但**可见文字丢失** —— 若要保留文字需要改「窄屏折叠成「…」菜单」，属后续片。
- **NOT TESTED**：`480–600dp` 平板横屏、折叠屏半展开；首页在 320dp 下右侧悬浮 dock 会压住第三列卡片（本轮只记录，未修）。

## 7. 第二片：窄屏下 dock 不再压住卡片

上一片只记录没修的问题：320dp 首页右侧纵向浮动 dock 悬在卡片上，第三列被盖住（`p11_5_before_2220_floating_dock_covers_card.png`）。

**修法**（`lib/ui/shell/app_shell.dart`）：把「是否浮动」抽成纯函数，宽度不够就退回底部横向栏：

```dart
const double kFloatingDockMinWidth = 600;

bool verticalDockFor({
  required bool innerDisplay,
  required double width,
  required String navMode,
}) => innerDisplay && width >= kFloatingDockMinWidth && navMode != 'horizontal';
```

- `_dock` 的 `vertical` 判定、`PositionedDirectional` 分支、`BottomInsetScope.inset` 全部改用这个函数的结论。
- 阈值只看**窗口可用宽度**，不看机型/内外屏型号；外屏本来就是横向，不受影响。

**验证**：`test/p11_dock_policy_test.dart` **3 passed**（707/600 → 浮动；320/450/599 → 不浮动；横排导航或外屏 → 不浮动）。

真机（2222）：

| 场景 | 结果 |
| --- | --- |
| 640×1280 @320dpi（320dp） | dock 变成底部横向栏，三列卡片完整可见（`p11_4_narrow_320dp_dock_moved_to_bottom_2222.png`） |
| 恢复 1856×2160 @420dpi | 仍用右下角纵向浮动 rail（`p11_6_full_width_still_floating_dock_2222.png`） |

APK **2222**：`39,346,446 B` / `SHA-256 8AC9EA25011F46A2E385BC00F519A187122E25D920D0EB8496E7704A5947D0C0` / `versionCode=2222`，装机 Success。

如实标注：横向 dock 仍按既有 `BottomInsetScope` 留出底部内边距，**没有**改成挤压布局；折叠屏半展开（宽 600–700dp）在这台机器上无法物理模拟 → NOT TESTED。
## 8. 第三片：横屏布局 + 可复核的滚动帧数据

### 8.1 横屏（2160×1856 @420dpi ≈ 823×707dp）

首页一次显示 6–7 张海报（竖屏 5 张），标题栏与 dock 位置正常：宽度 823dp ≥ 600 → 仍用右下角浮动 rail，与第 7 节的策略一致（`p11_8_landscape_home_6_columns_2223.png`）。没有横向溢出条纹。

### 8.2 为什么不用 `dumpsys gfxinfo`

```
Total frames rendered: 0
Janky frames: 0 (0.00%)
50th percentile: 4950ms
```

这个 Flutter/Impeller 组合的呈现不走 Skia 的 gfxinfo 统计，读数恒为 0 —— 用它报「流畅」是假数据。改成 Flutter 自己的 `SchedulerBinding.addTimingsCallback` 采集 `FrameTiming.totalSpan`。

### 8.3 新增采集与口径

- `lib/diag/frame_stats.dart`：`FrameStats`（窗口默认 3s，逐帧累积后写一行 `FRAME_STATS …` 到设备 `source_03_b.log`；**只有 `--dart-define=M3_FRAME_STATS=true` 构建才会启动回调**，正式包零开销）。
- 口径抽成纯函数 `FrameSummary summarizeFrames(List<int> totalMicros, {int budgetMicros = 16667})`：最近秩分位数 + 「超过两帧预算」记卡顿帧（60Hz=33.4ms；120Hz 传 `budgetMicros: 8333`）。
- `test/p11_frame_stats_test.dart` **6 passed**：空输入、分位数最近秩、33.4ms 边界、120Hz 预算、单帧、日志格式。

### 8.4 真机数据（APK 2223，连续 8 次快速滑动）

横屏：

| 窗口 | 帧数 | p50 | p90 | p99 | worst | 卡顿帧 |
| --- | --- | --- | --- | --- | --- | --- |
| 启动+首滚 | 332 | 2.6ms | 4.9ms | 45.2ms | **271.4ms** | 4（1.2%） |
| 滚动中 | 354 | 5.4ms | 7.1ms | 15.8ms | 25.4ms | 0 |
| 滚动中 | 267 | 3.5ms | 6.9ms | 8.5ms | 19.1ms | 0 |
| 停止后 | 100 | 6.7ms | 10.0ms | 12.7ms | 12.9ms | 0 |
| 再滚 | 362 | 6.0ms | 8.0ms | 9.8ms | 19.8ms | 0 |

竖屏：

| 窗口 | 帧数 | p50 | p90 | p99 | worst | 卡顿帧 |
| --- | --- | --- | --- | --- | --- | --- |
| 启动+首滚 | 330 | 3.2ms | 5.0ms | 27.4ms | **51.3ms** | 3（0.9%） |
| 滚动中 | 355 | 5.2ms | 7.3ms | 12.7ms | 41.9ms | 1（0.3%） |
| 滚动中 | 354 | 5.5ms | 6.0ms | 12.0ms | 33.1ms | 0 |
| 停止后 | 294 | 6.1ms | 8.4ms | 15.6ms | 20.1ms | 0 |
| 再滚 | 361 | 6.7ms | 8.3ms | 11.7ms | 17.1ms | 0 |

原始行留档：`docs/evidence/upstream_p11/p11_7_frame_stats_device_2223.txt`。

**结论**：稳态滚动 p90 ≤ 10ms、0–1 个卡顿帧，属于流畅；**首帧窗口有一记 271ms（横屏）/ 51ms（竖屏）的长帧**，是启动首次布局 + 多张海报解码导致的真实卡顿，尚未优化 → 标 PARTIAL 并留作下一片。

### 8.5 产物

- 改动：`lib/diag/frame_stats.dart`（新增）、`lib/main.dart`（一行启动，受编译开关控制）、`test/p11_frame_stats_test.dart`（新增）
- APK **2223**（带帧统计开关的诊断包）：`39,352,018 B` / `SHA-256 CFC996151859DB5B75E594CC2FB6AFAAF606ABC5CDF5407A36B93D05A8B2EA60` / `versionCode=2223`，装机 Success
- 取证后已 `wm size reset` / `wm density reset`
## 9. 第四片：启动长帧到底卡在哪（把 271ms 拆开）

上一片只知道「启动有一记长帧」。这一片先加拆分，再按数据决定修法，**不猜**。

### 9.1 新数据：长帧卡在光栅化，不在布局

`FrameStats` 增加 `first_frame` 与 `slow[i]` 两行（build / raster / total 分开）：

```
FRAME_STATS first_frame build=0.0ms raster=51.0ms total=63.0ms since_start=255ms
FRAME_STATS slow[1] build=0.4ms raster=148.8ms total=217.1ms
FRAME_STATS slow[2] build=6.8ms raster=2.9ms total=171.9ms
```

结论明确：最坏那帧 `build=0.4ms`、`raster=148.8ms` —— **布局几乎不花时间，卡在光栅化**。
所以「优化 widget 结构 / 减少 rebuild」对这个问题无效，改了也只会是假优化。

### 9.2 一次按数据的尝试，以及它为什么被回退

按「首屏十几张封面同帧出图 → 光栅化排队」的假设，做了 `ImageLoadGate`（同时最多 4 张
`VodImage` 真正挂载，其余先显示骨架），真机复测：

| 指标 | 改前 | 错峰后 |
| --- | --- | --- |
| first_frame raster | 51.0ms | **106.7ms** |
| 最坏帧 total | 217.1ms | **290.7ms** |

**变差**。说明瓶颈不是并发图片数量（骨架本身也要画渐变），假设被证伪 ——
`git checkout` 回退 `vod_image.dart`、删除 `image_load_gate.dart` 与其测试，
工作区只保留**证明有效**的那部分（拆分打点）。

### 9.3 当前状态与下一步

- PASS：启动长帧已被定性为 raster 侧（数据留档 `p11_9_first_frame_breakdown_2225.txt`）。
- PARTIAL：271ms / 217ms 长帧**尚未降低**；错峰方案证伪。
- 下一步方向（按优先级）：①首屏是否必须同帧画满两行（可先画一行 + 占位）；②Impeller 首帧管线预热；③封面 fadeIn 与骨架渐变叠加的画层数。三条都能用同一套 `FRAME_STATS` 数据判断真假，不再靠感觉。
### 9.4 第二个被证伪的假设：封面 fadeIn

`lib/ui/widgets/vod_image.dart:76` 的 `fadeInDuration: 160ms` 会在这 160ms 内每帧多一层
不透明度合成。改成 `Duration.zero` 后同一路径复测：

| 指标 | 基线（2225） | 去掉 fadeIn（2227） |
| --- | --- | --- |
| first_frame raster | 51.0ms | **105.1ms** |
| 最坏帧 total | 217.1ms | **247.9ms** |

同样没有改善（首帧 raster 反而翻倍）。**结论**：启动光栅化开销不是「图层数 / 图片并发数」
能解释的，两个最直观的假设（错峰挂载、去掉淡入）都被同一套 `FRAME_STATS` 数据否掉，
两处改动均已 `git checkout` 回退，仓库里只留打点与结论。

诚实结论：**启动首帧 ~50–105ms、最坏帧 ~217–290ms 的抖动仍未消除**，它属于
Impeller 首帧管线 + 首屏内容量的组合成本；要真正解决需要改首屏内容策略（例如首帧只画
一行 + 其余延后一帧），这会改变视觉呈现，需产品确认后再做，因此本阶段标记 PARTIAL。