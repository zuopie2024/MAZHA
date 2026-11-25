# B1 — 详情与选集页迁移（MAZHA Flutter + M3 Expressive）

准入：B0 PASS（`aadae47`）。本批独立实施、独立提交，不进入 B2。

## 0. 结论速览

| 项 | 状态 | 证据 |
|---|---|---|
| 详情页单一入口、旧选集组件彻底移除 | PASS | `git grep _SourcePanel/_LineChip/_EpisodeChip` = 0 |
| 海报 / 标题 / 副标题 / 年份地区类型 / 评分 | PASS | `b1_detail_top.png` |
| 简介展开 / 收起 | PASS（真机按钮切换已验证；本片简介 2 行，长简介展开仅单测覆盖） | `b1_synopsis_collapsed.png`、`b1_synopsis_expanded.png` |
| 演员及人物、导演/编剧/主演/公司/平台 | PASS | `b1_detail_top.png` |
| 线路列表（显示名走 `EpisodeGroup.label`） | PASS | `b1_episode_panel.png`（5 条线路 ×12 集） |
| 正序 / 倒序切换 | PASS | `b1_order_desc.png`（第12集 → 第01集） |
| 每 50 集分组 | PASS（单测）；真机 **NOT TESTED**（现有源最长 12 集） | `test/episode_selection_test.dart` |
| 全部剧集入口（底部弹层） | PASS | `b1_all_episodes_sheet.png` |
| 当前选中集标识 | PASS | `b1_back_state_kept.png`（第12集高亮） |
| 记住上次选集（跨重启） | PARTIAL（写入与回落已实现并单测；**跨进程重启未在真机验证**） | `PrefsEpisodeMemory` + 单测 |
| 换线后集数对应 | PASS | `b1_line_switch_kept_episode.png`（K+ → P1，仍是第12集） |
| 选集进入真实播放链路 | PASS（播放入口打通）/ 起播本身源站失败 | `b1_player_from_pick.png` + `ROUTECTX stage=UNIFIED … flag=线路K+`、`PLAYER page create … flag=线路K+` |
| 滚动后点击（历史 P0 问题） | PASS（本页滚动后仍可切线路/切序/进播放） | 操作记录见 §4 |
| 折叠屏内外屏布局 | NOT TESTED（本轮只测外屏竖屏 1856×2160） | — |
| 源隔离 / vodId-lineId-episodeId 关联 | PASS（面板只吃当前 `hit` 的 `siteKey+vendId`，不跨源取数） | 代码 + 单测「键按源隔离」 |

## 1. 技术路线

- 页面仍是 **Flutter + Dart**，未引入任何 MarcoMovie Java 代码，未嵌入其原生页面。
- MM 的 `MobileDetailScreen.java` 只作为**行为依据**（正序/倒序 `:1266-1275`、50 集分组 `:1492`、全部剧集 `:1299`、当前集 `:1478`、记忆 `:1134`）。
- 视觉全部走 MAZHA 既有 M3 Expressive 令牌：`AppTextStyle`、`SurfaceLevel.block`、`AppRadius`、`GlyphIcon(AppGlyphs.*)`、`Haptics`。

## 2. 改动文件

| 文件 | 说明 |
|---|---|
| `lib/ui/detail/episode_selection.dart`（新增，约 700 行） | 选集区唯一实现：分页数学、正倒序、全部剧集弹层、记忆存储、换线对应 |
| `lib/ui/detail/unified_detail_view.dart`（改动） | 线路与选集整块换成 `EpisodeSection`；删除旧 `_SourcePanel/_LineChip/_EpisodeChip`（−230 行）；简介改为可展开 `_ExpandableText` |
| `test/episode_selection_test.dart`（新增，20 条） | 分页/切片/换线/记忆/标签/面板交互 |
| `test/pan_provider_test.dart`（改动 3 行） | 线路名静态护栏同时检查 `episode_selection.dart`（组件已搬过去） |

## 3. 模型与隔离

- 身份键：`EpisodeSelection.keyOf(episode) = "集名|地址"` —— 集名用于**跨线路对应**，地址用于**精确命中**。
- 记忆键：`siteKey|vodId`，只存集身份，不存播放地址/凭据；不同源同影片互不影响。
- 换线对应顺序：同键（同源地址）→ 同名集 → 第 0 集（不越界、不抛异常）。
- 起播仍调用既有 `playSourceEpisode(...)`，解析/网盘授权链路一行未改。

## 4. 真机记录（SM-W9025 / Android 15，外屏竖屏）

APK **2082**，`versionCode=2082`，`lastUpdateTime=2026-11-25 17:10:46`。

| # | 界面读取 | 单次操作 | 重读结果 |
|---|---|---|---|
| 1 | 首页「橘猫｜多线」 | 点「两京十五日」 | 详情页渲染：海报/标题/2026·内地·剧情·TMDB 8.1 |
| 2 | 详情页顶部 | 上滑一次 | 出现「线路与选集」：5 条线路 + 共 12 集 + 正序 + 全部剧集 |
| 3 | 选集区 | 点「正序」芯片 | 变「↑ 倒序」，格子 第12集→第01集 |
| 4 | 选集区 | 点「全部剧集」 | 弹层「全部剧集 · 线路K+ · 12 集」，顺序同当前排序 |
| 5 | 弹层 | 点「第12集」 | 关闭弹层 → 进播放器；日志 `ROUTECTX stage=UNIFIED … flag=线路K+`、`PLAYER page create … flag=线路K+`；页头「第12集 · 线路K+」；播放失败文案为源站视频流（`Video player had error ij: Source error`） |
| 6 | 播放器 | 点左上返回 | 回到详情，**仍是倒序、第12集高亮、线路K+ 选中** |
| 7 | 选集区 | 点「线路P1」 | 线路切换，**第12集仍高亮**（按集名对应），共 12 集 |
| 8 | 详情页（2082） | 点「展开全部」 | 按钮变「收起」（简介仅 2 行，无视觉折行差异） |

全程未出现「滚动后点不动」；未触发 `APP WINDOW GUARD recreate`（本页无站点原生弹窗）。

## 5. 自动化测试

- 新增 `test/episode_selection_test.dart` **20 条全过**：页数/边界/标签、正倒序切片、换线三种对应、记忆存储（内存 + `SharedPreferences` mock）、集标签规则、面板四例（点集身份、倒序首格、50 集分组翻页、换线保集）。
- 受影响旧测试：`test/detail_scroll_tap_test.dart` 6 条、`test/pan_provider_test.dart` 30 条，均 PASS。
- 全量：**905 passed / 16 failed**，16 条与 `docs/MAZHA_TEST_BASELINE.md` 的 B1–B16 **完全同源**（`app_smoke`、`l10n_coverage`、`player_tracks`、`source_health*`、`vertical_dock_geometry`），本批未新增失败、未修改任何既有断言。
- `flutter analyze lib --no-pub`：**248 issues / 0 error**（基线 243 → +5 条均为 info 级：本批新增文件的可选风格项）。

## 6. 明确未做 / 阻塞

- 50 集分组的**真机**验证：现有可用源最长 12 集，无 50+ 集样本 → NOT TESTED（逻辑单测已覆盖 120 集三页）。
- 跨进程「记住上次选集」：真机只验证了同一次会话内的保持；冷启动回落未验证 → PARTIAL。
- 折叠屏内屏/横屏：本轮只测外屏竖屏 → NOT TESTED。
- 起播本身：源站视频流失败（`Source error`），与 B1 无关，属既有 E1/B-04 阻塞。
- 未改播放器 HUD、未做 B2/B3、未迁移「我的」/订阅/设置、未改网盘授权、未改 `AppWindowGuard`。
