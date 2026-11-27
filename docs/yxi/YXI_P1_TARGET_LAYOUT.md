# YXI-P1 详情页：按目标图重排（目标规格实现记录）

用户提供了一张影视详情页目标图（Apple TV 风格：全幅 Hero Artwork + 大面积作品主题色 + 胶囊控件 + 胶囊式分类 + 横向单集行），并要求
**MAZHA 的详情页整体就做成这个形态**，作为 P1 的正式验收依据；内容与功能仍然是 MAZHA 自己的。

本文记录：六段结构如何落到真实组件、视觉如何实现、哪些是真实能力、哪些还没在真机验证。

## 一、六段结构 → 组件映射

| 目标图区域 | MAZHA 实现 | 文件 |
| --- | --- | --- |
| ① 顶部悬浮操作区（左返回、右收藏/更多，圆形浅底控件，不用厚重 AppBar） | `DetailTopControls`（`SafeArea` + `Row`，`_CircleAction` 42×42、底色 `surface@0.72`），`detail_shell.dart` 无 `AppBar` | `detail_shell.dart`、`unified_detail_view.dart` |
| ② 大面积作品主视觉（背景图 + Logo + 片名 + tagline 融合） | `DetailHero(compact: true)`：`ClipRect` + `Transform.translate` 视差 + accent scrim；compact 形态不摆小海报，Logo 54 高、片名 `title1`、tagline 2 行；高度 420（短窗 320；**无任何主视觉素材时降到 300/240**） | `detail_hero.dart` |
| ③ 作品信息区（出品方/平台一行、原名、年份/片长/类型/评分胶囊、简介在主视觉下） | 顶部 `DetailStudioLine` 一行出品方；`_TitleBlock` 内原名 + metadata 胶囊（`BorderRadius.circular(999)`，accent 0.12 淡底）；简介在「资讯」页首 | `unified_detail_view.dart` |
| ④ 核心快捷操作（播放 / 收藏 / 更多） | `DetailQuickActions`：左侧 accent 实心「播放」胶囊（`_playFirst` → `playSourceEpisode`），右侧 `favoriteSlot` 装真实 `DetailFavoriteButton`，`onMore` 为栏切换（仅可双栏时出现） | `detail_shell.dart`、`detail_actions.dart` |
| ⑤ 内容分类胶囊栏 | `DetailCapsuleTabs(tabs: ['资讯','选集','换源'])`，选中 `onSurface@0.92` 实心、未选中 `onSurface@0.07`；分类按 MAZHA 真实能力组织，不用 Apple TV 的状态名 | `detail_shell.dart` |
| ⑥ 剧集与选集区 | 「选集」页：`共 N 集` + 线路 label + 横向 `DetailEpisodeRow`（左缩略图、中间「第 N 集」与画质、右侧播放/更多），数据来自真实站源 `episodes.episodeGroups`；另有「换源」页承载资源中心 | `detail_shell.dart`、`unified_detail_view.dart` |

## 二、视觉实现要点

- **整页主题色**：`DetailTintBackground` 用三段 `LinearGradient`（顶部 accent 与 surface 混合、中段渐弱、底部回到 surface），包住整个 `Scaffold` body；hero 与内容共享同一 accent，所以背景/按钮/胶囊/单集行是同一套色。
- **accent 来源**：`DetailAccent.resolve` 取海报（优先）或背景图的主色，经 `PosterPalette` 取色；缺图 → `no-url` 回落主题 primary；饱和度 <0.04 → `achromatic` 回落 primary；0.04–0.12 → 保色相提饱和到 0.32；暗色主题亮度 <0.20 → 提亮 0.18。整页不会固定成某一种颜色。
- **圆润语言**：快捷操作与分类栏高度 46 / 40，圆角 `999`；圆底控件 42；单集行缩略图圆角 12；不使用卡片堆叠，纵向连续流动。
- **回退**：图片走 `TmdbPicture`（缓存 + 原图档 + 失败卡 + 站源海报回退）；无 TMDB 资料时 Hero 退成主题色渐变 + 片名，且高度自动变矮，不留大片空白。

## 三、功能边界（未改变）

- 播放：仍然走 `playSourceEpisode`（`detail_actions.dart`），详情页不新起播放逻辑，播放器代码零差异。
- 收藏：顶部与快捷区共用同一个 `DetailFavoriteButton`，不做两套记账（快捷区用 `favoriteSlot` 承载同一控件）。
- 选集/换源：仍用 `EpisodeSection` 与 `_ResourceCenter`，数据来自站源，不接入 TMDB 集数。
- TMDB 资料季：仍在「资讯」页的 `DetailSeasonSection`，且明确「只切换 TMDB 资料，站源线路与选集不变」。
- 预告片：仍为系统外链（`DetailTrailerCard` → `launchUrl(..., externalApplication)`）。

## 四、真机取证（SM-W9025，Android 15，420dpi，内屏 707.0×822.9 dp）

| 证据 | 说明 |
| --- | --- |
| `t1_2144_structure.png` | 结构成立：全幅 hero、Logo+片名+tagline、出品行、metadata 胶囊、预告片卡、播放胶囊、分类胶囊栏 |
| `t2_2146_hero_and_controls.png` | 顶栏三个圆底控件可见（返回/收藏/更多）、hero 不再发白 |
| `t3_2146_tab_episodes_selected.png` | 分类栏切换到「选集」，选中态实心 |
| `t4_2146_episode_rows_real_source.png` | 真实站源 168 集：`共 168 集 AI` + 横向单集行（缩略图 / 第 N 集 / 右侧播放与更多） |
| `t5_2146_no_artwork_fallback.png` | 无 TMDB 资料 + 无海报时的回退（主题色渐变 + 片名 + 紧凑高度） |

## 五、未验证（NOT TESTED）

- 外屏竖屏、内屏辅助双栏下的目标图形态（本轮只截内屏竖屏单栏）。
- 内屏横屏、物理半展开与铰链避让下的目标图形态。
- 真实剧集缩略图（站源未提供单集图，当前显示占位图标）。
- 「追更」按钮：MAZHA 暂无真实追更能力，未渲染。
- Hero 视差在真机上的观感（滚动截图未取）。

## 六、已知限制

- 站源画质常为 `unknown`，单集行已过滤该占位值（`_qualityLabel`），不显示假信息。
- 诊断入口「TMDB detail (Inception 27205)」只存在于 `--dart-define=TMDB_PROBE_UI=true` 的诊断构建，正式包不含。
