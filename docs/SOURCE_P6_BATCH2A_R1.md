# MAZHA · P6-BATCH2-A-R1：Hero 全屏边缘融合

基线：Hero `92b2f45` / 文档 `40a4ee0`；导航 `8f61226` / `0a635b2`。
本批只修发现页 Hero 的上下边缘，不改轮播数据、TMDB 请求、详情页与导航。

## 一、顶部：真正延伸到屏幕顶端

| 项 | 实现 |
| --- | --- |
| 物理顶端绘制 | `lib/ui/shell/app_shell.dart` 对发现页（`index == 1`）用 `MediaQuery.removePadding(removeTop: true)`，其余页仍走 `SafeArea(bottom: false)`，所以只有发现页吃满状态栏，下方内容与手势区不受影响 |
| 移除独立顶栏 | `lib/ui/discover/discover_view.dart` 删掉 `SliverToBoxAdapter` + `SafeArea` + 「发现」标题 + `_SourceTag` 整块 |
| 状态栏融合 | 页面外层 `AnnotatedRegion<SystemUiOverlayStyle>`：`statusBarColor: Colors.transparent`，图标亮度取 `palette.primary.computeLuminance() > 0.55 ? dark : light`，`statusBarBrightness` 取反 |
| 顶部保护 | Hero 顶部保留极轻暗渐变（`0 → 0.24`，黑 34% → 0），只用于状态栏可读性，不形成色带 |

## 二、底部：消除渐变硬分割

- Hero 底部渐变改为六段连续：`stops: [0, 0.1, 0.2, 0.32, 0.46, 0.62]`，颜色全部由 `pageColor` 派生（`1.0 / 0.94 / 0.80 / 0.56 / 0.28 / 0`），渐变从 Hero 下缘一直延伸到 62% 高度才完全透明。
- `pageColor` 由发现页传入：`ImmersiveHero(bottomColor: _heroBottom)`，而 `_heroBottom = Color.alphaBlend(palette.primary.withValues(alpha: 0.16), colorScheme.surface)`。
- 页面自身背景用同一个颜色打头：`LinearGradient(stops: [0, 0.5, 1], colors: [_heroBottom, _heroBottom, surface])`，因此 Hero 渐变终点与页面底色是**同一个值**，不存在接缝或色带，也没有用纯色矩形遮盖。
- Hero 高度仍是屏幕高度的 0.62（420–720 夹取），未压缩海报主体。

## 三、像素级验证（SM-W9025 内屏 1856×2160）

采集 `p6hero_r1_after.png`，沿 x = 40 / 400 / 900 / 1400 采样：

| y | 结果 | 说明 |
| --- | --- | --- |
| 1000 | (14,14,11) … (32,26,20) | Hero 海报区 |
| 1240 | (22,22,17) 四列一致 | Hero 渐变已收敛 |
| 1300 | (21,21,17) 四列一致 | Hero 下缘（0.62 × 2160 ≈ 1339） |
| 1400 | (21,21,16) 四列一致 | 页面内容区底色 |

Hero 落点 (22,22,17) 与页面底色 (21,21,16) 相差 ≤ 1，肉眼不可分辨，无横向接缝。

## 四、真机验收（SM-W9025 内屏）

| # | 项 | 结果 | 依据 |
| --- | --- | --- | --- |
| 1 | Hero 从物理屏幕顶部开始 | PASS | `p6hero_r1_after.png`：海报覆盖 y=0，状态栏叠在海报上 |
| 2 | 移除独立「发现」色块条 | PASS | 对比 `p6hero_r1_before.png`（有「发现」+ TMDB 胶囊）与 after（无） |
| 3 | 时间、状态栏图标清晰 | PASS | 深色海报下白色图标可读（21:07 / 21:08 两帧） |
| 4 | Logo 与海报主体未被不合理遮挡 | PASS | 奥德赛官方中文 Logo（含 THE ODYSSEY）完整显示，未压状态栏 |
| 5 | 底部渐变无硬分割 | PASS | 见上表像素采样 + `p6hero_r1_scroll.png` |
| 6 | 不同主色海报切换时渐变同步 | PASS | 奥德赛（冷）→ 吉米·坎摩尔（暖）→ 指环王（橙）三帧，页面底色随 Hero 一起变 |
| 7 | 向下滚动时过渡自然 | PASS | `p6hero_r1_scroll.png`：内容从同色背景中浮现，无横线 |
| 8 | 状态栏与系统手势区域仍正常 | PASS | 底部 dock 与手势条未被 SafeArea 移除影响；滚动/点击正常 |
| 9 | 返回发现页、切换窗口尺寸后布局正常 | PARTIAL | 返回发现页正常（轮播继续、Hero 复位）；窗口尺寸变化仅能用旋转/分屏间接验证，折叠态无法构��� → 未做真实折叠切换 |
| — | 亮色海报下状态栏转深色图标 | NOT_TESTED | 当前趋势列表内没有足够亮（luminance > 0.55）的海报，无法触发深色图标分支 |
| — | 10 秒预告片淡入 | NOT_TESTED | TMDB 只提供 YouTube key，无直链官方源，按设计保持静态 |

## 五、变更文件

| 文件 | 变更 |
| --- | --- |
| `lib/ui/shell/app_shell.dart` | 发现页 edge-to-edge（`MediaQuery.removePadding(removeTop: true)`），其余页保持 SafeArea |
| `lib/ui/discover/discover_view.dart` | 删除顶部标题条；`_heroBottom` getter；`AnnotatedRegion<SystemUiOverlayStyle>`；页面底色渐变；向 Hero 传 `bottomColor` |
| `lib/ui/discover/immersive_hero.dart` | 新增 `bottomColor` 参数；底部六段渐变由 `pageColor` 派生 |

`git diff --stat`：3 文件 +59 / −49。

## 六、测试与构建

- `flutter analyze lib --no-pub`：204 issues / **0 error**。
- `flutter test test/hero_palette_test.dart test/hero_idle_gate_test.dart`：**9 passed**。
- APK：`app-arm64-v8a-release.apk`，**17,312,119 B**，SHA256 `2DB336B8AA9F0D3EF5B891EE10C7DAFCB22B59CC5242918A96E3F93066D56ABB`，装机 `2026-11-12 21:06:39`，versionName `0.1.0`。
- 真机运行期间 `flutter error` 计数 0。

## 七、证据

`docs/evidence/source_p6_hero_r1/`：

- `p6hero_r1_before.png`（带独立「发现」条）
- `p6hero_r1_after.png`（顶部融合 + 底部收敛）
- `p6hero_r1_slide2.png`（换片后动态色同步）
- `p6hero_r1_scroll.png`（滚动衔接）
