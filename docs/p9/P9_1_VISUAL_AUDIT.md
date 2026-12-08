# P9.1 全局 Expressive 视觉纠偏（A→G）

本文件按阶段记录：做了什么、证据在哪、什么还是 PARTIAL / NOT TESTED。
状态只用 `PASS / PARTIAL / NOT TESTED / FAIL`，不把「代码写了」写成 PASS。

基线：`df18d3e`（`main` 与 `origin/main` 一致，工作区 clean）。

---

## A 播放器

### A1 标题 Logo 视觉比例

| 项 | 之前 | 现在 |
| --- | --- | --- |
| 画布高度 | 22dp | **34dp** |
| 最大宽度 | 140dp | **220dp** |
| 图片清晰度 | `w500` 档 | 统一改写为 `original`（`hiResLogoUrl`） |
| 透明留白 | 直接 `Image.network + BoxFit.contain`，字标只占中间一条 → 看起来像细线 | 逐像素求 alpha 包围盒后 `drawImageRect`，画布高度全部给字标 |
| 失败/加载 | 各自为政 | `SizedBox.shrink()`，不留空白、不推挤进度条 |

参考读数（`22554.mp4` 抽帧）：字标块高约时间文字（11sp）2 倍、左缘与当前时间对齐、与时间行间距约 4dp。
22dp 画布在真机上只剩一条细线的原因已定位：TMDB 字标 PNG 上下有大量透明留白。

实现：`lib/ui/player/stage_v2/ref_logo.dart`（`PlayerLogoImage` + `alphaContentRectOfRgba`）、
`lib/ui/player/player_logo_url.dart`（`hiResLogoUrl`）、`ref_player_stage.dart` 的 Logo 槽。

真机（APK 2408，Fold6 1856×2160）：`docs/evidence/p91/p91_a1_logo_large_2408.png` ——
「多喜一家人」书法字标清晰可辨，位于左下、进度条上方、左缘与 `07:19` 对齐。

状态：**PASS**（尺寸与位置在真机可辨；`p91_a4_logo_log.txt` 记录 `logo=https://images.tmdb.org/t/p/original/vANQz9…png`）。

### A2 进度条取色范围

规则改为：

1. 有标题 Logo → 用 **Logo 主色**（`PlayerPaletteCache.resolve(url, source: 'logo')`）；
2. 无 Logo → `PlayerPalette.white`（纯白），**不再回退海报色**；
3 . Logo 取色落到 `PlayerPalette.fallback` → 同样走纯白（落盘 `PLAYER logo.color white-fallback`）；
4. 动态色只作用于**已播放段与拖拽拇指**，未播放段恒为 `0x38FFFFFF`。

海报取色分支（`_posterUrl()` / `logo ?? poster`）已删除。

真机：`p91_a1_logo_large_2408.png` 里已播放段是 Logo 主色衍生色（红系），未播放段是半透明白 —— 与规则一致。
「无 Logo → 纯白」在真机**未拿到可播放样本**（`皆大欢喜古装版(粤)` 的 TMDB 返回 `logo=none`，但该站源起播失败，
进度为 0 时没有已播放段可看颜色）→ 该条只有单测覆盖。

状态：**PASS**（有 Logo 走 Logo 主色、作用于已播放段）/ **PARTIAL**（无 Logo 纯白只有单测，缺真机像素证据）。

### A3 播放器按钮统一 Bunpod 机制

- 主控件（播放/暂停、±15、方向锁、显示模式、设置）：`MotionPressable`，`pressedRadius` 取 Bunpod 实测值
  （普通键 14、播放键 16、±15 键 12）。
- 更多设置面板（`lib/ui/player/stage_v2/ref_more_sheet.dart`）整体重写：行与关闭键改用 `MotionPressable`，
  圆角走 `ExpressiveTokens.cornerSheet`，保留三段分组与既有的 `RefMoreAction` 语义。
- 未收口的：字幕选择、音轨选择、清晰度面板内部控件仍是旧写法 → 下一轮处理。

状态：**PARTIAL**。

### A4 取色测试

`test/p9_1_player_logo_test.dart`（7 passed）：

1. `PlayerPalette.white` 三断言（`source == 'none'`、primary 为白、不等于 fallback）；
2. `fromSeed` 与白不同（证明不是硬编码白）；
3. `hiResLogoUrl` 七档替换 + 非 TMDB 原样 + 空串；
4. `alphaContentRectOfRgba` 裁边（40×20 图内容 10..29/5..14 → `Rect(9, 4, 31, 16)`）；
5. 全透明退回整幅；
6. 0 尺寸不崩。

缺的两类（缓存命中/失效、切换作品后 Logo 更新）仍是 **NOT TESTED**。

---

## A4 Logo 三分之一比例（P9.1 续作，第一个执行项）

**唯一尺寸目标**：`LogoVisibleWidth = ProgressBarUsableWidth / 3`。

### 根因（为什么上一轮还是不对）
上一轮用 `SizedBox(height: 34) + ConstrainedBox(maxWidth: 220) + FittedBox`，
宽高都由常量给出：进度条变宽（内屏 1543px）时 Logo 只到 220dp 的上限，
比例完全不可控；而且 `height + AspectRatio` 在窄窗口上会把宽度反向压小。
更根本的是——**当时没有任何地方知道"进度条实际能用多宽"**。

### 修复
1. `lib/ui/player/stage_v2/ref_player_stage.dart`：进度条 `Expanded` 内套
   `LayoutBuilder`，帧末 `onBarWidth(maxWidth)` 回报**真实可用宽度**（不是屏幕宽度）。
2. `lib/ui/player/widgets/player_stage.dart`：持有 `ValueNotifier<double> _barWidth`，
   `_logoWidget()` 变成 `ValueListenableBuilder` → `PlayerLogoImage(width: playerLogoVisibleWidth(barWidth))`。
3. `lib/ui/player/stage_v2/ref_logo.dart`：删掉 `height`/`maxWidth` 常量，改 `required double width`；
   高度由 `AspectRatio(logoContentAspect(content))` 从宽度推出，**高度约束不再压宽度**。
   新增纯函数 `playerLogoVisibleWidth` / `playerLogoVisibleHeight` / `logoContentAspect`
   与 `PlayerLogoSlot`（宽度 = barWidth/3，≤0 时零像素）。
4. 透明边界裁切保留：仍按 alpha 包围盒 `drawImageRect`，所以量的是**可见内容宽**。

### 自动化测试
`test/p9_1_logo_ratio_test.dart`（5 组用例）：
- 三种进度条宽度 → 300 / 220 / 395.166666（精确 1/3）；0 与负数 → 0；
- 三种内容长宽比的高度推导（3:1 → 100、1:1 → 300、1:2 → 600）+ 非法比例兜底；
- 透明包围盒决定比例（1000×300 画布里 600×90 内容 → 6.666666）；
- `PlayerLogoSlot` 在 760 宽父约束下，aspect 3 / 1 / 1.5 三种布局的实测尺寸；
- 进度条宽度未知时**一个像素都不画**（不留空白、不推挤进度条）。

### Fold6 真机测量（APK 2414）
`docs/evidence/p91/p91_a5_logo_third_2414.png` + `p91_a5_logo_third_measure.txt`（PIL 逐像素）：

| 量 | 值 |
|---|---|
| 进度条可用宽度（track x 范围） | 1543 px |
| Logo 可见内容宽度（alpha 包围盒） | 515 px |
| 比值 | **0.3338**（目标 0.3333，相对误差 **0.13%**，允许 2%） |
| Logo 内容高 | 189 px（515 / 2.725 = 189，证明高度由比例推出、未被压扁） |

结论：**PASS**。

## B 详情页

已改：

- `unified_detail_view.dart` 的 `_openPerson`：演员对话框不再继承海报主色，改用 `colorScheme.surfaceContainerHigh`
  与 `onSurface/onSurfaceVariant` 文字 —— 演员信息属于系统级语义表面。
- `line_chips.dart`：删掉从未被使用的 `selectedBackground`（原本想从 `DetailDynamicScope` 取海报色，实际
  `ExpressiveChip` 自己按主题语义上色）。线路是「选择」语义，不跟随封面取色。
- `detail_shell.dart` 的 `DetailCapsuleTabs`：裸 `GestureDetector + AnimatedContainer(radius 999)` → `ExpressiveChip`
  （`SizedBox(height: 40)` + `ListView.separated`，间距 8），选中态走 `tone: cs.primary`。
  **注意：这个组件目前全仓无人引用（死组件）**，本次只是把它换成统一的表达方式，视觉上没有可见变化。
- 顺手清掉 5 处未用 import / 2 处未用变量（`detail_season_section.dart` 的 `accent`、
  `episode_selection.dart:424` 的 `colorScheme`、`detail_trailer_card.dart`/`pan_play.dart`/`line_chips.dart`/
  `detail_shell.dart`/`detail_season_section.dart` 的 import）。

**有意保留**：选集抽屉、线路抽屉、演员列表内部的 `dyn.*` 配色。它们整体处在「已按海报主色着色的抽屉表面」之上，
只把其中几个控件换成主题色会导致同一张抽屉里两套色系打架；要改就是整张抽屉一起改，属于下一轮设计决策，
不在本轮偷偷做一半。

状态：演员对话框 **PASS**（代码 + 单元层），线路 chip **PASS**（代码），真机逐页深浅色对照 **NOT TESTED**。


---

## C 集数与拖动预览帧

### 结论先说

Yingxia（`C:\pt\yingxia` @ `d9d3e2f`）**不是 Flutter**：`Package.swift` + SwiftUI/AVKit，没有 `pubspec.yaml`，
所以「移植」只能是**机制移植**，实现换成本平台。它没有 storyboard/sprite/VTT 协议，也不读播放接口的缩略图字段：

- 进度条预览 = **本地抽帧**（`AVAssetImageGenerator`，HLS 退化为「第二个 AVPlayer」）；
- 集数格子图 = **TMDB 剧照**（自家 Worker 返回），缺失按集号轮换 backdrop，再缺画 `%02d`。

**两者互不相交**。所以本任务里「集数实时缩略图」分成两条：

| 位置 | 数据来源 | 说明 |
| --- | --- | --- |
| 进度条拖动预览 | 本机 `MediaMetadataRetriever` 实时抽帧 | 本轮实现 |
| 集数格子图 | TMDB still（已有链路） | 缺失退集号，**不拿海报冒充视频帧** |

### 落地的机制（照抄契约、换实现）

`lib/ui/player/stage_v2/scrub_preview.dart` + `android/.../FrameThumbBridge.kt`：

1. **网格吸附**：`step = min(10, max(2, duration / 240))`，位置先 `round` 到格 —— 40 分钟的片子约 240 格，
   手指微动落在同一格时**不发请求**（测试：`同一格只请求一次`）；
2. **单飞 + 最新目标覆盖**：同一格在途时复用同一个 Future，拖动途中后来的目标覆盖前面的，
   回调只认最新一代（测试：`快速拖动只保留最后一次结果`）；
3. **负缓存**：某个 URL 取帧失败一次就整段关闭（测试：`失败一次就把该 URL 关掉`）——
   源站给不出帧时反复重试只会抢播放带宽；
4. **小缓存**：按 `(url, 秒)` 缓存最近 24 帧，抬手不清空（下一段拖动常回到附近），有上限；
5. **原生侧**：单线程串行取帧、`OPTION_CLOSEST_SYNC`（就近关键帧，省解码）、长边缩到 160px、
   结果回主线程；不碰正在播放的解码器、不缓存播放器实例。

### 界面

- 拖动时在进度条上方出现预览气泡（长边 160dp，按帧自身宽高比收窄，圆角 10、1dp 半透明白描边）；
- 拿不到帧（加载中 / 失败 / 无 URL）**什么都不画**，不放占位图、不推挤布局；
- 松手即隐藏（`preview == null` 时气泡不渲染），不与「拖动时暂停自动隐藏」冲突。

### 与 Yingxia 的差距表

| 能力 | Yingxia | MAZHA 本轮 | 状态 |
| --- | --- | --- | --- |
| 网格吸附 2–10s | `snapped()` | `snapScrubPosition()` | PASS（单测 8 条） |
| 单飞 + latest wins | `generating` + `nextPreview` | `_inflight` + `_generation` | PASS（单测） |
| 容差 seek | ±2s / −6s+2s | `OPTION_CLOSEST_SYNC` | PASS（同义） |
| 失败负缓存 | `previewless` | `_deadUrls` | PASS（单测） |
| 抬手后回收 | 4s 回收 reader | 不持有 reader，无回收负担 | PASS（不同实现） |
| 云盘单开 preview 通道 | `CloudStreams.previewAsset` | 走同一 `MediaMetadataRetriever` | PARTIAL（未按云盘签名单独开通道） |
| HLS 第二播放器 | 200kbps/480×270 第二 AVPlayer | 未做 | NOT TESTED |
| 预览尺寸 160/112 | `previewSize` | `scrubPreviewEdge()` | PASS |
| 集数格子真实帧 | 不做（用 TMDB still） | 不做（用 TMDB still） | PASS（口径一致） |

### 真机

真机实测（APK 2411 / 2412，Fold6）暴露了**两条硬约束**，都已写进代码：

1. **必须带取流请求头**：不带头时 `MediaMetadataRetriever.setDataSource(url)` 直接返回
   `-2147483648`（logcat `MediaMetadataRetriever: setDataSource return(-2147483648)`）。
   已把 `PlayerStage.headers` 透传给原生（`begin(url, headers:)` → `setDataSource(url, headers)`），
   单测 `取流请求头会原样交给原生` 锁住这条契约。
2. **HLS 源取不到帧**：日志 `SCRUB frame none pos=1180s headers=0` —— 该作品走的是 m3u8 直链，
   而且这个源本身没有请求头；`MediaMetadataRetriever.getFrameAtTime(..., OPTION_CLOSEST_SYNC)`
   对缺头 HLS 不出帧。Yingxia 对此的解法是「**同一 asset 开第二个 AVPlayer** 抽帧」，
   本平台等价物是「第二个 ExoPlayer 实例 + `PixelCopy` 取纹理」，**本轮没有实现**。
   负缓存已生效：该 URL 只打了一次就整段关闭，不会反复抢播放带宽。

结论：**PARTIAL** —— 调度契约（网格吸附 / 单飞 / latest-wins / 负缓存 / 换片清帧）9 条单测全绿，
原生桥接与请求头透传已就位；**但真机上尚未取到一帧**（现有 5 个源里，能播的两个都是 m3u8）。
这不是「代码没写完」，是「缺 HLS 第二播放器这条链路」，如实记 PARTIAL 而不是 PASS。


---

## D 抽屉双抓手与长按卡住

1. **双抓手**：`MazhaSheetSurface` 自带 32×4 抓手，而 `player_episodes_sheet.dart` 的 body 里又画了一根
   40×4（真机截图里就是上下两根）。已删除 body 里的那根，并在注释里写明「抓手由表面统一画」。
   新增 `test/p9_1_sheet_handle_test.dart`（2 passed）：默认恰好一根、`handle: false` 时零根。
   其余带抓手的文件逐个核对：`pan_qr_login_drawer.dart`（右侧锚定抽屉，自己那张不经过 MazhaSheetSurface）、
   `expressive_sheets.dart`（`dismissible: false` 的 Material 兜底路径）、`about_view.dart`（自绘
   `DraggableScrollableSheet`，未走统一表面）—— 这三处是**唯一抓手**，保留。
2. **长按镜片卡住**：`lib/ui/navigation_dock.dart` 的 `_armHold` 里，长按回调会打开弹层；弹层压上来之后
   指针的 up/cancel 可能被新路由吃掉，`_pressedIndex`/`_lift` 就停在按下态。已在**触发那一刻**主动收状态
   （`_pressedIndex = null`、`_dragging = false`、`_dropLift()`、`_lens.springTo(selectedIndex)`），
   不再依赖后续事件是否能送达。
   状态：**PARTIAL** —— 代码已改，真机连续截图（长按 → 弹层 → 手指抬起 → 关弹层）尚未取证。


## E 尾部信息与系统栏

**NOT TESTED（本轮未动代码）**。原因写清楚：E 的两件事都依赖「列表尾部结构」与「Dock 让位策略」，
而这两处上一轮（P9 第七批）刚因为 Dock 收缩逻辑被改过；在没有真机连续滚动取证的前提下改它，
很容易把「尾部多出一条空白」换成「尾部被 Dock 永久遮住」。留到下一轮连同录屏一起做。

要把三件事做完：点播源分类的「更多」入口与百分比、发现页的同类尾部、我的页的备注与三角指示符；
同时删掉为 Dock 提前让位的 padding 与重复占位。系统栏统一（深色白图标 / 浅色深图标）也归在这一阶段。

## F 标签可读性与角标

**NOT TESTED（本轮未动代码）**。三件事：站源分类海报上的「更新至 N 集」在深浅两套主题都要可读
（现在靠黑遮罩一刀切，浅色主题下会把海报压成灰块）；搜索结果的站源数字改成 Badge（0 / 单位 / 多位都要稳定，
且不能影响点击范围）；点播源页滚动时顶部沉浸（学详情页的 `SliverAppBar` 折叠，不能出现黑边或闪烁）。

## G 文字体系与关于页

**NOT TESTED（本轮未动代码）**。G 要先把 Bunpod 的 Typography 抽样读完（字号 / 字重 / 行高 / 字距 / 大小屏缩放），
再映射成 MAZHA `AppTextStyle` 的档位，最后逐页删掉自定义 `TextStyle` —— 这是一次全仓替换，
必须和 E/F 的布局改动分开做，否则回归时无法判断是谁引起的。「关于」页按 Bunpod 作者页的完成度重做，
但**不复制其身份、照片与外链**。


---

## 验证记录（本阶段结束时的实际数字）

- `flutter analyze lib --no-pub`：**0 error**（373 条 info/warning 全为存量）。
- `flutter test test/p9_1_player_logo_test.dart`：**7 passed**。
- `flutter test test/ref_player_ui_test.dart test/player_form_and_time_test.dart`：**30 passed**。
- APK **2408**：`40,219,464 B` / SHA-256 `22EFFCF69341623549426F39B16B70D5D4CB337EC3FBA6952BE5C3FBBED26E27`。
