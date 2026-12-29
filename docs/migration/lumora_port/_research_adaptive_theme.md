# Lumora → MAZHA 研究：自适应 / 折叠屏 / 主题 / 动效系统（只读调研，无生产改动）

- 调研范围：upstream `_refs/Lumora`（fahadali/Lumora，Android/Compose）
- Upstream commit：`a1cc950b90f8d57620d7c3ead579abfd9a32d9d5`（HEAD 检出，2026-12-28）
- Upstream 许可证：GNU GPL v3（`_refs/Lumora/LICENSE:1-2`）
- MAZHA 侧：`M3CatVod/`，Flutter，GPL-3.0
- 本文所有上游路径相对于 `_refs/Lumora/`；所有 MAZHA 路径相对于 `M3CatVod/`。行号为本次阅读时的实际行号。
- 方法：read / grep 抽查实际源码与文档；无编辑任何生产代码；仅新建本文件。
- **重要前提**：`docs/design-system/MAZHA_DESIGN_TOKENS.md` 是 MAZHA 唯一 Token 权威，`lib/theme`、`lib/ui/player`、`pubspec.yaml`、`android/catvod`、`spider` 是 **P9 保护区**，任何移植方案必须保留现有 MAZHA Token 与这些目录（见 §5、§8）。

---

## 1. 上游实际自适应 / 折叠屏实现

### 1.1 宽度断点与窗口策略：`DeskMetrics`

`app/src/main/java/com/fahadali/lumora/ui/lumen/DeskMetrics.kt`

| 标识 | 行 | 值 / 语义 |
|---|---|---|
| KDoc 设计宣告 | 6-8 | "The two-pane desk is gone for good ... no stage and no left pane, so a page is always as wide as its window" |
| `UNFOLDED_DP` | 13 | `600` |
| `RAIL_DP` | 20 | `800` |
| `TWO_PANE_DP` | 28 | `= RAIL_DP`（800） |
| 双栏范围 | 22-27 | 仅"自带列表+详情的次级页面"（KDoc 点名 Settings、Downloads）；"a TITLE still always opens its own full page, never a pane beside a list"（25-26） |
| `widthDp(context)` | 34 | `configuration.screenWidthDp`（窗口宽，不是物理屏宽） |

结论：**上游没有通用"桌面三栏 / 舞台 + 面板"，也没有主从双栏的标题详情页**。800dp 是侧导航 rail 门槛；600dp 是"展开/布局升级"门槛；840dp 是尺寸档（见下）而非分栏门槛。

### 1.2 内容尺寸体系：`CineSizes`

`app/src/main/java/com/fahadali/lumora/ui/cine/CineSizes.kt`

- `GAP_DP = 8`（L23）；`UNFOLDED_MIN_DP = 600`（L26）；`LARGE_MIN_DP = 840`（L29）。
- `tier()`：`COVER < 600`、`UNFOLDED 600–839`、`LARGE ≥ 840`（L42、55-59）。即四档中的"LARGE"从 840 起，与 Rail 800 不同轴（内容密度轴 vs 导航轴）。
- `insetDp`：16 / 24 / 32 dp（L65-69）。
- `visible()`：各 Tier 每屏可见海报格数（L76-91）：POSTER 3.3 / 5.4 / 7.2，FEATURED 2.2 / 3.6 / 4.8，RANKED 1.7 / 2.8 / 3.8，WIDE 1.45 / 2.6 / 3.4，LOGO 2.6 / 4.4 / 5.8。
- 网格列数 `gridColumns`：`max(2, floor((content + 8) / (min + 8)))`，poster 最小格宽 104（COVER）否则 128（L137-140、144-145）。
- 主视觉高度 `heroHeightDp`：按档位公式并钳制 `SHORT_WINDOW_DP = 480`、`SHORT_BOTTOM_DP = 88`，下限 200（L149-168）。
- 其它派生：`titleHeaderHeightDp`（L182-186）、`titleArtHeightDp = min(header, w*0.8)`（L198-215）、`columnDp`：COVER `W-2*inset`，UNFOLDED `min(W*.5, 520)`，LARGE `min(W*.45, 560)`（L222-226）、`logoBox`（L234-236）。

自适应性全部**由窗口宽/高实时派生**（无机型字符串、无 displayId 判定），符合 MAZHA 既有原则。

### 1.3 导航：rail 与底部 bar

`app/src/main/java/com/fahadali/lumora/ui/main/LumoraNavigationBar.kt`（1508 行）

- KDoc L158-163：≥800dp 时用 M3E 折叠 `WideNavigationRail` 的独立 `ComposeView`；宿主仍保留底部 bar 处理手势条；页面容器通过 **start margin = rail 宽** 让出空间。
- `updateRail(widthDp)` L1304-1338：`want = widthDp >= RAIL_DP`（常量 L1416-1417）；切入时强制 `settled FULL`、创建 Rail ComposeView 并加在根最前（L1317-1330），不满足则移除；输入用 `screenWidthDp`（L1294）并在根布局宽度变化时重算（L1296-1299）。Rail 不做 shrink/collapse（L1307-1308）。
- `RAIL_W = 80`（L1497；注释 L1490-1495 说明 M3E 96dp 太宽）。
- 底部 bar 动效语义（KDoc L140-156）：选中项高亮"滑行"驱动 pager、点击 slide 切换、按压缩成 48dp 图标条、再坍缩成一颗 pill（spatial spring + effects 颜色弹簧）；`PILL_IN_FROM = 0.35f`（L1484）、`BOUNCE_FROM = 0.82f`（L1504）。
- 省电/动画关闭：`animates() = ValueAnimator.areAnimatorsEnabled() && !powerSave`（L258），`snapNext` 在折叠/省电时直接吸附（L223-224、1409）。
- 页面切换"slide"只属于底部 bar：`MainActivity.kt:1445`
  `slides = previous != id && fromUser && !glided && ::tabBar.isInitialized && !tabBar.isRail && tabFor(id) != tabFor(previous)`；rail 状态只切换无滑动（L1465-1478）。
- 汇总：上游导航是"rail ≥800 + 底部 bar <800"二态切换；**不是 MAZHA 的永久液态 Dock**（MAZHA 规范 L79-81 明确禁止宽屏换 NavigationRail）。

### 1.4 折叠 / 重建 / 状态保持（实际机制）

- `app/src/main/AndroidManifest.xml`：
  - `MainActivity` L40-48 **没有 configChanges**（注释 L41-47 说明切屏会重建，折叠需重建）。
  - `DetailsActivity` L105-109 有 configChanges（`orientation|screenSize|screenLayout|smallestScreenSize` 等），注释说明重建会丢滚动位置并重新请求。
- `DetailsActivity.kt`：类 L102；KDoc L377-379：折叠/展开**原地**处理，标题页永远是整页（无旁边列表）。
  - `onConfigurationChanged` L381-393：若 Lumen 调色板淡入中途则直接落稳（`animate=false`）重显同色；field 动画中途同理。
  - `onSaveInstanceState` L395-404：保存展开的 plot、季、section、列表索引/偏移、剧情展开态、Lumen 状态。
- `MainActivity.kt`：
  - 进程级 `restoreLumen`（L508）；丢弃旧 stage（L509、2131）。
  - `onSaveInstanceState` 保存 overlays（L1198-1201）；输入文本可存活（L1236）；对话框靠 dialog fragment payload 跨折叠存活（L627、631、643、647、1032-1040、1068、1096）。
  - `restoreOverlays`（L728、1155）。
- 折叠后状态恢复策略总结：**Activity 重建 + saved state / ViewModel 式恢复**（主壳）；**详情页 configChanges 原地重建布局**；两者都刻意保留滚动/展开/调色板状态，且重建后首帧**不重放动画**（`snapUntil`、`animate=false` 逻辑，见 §2.3）。

### 1.5 内容页行为

- **Search**：`app/src/main/java/com/fahadali/lumora/ui/search/SearchScreen.kt`
  - `SearchMetrics(widthDp)` L158-171：inset 来自 `CineSizes.insetDp`；`grid = posterGridSpec(widthDp, inset)`；cover 3 列 / unfolded 5 列；网格适配**实际容器宽**（`FittedPosterGridBox`，在 rail 旁会窄于屏宽）。
  - `SearchScreen` L190-195：`LumoraTheme(seed = rememberSearchSeed(ui, host))`——搜索页用 Popular 第 1 名的标题色作为 theme seed（装饰性"标题主题"），无 palette 时退中性灰；只有一个 theme，无宽窄分支。
  - KDoc L173-188：Idle 为 displaySmall "Find something." + 下沉搜索框 + MOODS + filter chips + Recent/Popular/Browse by genre；开始输入时搜索框用一个 spatial spring 上移，结果切 poster grid（人物优先）或 Live TV M3 list，chips 下方有 wavy progress。
  - `app/src/main/java/com/fahadali/lumora/ui/common/SearchPill.kt` L90、201：使用 `CineSizes.insetDp`（基于 activity screen dp）。
- **Home**：`app/src/main/java/com/fahadali/lumora/ui/home/HomeScreen.kt`
  - 悬停预览只在 ≥600dp 启用：`HOVER_MIN_DP = 600`（L1319-1320），`on = screenWidthDp >= HOVER_MIN_DP`（L1304），`hoverMoment`（L1302-1312）进入/离开时通知 host hoverStart/hoverEnd。
  - 尺寸全部来自 `CineSizes`；`HomeFragment` L115 `pageDp by lazy DeskMetrics.widthDp`。
  - `HeroShowcaseHost.kt` L118 `HeroShowcaseSizes.of(DeskMetrics.widthDp, screenH, NAV_GUESS_DP)`；`HeroShowcase.kt` L363 `EDGE_FROM_DP = 600f`、L373 注释指出轮播要与 rail 对齐；宽度取自页面真实宽（L533）。
- **次级页双栏**（仅 800dp 起）：
  - `ui/downloads/DownloadsScreen.kt:203-207` `twoPane` 用 `TWO_PANE_DP`。
  - `ui/stremio/ExploreAddonsScreen.kt:222-224` 同。
  - `ui/details/PersonSheet.kt:384,389-394`：≥600dp 时 sheet 宽 `min(screen*SHARE, MAX)`，否则全宽。
- **文档漂移证据**：`ui/m3e/components/LumoraGridFit.kt:17-18` 注释仍写旧门槛 "(840dp and wider)"，而实际 `RAIL_DP = 800`（`DeskMetrics.kt:20`）；`ui/settings/SettingsScreen.kt:61` 的 `wide = screenWidthDp >= UNFOLDED_DP`（600）与 `DeskMetrics.kt:22-27` 把 Settings 归为 800 双栏的 KDoc 口径不一致。移植时**以行为代码为准**，并明确采用一套统一门槛。
- **Grid 宽**：`ui/m3e/components/LumoraGrid.kt:63-71` `pageWidthDp()` 用 `remember(configuration...)` 跟随 `screenWidthDp/screenHeightDp/orientation`；grid 可窄于页面（rail 旁）。

### 1.6 上游 README 的声明（与代码区分）

`README.md`：
- L6-7：IPTV + Stremio，手机 / Fold，Material 3 Expressive。
- L65-66："Made for the Fold: cover screen gets phone layout; unfolded, a navigation rail and wide pages"。
- L77：Android 8+。
- L139：Compose + M3 Expressive。
- README **没有**宣称"桌面式双栏 / 动态取色（Monet）/ wallpaper 取色"，也未写 600/800/840 阈值；这些只在源码（上文）中。

---

## 2. 上游实际主题 / 动效系统

### 2.1 色彩：Lumen 调色板 + 标题艺术色，不是 wallpaper 动态色

`app/src/main/java/com/fahadali/lumora/ui/m3e/LumoraTheme.kt`

- KDoc L49-76：主题 seed = activity 的 **Lumen palette（标题美术/背景提取的强调色）**，经 material-kolor 生成完整 M3 scheme；无 art 或 "Living art" 关闭 → `lumoraGraphite` 无彩色 hue 灰阶；**"Never the wallpaper's dynamic colour, never One UI's accent"**（L66-68）。Shell chrome 用 host 600ms STANDARD 淡变；固定 seed 变化用 default effects spring；页面 palette 跟随时刻立即切换（`PAGES_CROSS_FADE = false`，L121）。
- `LumoraTheme(seed: Color? = null, dark: Boolean = isNight(), content)` L78-113；内部 `MaterialExpressiveTheme`（L107-111），`motionScheme = LumoraMotion`（= `MotionScheme.expressive()`，L293）。
- **主题淡变引擎**：`rememberThemeBlend` L171-202（首帧/关闭动画直接 snap；区分 HOST 与 OWN）；`BlendClock` L140-146；OWN 用 `defaultEffectsSpec`（L208-212）；HOST 跟随 host frame t（L213-224，`HOST_FOLLOW_MAX_NS = FADE_MS*4` L231）；`HostFollow` L239-264；`inShellChrome()` L271-280 依据 fragment id（`fragment_container`/`shell_root`）决定是否跟随 host；隐藏时 host look 保留并在显示期追上（L301-317）；`rememberPageShown` L325-340。
- `LocalLumoraSeed` L372；`LumoraLightTheme` L396-428（neutral scheme → warm light seed，同一 progress 轴）。
- `lumoraAccent()` L437-451（neutral → amber tone 80，常量 `LIGHT_ACCENT_TONE = 80.0` L451）。
- `lumoraGraphite(amount)` L464-495（HCT chroma 缩放，error 角色不动）。
- **对比度/可访问性工具**（实际代码）：`legibleOnPrimary` L504-513 最少 7:1（hue tone 10 或黑白）；`legibleOnContainer` L520-533 最少 7:1（±2 tone 步进）；`darkContainer` L539-546（tone ≤36 否则 30，`DARK_CONTAINER_MAX_TONE=36`、`DARK_CONTAINER_TONE=30` L545-546）；`isNight()` L902；`wcagContrast` L918。
- 页面底色：`lumoraPage` = scheme.surface（L556）；`LumoraPageLight` L567；`rememberLumoraPageLight` L570-585：纵向渐变，top = mid @ `PAGE_GLOW 0.38` over deep，end 0.55；deep 页角色优先，否则 surface（L592-594）。
- 标题主题：`LumoraTitleTheme(palette)` L608-616，仅当 Living art 开且 `palette.source != SYSTEM` 时 seed = `art.accent`。
- 防"基线紫"：`awayFromBaseline` L625-629 / `Argb` L637-650 避开 M3 baseline lavender 带；`lumoraSeed` L661；`awayFromError` L670。

`ui/lumen/ArtPalette.kt`（381 行）—— **实际标题美术取色算法**：

- `Roles(deep, mid, glow, ink, accent, onAccent)` L15；`ArtPalette(key, art, pageDark, pageLight, source, neutral)` L26-33；`enum Source { BACKDROP, POSTER, MOOD, SYSTEM }` L34。
- `page(dark)`：纯黑模式覆盖 → deep #000（L41-47）；`playLabel` 白字达 7:1 否则 NEAR_BLACK `0xFF0B0B0C`（L49-61）。
- `fromSwatches` L73-123：OKLCH 计算；灰色主导 C<0.04 取 V 的 hue @0.75 chroma；hue 差 >45° 则全部角色用 vivid hue；仅 SYSTEM 或全 chroma<0.015 才走中性银灰。
- 目标值 L201-227（示例）：ART deep L.20/C.10、mid .30/.13、glow .84/.19、accent .66/.21；PAGE_LIGHT deep .94/.085、mid .885/.115、glow .55、accent .52。
- 参数：`CHROMA_GAIN 2.0` L182、`CHROMA_FLOOR .55` L189、`FLOOR_FROM_C .015` L190；对比度下限 `INK_ON_DEEP 7 / INK_ON_MID 4.5 / ON_ACCENT 4.5 / GRAPHIC 3 / TEXT 4.5` L233-237；回退修正循环 L274-369；中性 seed `0xFF7D756F` L156；`system(context)` L136-140（固定 AppColour palette 或中性，**不读壁纸**）。

`ui/lumen/LumenHost.kt`（251 行）—— **页面级调色板合成**：

- `FADE_MS = 600L` L39；`SNAP_MS = 300L` L42；`PRIORITY_STAGE = 10` L45；`STATE_KEY = "lumora_lumen_key"` L47。
- KDoc L18-35：每个 activity 一个 palette；优先级高者胜、同优先级最近者胜；600ms `Motion.STANDARD` 在 **OKLab** 空间插值淡变；淡变中途新 show 从当前屏幕帧起算；**前 300ms 直接 snap**（折叠/恢复落在终态）；Living art 关 → system；跨重建保存/恢复 key。
- `Frame(art, pageDark, pageLight, t)` L70；`system` L77；`show(p, owner, animate=true, priority=0)` L133-138（替换同 owner 项）；`clear(owner)` L141-144；snap 判定约 L186：`!animate || uptimeMillis < snapUntil || !ValueAnimator.areAnimatorsEnabled() || ...`。
- 生命周期 `ON_START` 重读 Living art / system（L100-107）；pureBlack / app colour 变化时会 `recreate()`。

### 2.2 排版（Typography）

`ui/m3e/LumoraTheme.kt`：

- `LumoraHeaders.FACE = HeaderFace.GOOGLE_SANS_ROUNDED`（L694-695），唯一开关；`LumoraTypography` getter L726-728；`LumoraTypography(face)` L734-779：以 `Typography()` + bundled Roboto Flex 为 body 基础；`display*/headline*` 及其 `*Emphasized` 用 header family、SemiBold/Bold 并缩放字号/行高；`title/body/label` 保持 Roboto Flex。
- `HeaderTuning` L786-801：Bricolage 1.0 / -0.01em wordmark .28em；Unbounded .76 / -0.02；Syne .86 / 0；Roboto 1.0 / 0；GSR 1.0 / 0 wordmark .26em。
- 派生样式：`rowHeader` L812（titleLarge 尺寸、header face SemiBold 单行）、`pageTitle` L826、`sheetTitle` L835、`wordmark` L843。

Cinematic 传统页（XML 视图）另有独立字阶：`ui/cine/CineType.kt`（102 行）：

- L10-18：注释明确这是 `docs/DESIGN_CINEMATIC.md 3.1` 在 bundled Roboto Flex 上的 Cinematic 字阶（旧为 One UI Sans）；"three or four sizes per screen, far apart, and real weights (400/500/600/700)"。
- `Role` 枚举 L25-63：DISPLAY_L 34/40 700 -0.01em；DISPLAY_M 28/34 700；TITLE_L 22/28 700；ROW_TITLE 20/24 700；ROW_SUBTITLE 13/18 400；CARD_TITLE 15/20 600；TILE_TITLE 13/18 600；BODY 15/22 400；META 13/18 500；LABEL 12/16 500；CHIP 12/16 600 +0.01；OVERLINE 12/16 700 +0.08 caps；BUTTON 16/20 600；NUMERAL 24/28 500 tnum；PLAYER_TITLE 17/22 600。单位 sp，跟随用户字号（L15-17）。
- 即上游同时存在两套排版 token：Compose 侧 `LumoraTypography`（M3 Expressive），XML 侧 `CineType`（Cinematic）。移植时不能混成一个，需明确取舍。

### 2.3 形状 / 间距 / 表面层级

- 形状（实际使用，非中央 token 表）：`LumoraTiles.kt:170` poster `RoundedCornerShape(8.dp)`、L173 wide 10dp、L176 plate 8dp；`HeroShowcase.kt:907` hero card 半径；`TopBarStrip.kt:426` `MaterialShapes.Cookie9Sided → Circle` morph；`LumoraEmptyState.kt:159,248` Cookie9Sided chip；`TonightPlanCard.kt:128`、`SettingsForms.kt:56` 28dp；`LumoraRowHeader.kt:202` PressShape 16dp；列表行 `MaterialTheme.shapes.extraLarge`（`LumoraTiles.kt:1393`），条带 plate `large`（:1751）；chips 用 `FilterChipDefaults.shapes()`（`LumoraChips.kt:280`）。**未发现集中式"表面层级 token 表"**；层级靠 Material color roles + 页面渐变 + `lumoraGlow`/呼吸场（`BreathingField.kt`）表达，无 elevation 体系。
- 间距：核心是 `CineSizes.GAP_DP = 8`（L23）与三档 inset 16/24/32，`LARGE_MIN_DP=840` 时升到较宽档（L65-69）；没有独立 spacing scale 对象。
- **M3E 组件动效规范**（实际 API）：`MotionScheme.expressive()` 定义于 `LumoraTheme.kt:293`；组件直接使用其 `defaultSpatialSpec/fastSpatialSpec/defaultEffectsSpec/fastEffectsSpec`（`HeroShowcase.kt:1287-1290,1575,1962,2056`；`LumoraTiles.kt:397,599,1311,1570`；`LumoraSwipeAway.kt:126,170`；`TopBarStrip.kt:241,358,422,432`；`LumoraTopAppBar.kt:362-363`；`LumoraLongPress.kt:408,462`）。

### 2.4 动效时长 / 曲线 / 弹簧

`ui/common/Motion.kt`（72 行）：

| 标识 | 行 | 值 |
|---|---|---|
| `Motion` object | 12 | — |
| `EMPHASIZED` | 14 | `PathInterpolator(0.2, 0, 0, 1)` |
| `DECELERATE` | 16 | `PathInterpolator(0.22, 0.25, 0, 1)` |
| `ACCELERATE` | 18 | `PathInterpolator(0.4, 0, 1, 1)` |
| `STANDARD` | 20 | `PathInterpolator(0.4, 0, 0.2, 1)` |
| spring | 22 | `OvershootInterpolator(tension = 1.6f)` |
| `QUICK / MEDIUM / SLOW` | 24-26 | 180 / 320 / 480 ms |
| `FADE` | 29 | 200 ms |
| `STAGGER` | 32 | 40 ms（最多 6 项） |
| `riseIn` | 49-54 | duration = MEDIUM + 60 = **380ms**，DECELERATE，位移 24dp |
| 触觉 | 57-59 | tick / confirm / longPress |

- `ui/main/SectionMotion.kt`：`FAST_DURATION_MS = 420`（L55）、`FAST_EFFECTS_STIFFNESS = 3800f`（L59）；入口守卫 `ValueAnimator.areAnimatorsEnabled() && !PowerSaver.on`（L130）。
- 弹簧全部走系统 `MotionScheme.expressive()` 的 spec，**没有**自定义弹簧数值表（除了 `OvershootInterpolator(1.6)` 与 `SectionMotion` 的 420ms/3800 刚度）。
- 折叠/重建时首帧不播放：`LumenHost.kt:186` snap 条件 + `SNAP_MS = 300`；`DetailsActivity.kt:381-393` `animate=false` 重显。

### 2.5 Reduced motion（实际状态）

- 全仓 grep `reduceMotion` **0 命中**：上游没有独立的"减少动效"偏好设置/工具。
- 实际机制 = 读系统动画开关：`ValueAnimator.areAnimatorsEnabled()` 出现在 `LumenHost.kt:186`、`LumoraTheme.kt:185`、`SectionMotion.kt:130`、`LumoraNavigationBar.kt:258`、`HomeScreen.kt:848`、`HeroShowcaseHost.kt:695`、`SourceChooser.kt:437`、`BreathingField.kt:188,327`、`MomentPolicy.kt:70`、`LumoraPerf.kt:85` 等；部分再叠加省电（PowerSaver）判断。动画关闭时**直接对齐终态**（snap / 无淡变），而不是仅减时长。
- 对比 MAZHA：MAZHA 已有统一 `ExpressiveSpringProfile.reduceMotionOf(context)`（`MAZHA_MOTION_LANGUAGE.md:101-112`），移植时继续以 MAZHA 入口为准，不引入上游式分散判断。

---

## 3. 与 MAZHA 现状对照

### 3.1 自适应 / 布局

| 维度 | Lumora（实际） | MAZHA（实际 / 规范） | 差距 |
|---|---|---|---|
| 宽度分类 | 内容档 `CineSizes`：<600 / 600-839 / ≥840；导航 rail ≥800；双栏次级页 ≥800；`DeskMetrics.widthDp` 直接读 `screenWidthDp` | `lib/adaptive/layout_decision.dart:8-12,169-174,277`：`DensityTier` compact/<600、标准 600–900、更宽；`decideLayout(… shortHeightThreshold = 480)`；规范 `docs/design-system/MAZHA_ADAPTIVE_LAYOUT.md:36-38` 三档 `bSingle <600`、`bTwoPane 600–<1000`、`bMultiPane ≥1000`；`hShort <480`（:44-45） | 阈值体系不同（800/840 vs 600/1000），**不能直接照搬常量**；MAZHA 的门槛以规范为准，内容密度可借 `CineSizes` 的"每屏可见格数/最小格宽推导"思想 |
| 折叠/铰链 | `DetailsActivity` configChanges 原地；MainActivity 重建+恢复；`FoldingFeature` 细节未在本次抽查文件中直接出现，`DeskMetrics` 只看窗口宽 | `lib/adaptive/fold_environment.dart`、`fold_environment_scope.dart`（读 `FoldingFeature` 等）；`app_shell.dart:75` `MethodChannel('m3catvod/fold_probe')`、L133 120ms 防抖；`detail_layout.dart:15` 铰链 gutter 由 `decideLayout` 扣除 | MAZHA 折叠基础设施更明确；上游的"折叠/重建时调色板与滚动保持"是可借用的行为模式 |
| 导航 | rail ≥800 + 底部 bar 二态（`LumoraNavigationBar.kt:1304-1338`） | 永久液态 `NavigationDock`（`app_shell.dart:286,377`，`shell_inset.dart` 的 `kFloatingDockMinWidth`、`verticalDockFor`）；规范 `MAZHA_ADAPTIVE_LAYOUT.md:79-81` 明确"宽屏自动换 NavigationRail 算回退" | **硬冲突**：不移植 rail；可借底部 bar 的"按压收缩/单 pill 坍缩/滑行选中"动效语义（但须落到 MAZHA Dock 组件与 P9 之外的文件） |
| 主壳状态保持 | MainActivity `IndexedStack` 不适用；页面重建式 + saved state + dialog payload | `app_shell.dart:246-249` `IndexedStack` 保活全部 tab；L91-95 220ms `_pageEnter` 进入动效（只重跑此层、不重建页面） | MAZHA 已有；可借上游"折叠瞬间不重放动画"（snap）与"重建后恢复滚动/展开/调色板" |
| 详情双栏 | **无**：标题页永远整页（`DeskMetrics.kt:25-26`、`DetailsActivity.kt:377-379`）；仅设置/下载/插件列表双栏 | `lib/ui/detail/detail_layout.dart:53,57,59-63,80,94-95,109,116`：`_kDetailPaneMinWidth=320`、`_kAutoTwoPaneWidth=840`、`decideLayout` 约束 `minPaneWidth:320,maxPanes:2`；`landscape && width≥840` 自动双栏；`expandAuxiliary || autoWide`；可切换 `canTogglePanes`；`unified_detail_view.dart` 负责壳（`_expandAuxiliary` 开关、L874-877/L1015 布局应用） | 上游**没有可直接对照的详情双栏实现**；MAZHA 自己的 840landscape 规则与规范 600 双栏需核对（规则要求以规范为权威，840 是实际内容阈值，见 §6 待决项） |
| 发现页 | 无独立"发现"页证据；Home = hero 轮播 + 各 rails + 悬停预览（≥600）+ hover 驱动 host；搜索结果独立页 | `lib/ui/discover/discover_view.dart`：单列 `CustomScrollView` + 多条 Sliver rails（`_Rail` L903、`_MovieRail` L874、`_PeopleRail` L1032、`_FacetSection`、模块区 L625-636）；内嵌搜索切换（`_searchOpen` L119、`DiscoverSearchBar` L333、`_searchSections` L647、`_buildSearchBody` L661、450ms debounce L252）；HeroPalette → 顶部渐隐色（L173、301-302、557-559）；无宽屏多栏/预览面板 | 可借：搜索从"内嵌切换"到"独立聚焦态"的 morph 语义、hover 预览（桌面/鼠标场景）、`CineSizes` 的可见项数思路、Hero showcase 与 rail 的对齐；MAZHA 的 bMultiPane 发现页（海报墙+预览）规范要求仍需 MAZHA 侧设计，上游无实现可抄 |
| 搜索页 | `SearchScreen` 单一 theme、idle→typing 的字段上移 + 结果网格；`SearchMetrics` 3/5 列 | `lib/ui/search/search_view.dart`：仅高度 compact 分支（L498-503 `_kSearchCompactHeight`、L1084 等），`maxCrossAxisExtent: 132`（L1051）自适应列数，`compact` 贯穿多处；无 `decideLayout`、无宽度档分支 | MAZHA 搜索已用最大格宽自适应（≠ 上游按可见数推导）；可借 idle/typing 状态布局切换、搜索 seed 主题（受 token/P9 约束）；搜索页窄/宽验证可补 |
| 输入派发 | `screenWidthDp` 直接读 Configuration | `decideLayout` 接 available size / insets / 折叠信息；规范禁用机型字符串/固定 dp | 保持 MAZHA 体系 |

### 3.2 主题 / Token

| 维度 | Lumora（实际） | MAZHA（实际） | 差距 / 可移植性 |
|---|---|---|---|
| 种子来源 | 标题美术调色板（Lumen/ArtPalette，`Source.BACKDROP/POSTER/MOOD/SYSTEM`）；明确**不用** wallpaper dynamic color / One UI accent（`LumoraTheme.kt:66-68`） | `lib/theme/appearance_scheme.dart:9-50`：优先级 emoji 主色 > 背景取色 > 图片取色(image monet) > 六槽 tuple > 自定义 primary；`dynamicColors` 打开且系统支持时用系统动态色（`dynamic_accent.dart:14` `systemAccentProvider`，`appearance_scheme.dart:65-80` → `color_scheme.dart:31-50` `dynamicBase` > tuple > `ColorScheme.fromSeed`） | MAZHA **支持** wallpaper dynamic color，且是设置项；上游刻意不用。→ 移植 Lumen 标题取色时只能作为**可选种子源**加入 MAZHA `resolveAppearanceColoring` 优先级链，且 `lib/theme/**` 是 P9 保护区，改动需单独批准；不能禁用 MAZHA 现有 dynamicColor 行为（否则回归） |
| 标题美术取色 | `ArtPalette.fromSwatches` OKLCH 算法、对比度下限、回退修正（详见 §2.1） | `lib/ui/discover/hero_palette.dart`（`HeroPalette`，HSL 32 级量化、sat 加权、安全明度区间、缓存；被 `discover_view.dart:45,123,173,301,445,554-559` 使用，仅 discover/hero 顶部渐隐，不驱动全主题） | 可将 MAZHA 的 `HeroPalette` 升级为"页面级 seed/调色板"（OKLCH 化、Source 分类、对比度钳制），但落点**不能**是 `lib/theme/**`；需在 `lib/ui/**` 新增一个消费层或修改 `lib/theme/color_scheme.dart`（P9，禁） |
| Scheme 生成 | material-kolor 生成完整 M3 scheme（含 expressive 语义）；`lumoraGraphite` 中性回退；`awayFromBaseline` 防基线紫；`lumoraAccent` amber | `lib/theme/color_scheme.dart:10-63,68+` `resolveColorScheme`：dynamicBase / tuple / `ColorScheme.fromSeed` + `ColorStyle` 9 种 + contrastLevel；后处理管线（L68+、`expressiveOn` L357、error hue/chroma L311-317、`tonalSpot`） | 概念同构：MAZHA 已有 MCU fromSeed + 后处理。可借"防基线紫"校验逻辑与 7:1 primary 文本对比度钳制（`legibleOnPrimary`/`legibleOnContainer`）作为**新测试/工具函数**；实现落在 P9 外或获批后改 `color_scheme.dart` |
| 表面层级 | 无显式 token 表；M3 color roles + `rememberLumoraPageLight` 渐变 + glow + BreathingField | `docs/design-system/MAZHA_DESIGN_TOKENS.md:132` §7 表面与层级（page/card/block/inset 四层）、`lib/ui/surface.dart`；:141 §8 视口（折叠）；:154 §9 几何律 | 不移植上游渐变作为 token；MAZHA 四层表面为权威；可借"page light 作为单一主题派生渐变"作为局部视觉层（不新增 token 前须登记） |
| 排版 | M3 type scale（`LumoraTheme.kt:734-779`，display/headline 换 header face）+ Cinematic XML `CineType` 15 个 Role（`CineType.kt:25-63`） | `MAZHA_DESIGN_TOKENS.md:70` §3 字阶（13 级，`lib/ui/typography.dart`；display 40/44 700、pageTitle 24/30 600、headline 17/22 600、body 17/22、caption2 11/13 等，`.ap()/.mAp()` 缩放） | MAZHA 已有完整 token 与缩放；上游两种排版互相冲突且依赖专有字体（Google Sans Rounded 非开源、Roboto Flex bundled）→ **不移植字体文件/字阶**；可借"header face 仅用于 display/headline、比较度/词标 tuning"作为未来可选特性，但需新字体与 P9/pubspec（禁） |
| 形状 | 8–10dp 卡片、28dp 大面板、16dp 按压、Cookie9Sided 形变 | `MAZHA_DESIGN_TOKENS.md:43` `AppCorner none 0/xs4/sm8/md16/lg20/xl24/xxl28/alert34/full1000`；:52 对话框 alert 34；:58 按压收角（`ExpressiveTokens`）；:166 分组列表外 28/内 4 | 不同但可映射：上游 28dp 面板 ≈ `AppCorner.xxl`，8dp poster ≈ `AppCorner.sm`；**按 MAZHA token 映射，不引入上游裸值**；Cookie9Sided 形变可借到 MAZHA 已有 `expressive_shapes` 依赖（pubspec:50） |
| 间距 | `GAP_DP=8`、inset 16/24/32 | `MAZHA_DESIGN_TOKENS.md:86` §4 间距（base 4；页边距 16 compact / 24 expanded ≥600；section 24、item 12、图文 8） | 基本吻合；可借 inset 的"三档"里 32dp 超大档（对应 MAZHA bMultiPane/更宽）作为未来 token 候选（需登记） |
| 动效时长 | `QUICK/MEDIUM/SLOW = 180/320/480`、`FADE 200`、`STAGGER 40`、`riseIn 380`、Lumen 淡变 600、导航 pill 等 M3E specs | `MAZHA_MOTION_LANGUAGE.md:19-27`：`instant 120 / fast 200 / medium 280 / transition 300 / dialog 220`；Expressive 弹簧层（`ExpressiveMotion.spatialFast/Default/Slow`、`effectsFast/Default`）；`MAZHA_DESIGN_TOKENS.md:110-129` 同 | **不替换时长 token**；可借的语义：主题淡变 600ms 的 OKLab 插值与"优先级/最近者胜"的调色板仲裁（→ MAZHA 可用 `medium/transition` 或 Expressive effects 弹簧重定时）；"折叠/恢复首 300ms snap"（→ MAZHA 已有 reduce-motion 入口） |
| Reduced motion | 分散 `ValueAnimator.areAnimatorsEnabled()`，无独立设置 | `MAZHA_MOTION_LANGUAGE.md:55-58,101-112`：唯一入口 `ExpressiveSpringProfile.reduceMotionOf(context)`；减少动效时换临界阻尼高刚度而非 `active:false` | 保持 MAZHA 唯一入口；不移植上游分散判断 |
| 动效护栏 | 无统一"减少动效"API；`snapNext` 折叠/省电 | `MAZHA_MOTION_LANGUAGE.md:125-129` 守卫测试：减少动效判定只允许 profile 一处 | 沿用 MAZHA 守卫测试，新增主题淡变/调色板逻辑须走 profile |

---

## 4. 许可证 / Clean-room 建议

1. **许可证事实**：`_refs/Lumora/LICENSE:1-2` 为 GNU GPL v3；MAZHA 为 GPL-3.0。GPL-3.0 源码的衍生作品在 GPL-3.0 下分发是许可兼容的，但必须保留版权与许可证声明、提供对应源码。**注意**：MAZHA 现有 `docs/migration/lumora_port/MAZHA_P14B_LUMORA_SOURCE_LICENSE_AUDIT.md` 审计的是另一个上游（LumoraPlayer / "Lumora"，PolyForm Noncommercial 1.0.0）；两者是**不同仓库、不同许可证基线**，不能沿用旧审计结论覆盖本上游。
2. **本项目既定方针**：MAZHA 对 Lumora 的既有路线是"独立 Flutter 重写、不照抄上游源码/资源"。建议继续：
   - **只移植语义、算法公式与交互行为**（如：宽度阈值必须按 MAZHA 规范重新推导；调色板 OKLCH 目标值/对比度下限属"方法"而非表达，可独立实现并注明灵感来源）；
   - **不复制** Kotlin/Compose 代码、XML 布局、字符串/图标/位图、`material-kolor` 库、bundled 字体（Roboto Flex 的 OFL 虽可再分发，Google Sans Rounded / Bricolage / Unbounded / Syne 的授权需逐个核对；本任务不触碰 `pubspec.yaml` 字体区，故全部排除）；
   - 每个移植 PR 附来源 commit `a1cc950…`、文件:行号、许可证 GPL-3.0 与"独立实现"声明；若实质复制了受版权保护的表达，则该文件按 GPL-3.0 标注并保留上游版权声明。
3. **clean-room 现实性**：本次调研已阅读源码，因此严格意义的"净室"（未读源码的独立实现）已不成立；应采用"**许可兼容的独立重实现 + 来源审计**"，而不是宣称 clean-room。若组织需要真正净室，需由未读源码的实现者基于本文档（不含代码摘录）实现。
4. **字体/资源**：`LumoraFonts` 与 `assets` 下的字体不进入 MAZHA；MAZHA 已有自己的排版 token（`lib/ui/typography.dart`）。
5. **无新增依赖前提**：`pubspec.yaml` 在 P9 清单中，本次不新增 `material_color_utilities`（已有 ^0.13.0，见 pubspec.yaml:16）、`motor`（已有 ^1.1.0）、`expressiveshapes`（已有）等——可复用现有依赖实现，不需碰 pubspec。

---

## 5. 保护目录 / 阻塞项

**P9 保护区（本次未修改，后续按规则须单独批准/hunk 隔离）**：`lib/ui/player/**`、`lib/theme/**`、`pubspec.yaml`、`android/catvod/**`、`spider/**`。

| 项 | 状态 | 说明 | 影响 |
|---|---|---|---|
| B1 主题 seed 接入点 | **BLOCKED（需批准）** | 要把 Lumen 标题取色纳入主题优先级链，必须改 `lib/theme/appearance_scheme.dart:20-50` / `color_scheme.dart:22-63`（P9） | 任何"标题美术驱动全主题"的移植都卡在此；未经批准只能做 `lib/ui/**` 内的局部调色板（不驱动全局 scheme） |
| B2 新字体 / header face | **BLOCKED** | `LumoraTypography` 依赖专有字体 Google Sans Rounded 与 bundled 字体；`pubspec.yaml` 是 P9 且字体引入需许可审查 | 不移植 header face；Cinematic 字阶只作为映射参考 |
| B3 依赖新增 | **BLOCKED** | `pubspec.yaml` 禁改；结论：不新增依赖（现有 material_ui/material_color_utilities/motor/expressiv* 已足够做 §2 中可移植部分） | 无 |
| B4 原生折叠事件 / 平台通道 | **BLOCKED（需批准）** | `android/catvod/**` 受保护；MAZHA 已有 `m3catvod/fold_probe`（`app_shell.dart:75`）与 `lib/adaptive/fold_environment.dart`，优先复用，不加新原生码 | 除非复用通道不足 |
| B5 导航 Rail | **不可移植（设计冲突）** | MAZHA 规范 `MAZHA_ADAPTIVE_LAYOUT.md:79-81` 明确禁止宽屏换 rail；`app_shell.dart` 已是永久 Dock | 只移植底部 bar 动效语义，不移植 rail |
| B6 详情双栏"从上游移植" | **N/A（上游无此实现）** | 上游标题页永远整页（`DeskMetrics.kt:25-26`）；MAZHA `detail_layout.dart:57,94` 的 840 自动双栏是 MAZHA 自有 | 只能借"重建保持状态 / 折叠不重放动画"的行为，不能借布局 |
| B7 真实 Lumen 动态取色 | **需数据层支持** | `ArtPalette` 输入是标题美术 swatches/palette；MAZHA `HeroPalette` 的输入源与缓存需确认能提供等价 swatch 集（`lib/ui/discover/hero_palette.dart`） | 先做算法/工具函数层，再考虑接入 |
| B8 三栏发现页 | **N/A（上游无实现）** | `MAZHA_ADAPTIVE_LAYOUT.md:38,71+` 的 bMultiPane 发现页（海报墙+预览）上游没有对应；只能借 `CineSizes` 可见格数/`HoverShowcase` 悬停思路 | MAZHA 侧自行设计 |
| B9 统一门槛漂移 | **需决策** | 上游自身三套门槛（600/800/840，且 `LumoraGridFit.kt:17-18` 注释与 `DeskMetrics.kt:20` 不一致）；MAZHA `detail_layout.dart:57` 840 vs 规范 `MAZHA_ADAPTIVE_LAYOUT.md:37` 600 双栏也存在不一致 | 需在 backlog 中先对齐规范/实现（见 §7） |

---

## 6. 可现实移植到 Flutter 的候选（保留 MAZHA Token + 避开 P9）

1. **布局决策对齐与统一**（P0）：以 `MAZHA_ADAPTIVE_LAYOUT.md:36-38,44-45` 为唯一断点（600/1000、hShort 480）；复核 `detail_layout.dart:57` 的 840 与 `layout_decision.dart:12` 的 "600–900" 注释/实现是否与规范一致；新增 `layout_decision` 的宽度×高度×insets 回归测试（含宽且矮窗口）。借上游"窗口尺寸实时派生 + 折叠/旋转瞬间 snap 首帧"。
2. **折叠/旋转时状态保持**（P0/P1）：主壳 `IndexedStack`（`app_shell.dart:246-249`）已保活；补"折叠瞬态 120ms 防抖（已有 L133）+ 进入动效不重放（220ms `_pageEnter` L93-95）"验证；详情借 `unified_detail_view.dart` 的 `_expandAuxiliary`/滚动偏移状态；可参考 `DetailsActivity.kt:395-404` 的字段清单做"哪些状态必须存活"测试。**不动 `lib/ui/player`**。
3. **调色板/对比度工具层**（P1，`lib/ui/**` 新文件，不动 P9）：把 `ArtPalette` 的对比度钳制（7:1 primary/container、4.5:1 text、3:1 graphic、OKLCH 目标、色相分裂/灰主导规则）实现为纯 Dart 算法，以 MAZHA `HeroPalette` 的 swatch 为输入，输出 `ThemeData` 之外的"页面调色板"对象；只用于 discover/hero 渐隐与局部色，不改 `lib/theme`。附单测 + 与上游期望值对照表。
4. **搜索聚焦态 morph**（P1，`lib/ui/search/search_view.dart`、`lib/ui/discover/discover_view.dart`）：借 `SearchScreen.kt:173-188` 的 Idle→Typing 单弹簧上移、结果网格切换、过滤 chips 下 wavy progress；落点走 MAZHA `AppMotion.medium` + `ExpressiveMotion` 弹簧（**不改时长 token**）；宽度分支不照抄 3/5 列，改按 MAZHA `maxCrossAxisExtent`/`CineSizes.visible` 思想推导；仅高度 compact（`search_view.dart:498-503`）保留。
5. **Home/Discover 悬停预览**（P2）：只在 ≥MAZHA 双栏门槛时启用 hover preview（对齐 `HomeScreen.kt:1304,1319-1320` 的 600dp 语义；Flutter 桌面/鼠标才触发）；不用上游 rail。
6. **M3E 形状/按压动效映射**（P2）：上游 28dp 面板、Cookie9Sided 形变、按压收角 → 映射 MAZHA `AppCorner.xxl`/`alert`、已接入的 `expressive_shapes`、`ExpressiveTokens` 按压收角（`MAZHA_DESIGN_TOKENS.md:58,166`）；不引入裸值；补 token 映射表。
7. **主题淡变仲裁模式**（P2）：借 `LumenHost` 的"优先级高胜、同优先级最近者胜 + OKLab 插值 + 首 300ms snap"实现为 UI 层状态机（非主题改动），配合 MAZHA reduce-motion 单一入口；先只在 discover hero/详情页头做，不动 `lib/theme`。
8. **Typography header-face tuning**（P3，**BLOCKED by P9/字体**）：仅记录为未来选项；本轮不实现。

---

## 7. 优先级 Backlog（独立提交拆分）

> 每个提交只含一个主题、显式文件清单；不触碰 P9 目录；提交前跑 `flutter analyze lib --no-pub` + 相关测试 + 视口自检（`MAZHA_VIEWPORT_HARNESS.md`）；遵循 MAZHA 九步阶段同步（真机验收 → 报告 → commit → push → 三方比对）。所有提交为**后续计划**，本次未执行。

| # | 提交 | 范围（文件） | 内容 | 验收 |
|---|---|---|---|---|
| 1 | `docs(lumora-port): adaptive-theme research` | `docs/migration/lumora_port/_research_adaptive_theme.md` | 本调研报告 | 路径存在、UTF-8、无生产改动 |
| 2 | `test(adaptive): lock layout thresholds to spec` | `test/**`（新增） | 为 `decideLayout`/`DensityTier`/`hShort` 建 600/1000/480 断点矩阵与宽矮窗口用例；记录 `detail_layout.dart:57` 840 与规范的差异为待决/对齐 | 测试通过；不改变生产行为 |
| 3 | `fix(adaptive): align detail two-pane threshold with spec` | `lib/ui/detail/detail_layout.dart`（+测试） | 若规范确认为唯一权威：将自动双栏门槛与决策来源统一（或补登记偏离理由）；保留 `canTogglePanes`/min pane 320 行为 | 单测+视口回归；真机 Fold6 展开/半折/外屏截图 |
| 4 | `feat(adaptive): preserve state & snap transitions across fold/resize` | `lib/ui/shell/app_shell.dart`、`lib/ui/detail/unified_detail_view.dart`、`test/**` | 折叠/旋转瞬态不重放 220ms 进入动效；详情展开态/滚动偏移/搜索状态跨 resize 保持；复用 fold debounce | widget 测试（resize 序列模拟）；真机折叠用例 |
| 5 | `feat(ui): lumora-style palette contrast utilities` | `lib/ui/palette/**`（新，非 P9）+`test/**` | 纯 Dart OKLCH/对比度钳制工具（7:1/4.5:1/3:1、色相分裂、中性判定），输入 `HeroPalette` swatch；不改 `lib/theme` | 单测对照目标常量（`ArtPalette.kt:201-237`） |
| 6 | `feat(discover): hero palette drives local page accents` | `lib/ui/discover/discover_view.dart`、`hero_palette.dart`（非 P9）+测试 | 用提交 5 的工具层替代/增强 HSL 渐隐；加 `Source` 分类元数据（仅 local），不驱动全局 scheme | 截图对比、对比度断言、性能缓存测试 |
| 7 | `feat(search): idle-to-typing morph with MAZHA motion tokens` | `lib/ui/search/search_view.dart`、`lib/ui/discover/discover_view.dart` +测试 | 借 `SearchScreen.kt:173-188` 语义做聚焦态过渡；只用 `AppMotion.medium`/`ExpressiveMotion`；宽度自适应沿用最大格宽，不照抄 3/5 列；减少动效走 profile | 多尺寸视口测试+reduce-motion 测试+真机 |
| 8 | `feat(discover): hover preview on wide pointer layouts` | `lib/ui/discover/**`（非 P9）+测试 | 仅在 MAZHA 双栏门槛且指针 hover 可用时启用预览；不引入 rail | 桌面/平板视口测试+真机（Fold6 外接输入或开发者验证） |
| 9 | `docs(design-system): register expressive shape/motion mappings` | `docs/design-system/MAZHA_DESIGN_TOKENS.md`、`MAZHA_M3_ADAPTATION.md` 偏离登记、`MAZHA_MOTION_LANGUAGE.md` | 登记 28dp/Cookie9Sided/按压收角到 MAZHA token 的映射与偏离 ID（若新增裸值必须先登记） | 文档审阅；无生产改动 |
| 10 | （仅获批后）`feat(theme): title-art seed policy + contrast clamping` | `lib/theme/appearance_scheme.dart`、`color_scheme.dart`（P9，需 hunk 隔离批准） | 把美术 seed 作为可选优先级接入，保留 dynamicColors/imageMonet；加入 7:1 primary 文本钳制与防基线紫校验 | 需 P9 清单核对与 SHA-256；独立提交；回归主题测试 |

独立提交顺序说明：2/3/4 为自适应线；5/6/7/8 为 UI 线（依赖 5）；9 为登记；10 是唯一触碰 P9 的事项，默认不做，需操作者明确批准并遵守 P9 hunk 隔离流程。

---

## 8. 证据索引（可复核文件:行）

**上游（`_refs/Lumora/`）**
- `app/src/main/java/com/fahadali/lumora/ui/lumen/DeskMetrics.kt:6-8,13,20,22-28,34`
- `app/src/main/java/com/fahadali/lumora/ui/cine/CineSizes.kt:23-29,42,55-59,65-69,76-91,137-145,149-168,182-215,222-226`
- `app/src/main/java/com/fahadali/lumora/ui/main/LumoraNavigationBar.kt:140-163,223-224,258,1294-1338,1409,1416-1417,1484,1490-1497,1504`
- `app/src/main/java/com/fahadali/lumora/ui/main/MainActivity.kt:508-509,627-647,728,1032-1096,1155,1198-1201,1236,1445,1465-1478`
- `app/src/main/java/com/fahadali/lumora/ui/details/DetailsActivity.kt:102,377-404`
- `app/src/main/AndroidManifest.xml:40-48,105-109,114-117,120-126`
- `app/src/main/java/com/fahadali/lumora/ui/search/SearchScreen.kt:158-171,173-195`
- `app/src/main/java/com/fahadali/lumora/ui/common/SearchPill.kt:90,201`
- `app/src/main/java/com/fahadali/lumora/ui/home/HomeScreen.kt:848,1302-1320`
- `app/src/main/java/com/fahadali/lumora/ui/home/HeroShowcaseHost.kt:118,695`
- `app/src/main/java/com/fahadali/lumora/ui/home/HeroShowcase.kt:363,373,533,907,1287-1290,1575,1962,2056`
- `app/src/main/java/com/fahadali/lumora/ui/m3e/components/LumoraGridFit.kt:17-18`；`LumoraGrid.kt:63-71`
- `app/src/main/java/com/fahadali/lumora/ui/downloads/DownloadsScreen.kt:203-207`
- `app/src/main/java/com/fahadali/lumora/ui/stremio/ExploreAddonsScreen.kt:222-224`
- `app/src/main/java/com/fahadali/lumora/ui/settings/SettingsScreen.kt:61`
- `app/src/main/java/com/fahadali/lumora/ui/details/PersonSheet.kt:384-394`
- `app/src/main/java/com/fahadali/lumora/ui/m3e/LumoraTheme.kt:49-76,78-113,121,140-146,171-231,239-340,372,396-451,464-546,556-594,608-616,625-670,694-695,726-801,812-843,902,918`
- `app/src/main/java/com/fahadali/lumora/ui/lumen/LumenHost.kt:36-47,70-77,100-107,133-144,186`
- `app/src/main/java/com/fahadali/lumora/ui/lumen/ArtPalette.kt:15-34,41-61,73-123,136-140,156,182-190,201-237,274-369`
- `app/src/main/java/com/fahadali/lumora/ui/common/Motion.kt:12-32,49-59`
- `app/src/main/java/com/fahadali/lumora/ui/main/SectionMotion.kt:55,59,130`
- `app/src/main/java/com/fahadali/lumora/ui/cine/CineType.kt:10-18,25-63`
- 形状/组件：`ui/m3e/components/LumoraTiles.kt:170,173,176,397,599,1311,1393,1570,1751`；`LumoraSwipeAway.kt:126,170`；`TopBarStrip.kt:241,358,422,426,432`；`LumoraEmptyState.kt:159,248`；`TonightPlanCard.kt:128`；`SettingsForms.kt:56`；`LumoraRowHeader.kt:202`；`LumoraChips.kt:280,518`；`LumoraTopAppBar.kt:362-363`；`LumoraLongPress.kt:408,462`
- Reduced motion 检索：`reduceMotion` 无命中；`ValueAnimator.areAnimatorsEnabled()`：`LumenHost.kt:186`、`LumoraTheme.kt:185`、`SectionMotion.kt:130`、`LumoraNavigationBar.kt:258`、`HomeScreen.kt:848`、`HeroShowcaseHost.kt:695`、`SourceChooser.kt:437`、`BreathingField.kt:188,327`、`MomentPolicy.kt:70`、`LumoraPerf.kt:85`
- `_refs/Lumora/LICENSE:1-2`；`_refs/Lumora/README.md:6-7,65-66,77,139`；git HEAD `a1cc950b90f8d57620d7c3ead579abfd9a32d9d5`

**MAZHA（`M3CatVod/`）**
- `lib/adaptive/layout_decision.dart:8-12,23,41,98,169-174,277`
- `lib/ui/shell/app_shell.dart:21,75,91-95,133,206,246-249,286,319-336,377-380,466`
- `lib/ui/detail/detail_layout.dart:15-16,26,32,44,53,57,59-61,80,94-95,109,116`
- `lib/ui/discover/discover_view.dart:45,119-123,173,200-266,301-302,325-350,366-376,445,554-559,585-636,647-730`
- `lib/ui/search/search_view.dart:496-503,521-528,563-571,1000,1051,1084,1685-1705`
- `lib/theme/appearance_scheme.dart:9-50,56-80`；`lib/theme/dynamic_accent.dart:14`；`lib/theme/color_scheme.dart:10-63,68,126-155,231-266,311-317,357,367-373`；`lib/theme/color_tuple.dart:5,27,144-168,200-201,416-435`；`lib/theme/app_background.dart:74,88,201`
- `pubspec.yaml:15-18,43,50-56,60-68`
- `docs/design-system/MAZHA_ADAPTIVE_LAYOUT.md:36-38,44-45,60,67,71,79-81,94,103,117`
- `docs/design-system/MAZHA_DESIGN_TOKENS.md:4,6-8,40-58,70,86,94,106-129,132,141,154,166-167,172-202`
- `docs/design-system/MAZHA_MOTION_LANGUAGE.md:8-10,19-27,36-42,55-58,76-112,125-129,159-164,194,232`
- 既有审计（不同上游/许可证）：`docs/migration/lumora_port/MAZHA_P14B_LUMORA_SOURCE_LICENSE_AUDIT.md`（LumoraPlayer，PolyForm Noncommercial 1.0.0）

---

## 9. 备注 / 尚待确认

- 本次抽查未直接阅读 `LumoraSchemes.kt`、`BreathingField.kt`、`PaletteQuantizer.kt`、`FieldBitmap.kt`、`MomentPolicy.kt`、`LumoraPerf.kt` 的完整实现；相关结论仅来自调用点与 grep，若需逐行证据可在后续补读（均为只读）。
- `SettingsScreen.kt:61` 的 `UNFOLDED_DP` 与 `DeskMetrics.kt:22-27` 的 KDoc 口径不一致；`LumoraGridFit.kt:17-18` 的 840 注释与 `RAIL_DP=800` 不一致——移植前必须以实际行为+MAZHA 规范重新定稿，本文不做裁决。
- MAZHA `detail_layout.dart:57` 的 840 自动双栏与 `MAZHA_ADAPTIVE_LAYOUT.md:37` 的 600 双栏口径存在潜在不一致；提交 3 应先行确认再改代码。
- 本文件为研究文档，**未修改任何生产代码**；除本文件外工作区无其他变更（P9 保护区未触碰）。
