# P5-3-0 — 播放器六类面板审计与差异矩阵

> 基线 `f83602c`（P5-2 已推）。本阶段只做**审计与设计定案**，不改播放器行为。
> 结论先行：六类面板里**两类是真实可切换**（音轨、画面比例）、**一类是真实但形态待统一**（选集）、
> **一类只有外挂能力**（字幕）、**两类底层不存在切换/探测**（清晰度、HDR）。
> 因此 P5-3 不是"把六个列表画好看"，而是"把两类真能力做成统一体系，把两类缺口如实做成能力说明"。

## 1. 基线（实测）

| 项 | 值 |
|---|---|
| HEAD / origin/main | `f83602ce97f9020dbcf7b08d33927f862160e93f`（一致） |
| 分支 | `main` |
| ahead / behind | **0 / 0** |
| 暂存区 | 空 |
| `git status --short` | **23 行**（全部 P9，未暂存） |
| P5-1 / P5-2 提交 | `12e5a98` / `f83602c` 均在历史 |
| Flutter 测试基线 | 2386 passed / 9 skipped / 0 failed |
| 静态分析基线 | `flutter analyze lib test --no-pub` = 507 issues / **0 error** |
| 当前装机 APK | 2437 |

## 2. BunPod 源码审计（`third_party/bunpod/`，6 包 / 54 文件）

**先说边界**：vendored 只有 `expressive_sheet`、`expressive_snack`、`expressive_loading_indicator`、
`expressive_refresh_indicator`、`expressive_shapes`、`material_wavy_progress_indicator`。
**没有** list / card / picker / selection-list / chip / segmented-control / empty / error 组件；
全树 **0 处触觉调用、0 处 Reduced Motion 判断、0 处自定义配色**。
所以"面板"这一层在 BunPod 里没有现成实现可抄，可迁移的是**机制**，不是组件。

| 机制 | 关键事实（路径:行号见审计原文） | 对 P5-3 的用法 |
|---|---|---|
| 弹簧路由 | `_enter = expressiveSpatialDefault`（damping 0.8 / stiffness 380 / mass 1）、`_exit = standardSpatialFast`（0.9 / 1400）、`_overdragResistance = 100`、`_closeVelocity = 0.9` 屏高/秒、`_closePosition = 0.5`；controller 名义 500ms/350ms，实际由 simulation 决定 | **不照抄**：MAZHA 已有 P4-2 `showMazhaSheet`（唯一入口），本轮复用它，不新建第二套弹簧路由 |
| 手势→controller 1:1 | 拖动直接驱动 `controller.value`，越界才乘阻力 | 由 P4-2 `MazhaSheetRoute` 已提供，不重写 |
| Morph 形变 | `Morph.asCubics(t)` 逐点 lerp + `MaterialShapeBorder.lerpFrom/lerpTo`；`CornerRounding.radius` 是**归一化 0..1**，`squash` 控制随宽高比拉伸 | 播放器面板不做形状 morph（业务不需要）；**选中态形变**用 MAZHA 的 squircle + 弹簧，不用 BunPod 的 34 形状 |
| Snack 堆叠 | 单 `OverlayEntry` + `maxStack = 3`、peek 12 / shrink 5% / shade 15%、退出 450ms 后移除 | 播放器面板内错误提示统一走 `ExpressiveErrorState`；全局轻提示走既有 `ExpressiveSnack`（不改） |
| 加载 | 容器 48 / 活动 38、周期 650ms、每周期 +135°、7 形状循环 | 面板内 loading 统一用 `ExpressiveLoadingIndicator`（P4-4 已收口） |
| 下拉刷新 | 阈值 80dp、拖拽 ×0.5、过冲 `t−t²/4`、armed 锁 1.0 | 与面板无关（P4-4 已完成） |
| 语义 | sheet `scopesRoute`/`namesRoute`/`explicitChildNodes` + 手势 `excludeFromSemantics` | 面板容器沿用同样语义骨架 |

**结论**：P5-3 的"统一"由 MAZHA 既有 P3/P4 体系提供（`showMazhaSheet` + `ExpressiveSpringProfile` +
`ExpressiveControlGeometry` + `ExpressiveHaptics` + `ExpressiveErrorState`），BunPod 只贡献**手势与形变的做法**，
不贡献代码。

## 3. 六类面板差异矩阵（MAZHA 现状）

列含义：**入口**（谁打开）/ **形态**（当前 UI）/ **数据源**（是否真实）/ **选中回写** / **切换是否真生效** /
**空·载·错** / **动效·触觉** / **无障碍** / **底层能力** / **结论**。

| 面板 | 入口 | 形态 | 数据源 | 选中回写 | 真实切换 | 空/载/错 | 动效·触觉 | 无障碍 | 底层能力 | 结论 |
|---|---|---|---|---|---|---|---|---|---|---|
| **A 选集** | `showPlayerEpisodesSheet`（`panels/player_episodes_sheet.dart:9`） | `showExpressiveSheet` + `DraggableScrollableSheet`(0.52/0.26/0.92) + 线路 `ExpressiveChip` 行 + 集数 `GridView`（`maxCrossAxisExtent 92`，`mainAxisExtent 46`） | 真实：`List<EpisodeGroup>` + `currentFlag` + `currentEpisodeId` + `watches` | 集数按 `episode.url == currentEpisodeId` 高亮；线路按 `group.flag` | 真：`onSelect(flag, episode)` → 播放页切集 | 无空态（`groups.isEmpty` 直接 return）；无加载态；切集后立即 pop，**无"正在切换"反馈** | `MotionPressable` + 写死 140ms `AnimatedContainer`；无触觉（打开时有 `press`） | 集数有 `semanticLabel`；线路 chip 有选中语义 | 真实 | **ADAPT**：形态保留、状态补齐（切换中/失败）、样式统一 |
| **B 音轨** | `_openTracks({audio:true})`（`widgets/player_stage.dart:1998`）→ `Navigator.push(_sidePanelRoute)` | 侧推面板（`_sidePanelRoute`），内容 `PlayerTrackSheet`（`panels/player_track_panel.dart:9`） | 真实：`readPlayerTracks(controller)` → media3 `getAudioTracks()` | `option.selected` 来自内核返回 | 真：`selectAudioTrackById` 后重读，`audioError` 回显 | 有：`_loading` / `!supported` / `readError` / `list.isEmpty` 四分支（`player.p47–p51`） | `ExpressiveHaptics.selection()`；行是 `InkWell` + radio 图标 | 行无显式语义（依赖文本） | **真实**（media3 track 选择） | **REWRITE**：换成统一面板容器 + Expressive 行 |
| **C 字幕** | ①「更多」→ `RefMoreAction.subtitle` → `_openSubtitlePicker()`（`player_stage.dart:2026`）② 旧「更多」`PlayerMorePanel` 的 `openSubtitlePicker` | ① 整页 `MaterialPageRoute(SubtitlePicker)`（`widgets/subtitle_picker.dart:18`，307 行）② 侧面板内的状态行 | 外挂：`SubtitleService.search` + `subtitleCues`；**内嵌字幕轨未读取**（`player_tracks.dart` 只读 audio/video 轨） | 无"当前字幕轨"概念，只有"是否已加载外挂字幕" | 真：选中 `SubtitleOffer` → `onPick` → 下载 + 解析 + `subtitleCues` | 有：`_searching` / `_error`（`SubtitleException.code:detail`）/ 空结果 / 手填直链校验 | 页面无动效包装；无触觉 | 搜索框与候选有文本；无显式选中语义 | 部分：外挂真实；**内嵌不存在**；翻译未实现 | **REWRITE**：做真正的字幕面板（关闭/外挂轨/内嵌说明/字号延迟/搜索入口），保留现有搜索页作为下钻，不假装有翻译 |
| **D 清晰度** | `RefMoreAction.speed/aspect` 盲循环；`PlayerHudActionId.quality` 恒 `enabled:false`（`controller/player_hud_actions.dart:100-105`） | **无面板** | 站源只有单一播放地址 + 画质标签（`EpisodeQuality` 字符串），没有多码率清单 | 无 | **否**：`kHudReasonAwaitB3 = '切换能力待 B3'` | — | — | HUD 项带禁用原因 | **底层不存在切换** | **REWRITE**：做成"当前播放信息 + 为何不能切"的能力面板（显示真实线路/画质标签/视频轨编码·分辨率·帧率·码率），**不做假档位** |
| **E HDR** | `PlayerHudActionId.hdr` 恒 `enabled:false`（`:107-112`） | **无面板** | 无探测接口（`video_player`/media3 未暴露 HDR 元数据） | 无 | **否**：`kHudReasonHdrAwaitB3 = 'HDR 检测能力待 B3'` | — | — | — | **底层不存在探测** | **REWRITE**：能力说明面板（SDR/未知 + 原因 + 判定依据），**不做开关** |
| **F 画面比例** | `RefMoreAction.aspect` → `_setAspect((i+1) % 4)`（`player_stage.dart:1202-1203`） | **盲循环**（点一次跳下一档，无列表） | 真实：`PlayerAspectMode { auto, ratio16x9, ratio4x3, fill }`（`controller/player_facade.dart:18`） | `_facade.aspectMode.value` | 真：`facade.setAspectMode(mode)` | 无 | 无动效（直接跳变） | HUD 图标随比例变（`aspectIconForLabel`） | **真实**（4 档） | **REWRITE**：四档选择面板 + 即时预览 + 选中态 |

### 3.1 面板基础设施现状

- **没有统一的面板入口**：选集走 `showExpressiveSheet`（P4-2），音轨/更多走自研
  `_sidePanelRoute(fromLeft:false)`（`player_stage.dart:2009/2088`），字幕走整页 `MaterialPageRoute`，
  画面比例/清晰度/HDR **根本没有面板**。
- 活跃链路的「更多」面板 `RefMoreSheet`（`stage_v2/ref_more_sheet.dart`）是**侧面板**：
  `Align(centerEnd)` + `_SheetBody` + `DecoratedBox(borderRadius: horizontal(left: cornerSheet))`，
  用 `showModalBottomSheet`（`player_stage.dart:1177`）打开，行是 `MotionPressable`（P9.1-A 已改）。
- 硬编码盘点：`RefMoreSheet` 里字号 22/14/12、颜色 6 组字面量（`0xF2101012` 等）、
  `_HeaderClose` 半径 22/14 字面量；`_PlayerEpisodesSheet` 里 140ms、`Radius.circular(24)`、`12`、`46`；
  `PlayerTrackSheet` 里 `AppRadius.all(14)`、`radius 20` radio 图标。
- 这三处都**没有**走 `ExpressiveControlGeometry` / `ExpressiveSpringProfile` 的统一入口。

## 4. 设计定案（P5-3-1 起执行）

### 4.1 统一容器 `showPlayerPanel`

一条入口，六类面板共用：

```
showPlayerPanel<T>(context, title, summary?, child, maxHeightFactor, dismissible)
  → showMazhaSheet<T>(wrapSurface: true, …)        // P4-2 唯一弹簧路由
  → PlayerPanelSurface(dark)                        // 播放器永远是深色表面
      ├─ PlayerPanelHeader(title, summary, close)   // 关闭用 ExpressiveIconButton
      ├─ Flexible(scrollable body)
      └─ PlayerPanelFooter?(actions)                // 可选
```

- **几何**：圆角取 `ExpressiveTokens.cornerSheet`（只上两角由 `MazhaSheetSurface` 负责）；
  水平内边距 `ExpressiveTokens.pageGutterOf(context)`。
- **动效**：只走 `showMazhaSheet` 的弹簧（`ExpressiveSpringProfile.immersive`）+ Reduced Motion 直落；
  面板内部状态切换用 `ExpressiveSpringProfile.durationFor(context, tier: …)`，不再写毫秒。
- **触觉**：打开为 `press`，选中的是 `toggle`，仅**用户操作点**触发（P4-3 语义），自动加载不发。
- **深浅色**：播放器面板固定深色表面（视频语境），但**文字与选中色**必须来自同一套令牌，
  对比度 ≥ 4.5:1；不在面板里自造调色板。
- **关闭**：抓手拖动 + 关闭键 + 返回键三路都走 `MazhaSheetRoute`，**不拦截内容点击**。

### 4.2 六个面板各自的形态（不套同一模板）

| 面板 | 形态 | 关键状态 |
|---|---|---|
| 选集 | 头部（剧集/季/集数）+ 线路 chip 行 + 集数网格 | 当前集 / 已看 / 未看 / 不可用 / 切换中 |
| 音轨 | 轨道列表（单选）+ 当前轨摘要 | 读取中 / 内核不支持 / 读取失败 / 空 / 切换中 / 切换失败 |
| 字幕 | 「关闭字幕」+ 外挂轨状态 + 内嵌说明 + 字号/延迟 + 搜索入口 | 已加载 / 未加载 / 搜索中 / 搜索失败 / 内嵌不可用 |
| 清晰度 | 信息面板：当前线路、画质标签、视频轨真实参数 + 为什么不能切 | 无档位（能力缺口）/ 单档 / 读取失败 |
| HDR | 信息面板：SDR/未知 + 判定依据 + 原因 | 未知（无探测）/ 不支持 |
| 画面比例 | 四档单选（适应 / 16:9 / 4:3 / 充满）+ 当前值 | 选中 / 切换中 |

### 4.3 架构约束（不得违背）

- 不新增第二套播放器状态：面板只读 `VideoPlayerFacade` / `readPlayerTracks` / `PlaybackSettings` / `SubtitleSettings`。
- 不在 UI 伪造轨道：清晰度/HDR 面板**没有**可点档位。
- 异步：每次读取带序号防过期覆盖；面板 `dispose` 后不 `setState`。
- 面板关闭不得中断正在进行的播放操作（切集走播放页既有链路）。

## 5. 缺口清单（必须如实呈现，不得用假按钮绕过）

| # | 缺口 | 影响面板 | 处理 |
|---|---|---|---|
| G1 | 站源不提供多码率清单，`EpisodeQuality` 只是标签 | 清晰度 | 面板只显示真实标签与视频轨参数，不给可选档位 |
| G2 | `video_player` / media3 未暴露 HDR 元数据与切换 | HDR | 面板显示「未知」+ 原因，不做开关 |
| G3 | 内嵌字幕轨未读取（`player_tracks.dart` 只处理 audio/video） | 字幕 | 面板明确「内嵌字幕：内核未暴露」，只列外挂轨 |
| G4 | 字幕翻译未实现 | 字幕 | 不出现翻译按钮（只有字号/延迟/搜索） |
| G5 | 选集面板无「切换中」反馈（关闭即跳） | 选集 | P5-3-2 补：切换中状态回传播放页并在面板内显示 |
| G6 | 面板入口分散（4 种打开方式） | 全部 | P5-3-1 收成 `showPlayerPanel` |

## 6. 实施顺序（与任务书一致，含理由）

1. **P5-3-1 统一容器**（先做，避免六次重复改造）。
2. **P5-3-2 选集**（现有 `showExpressiveSheet` 已接 P4-2，改造成本最低、能最快验证容器）。
3. **P5-3-3 音轨 + 字幕**（同为轨道语义，一起做能复用行组件；字幕需保留搜索页下钻）。
4. **P5-3-4 清晰度 + HDR**（都是能力说明面板，共用同一套「事实 + 原因」版式）。
5. **P5-3-5 画面比例**（真实四档，验证"选中即生效"与横屏/半折叠）。
6. **P5-3-6 集成、全量测试、真机验收**。

## 7. NOT TESTED（本阶段）

- 六类面板的真机逐一操作 —— 属 P5-3-2…P5-3-6，本阶段只有静态源码结论。
- BunPod 上游"面板"行为 —— 该层源码不存在，无参考可测。
