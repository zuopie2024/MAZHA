# SOURCE-P6-F 第 5 项：播放页与底部选集抽屉

基线：`main @ 11234bc`（第一批文档提交），代码提交 `0069bea` 在历史中，工作区 clean。
唯一详情页仍是 `lib/ui/detail/unified_detail_view.dart` 的 `UnifiedDetailView`，本批未新建任何详情页/路由。

## 1. 修改文件与实现说明

| 文件 | 改动 |
| --- | --- |
| `lib/ui/player/panels/player_episodes_sheet.dart`（新） | 播放页**唯一**选集入口：底部抽屉 `showPlayerEpisodesSheet(...)`。`DraggableScrollableSheet`（initial 0.52 / min 0.26 / max 0.92，可上下拖动展开收起）+ 顶部线路胶囊 + 集数网格；当前集按 `episode.url` 高亮（找不到就不高亮）；点某集 `onSelect(group.flag, episode)` 真实切集 |
| `lib/ui/player/player_episode_logic.dart`（新） | 纯逻辑：`groupOfFlag` / `indexOfEpisode`（缺失返回 **-1**，不外推 0）/ `episodeById` / `episodeAfterLineSwitch`（新线路有同 id 则续播同一集，否则回落新线路第一集；线路不存在返回 null） |
| `lib/ui/player/player_palette.dart`（新） | `playerPosterPaletteProvider`：从当前作品海报 `vodPic` 取色，复用 `HeroPaletteStore`（缓存 + in-flight 去重），失败返回 null |
| `lib/ui/player/player_view.dart` | 删除旧的 60% 高 `GridView` 弹层版选集；`_openEpisodeSheet` 改为调用底部抽屉；watch 海报取色并传 `tint` 给舞台 |
| `lib/ui/player/widgets/player_stage.dart` | `_openLibrary()` 由「左侧滑入面板 `PlayerLibraryPanel`」改为同一张底部抽屉（横竖屏共用这一处）；新增 `tint` 字段并下传 |
| `lib/ui/player/layouts/player_portrait_layout.dart` | 信息区删掉 `_PortraitEntryRow`（「选集 · 线路 · N」入口）与其类；底栏新增唯一「选集 N」按钮；新增 `tint` 参与信息区底色 `Color.alphaBlend(tint 10%, pageSurface)`，视频区保持中性黑 |
| `lib/ui/player/widgets/player_media_info.dart` | 删掉预览选集网格、「查看全部集数」及其参数（`groups/flag/currentEpisodeId/onSelectEpisode/onOpenAllEpisodes`），只留简介＋演员/平台/类型/详细信息/猜你喜欢紧凑卡片 |

选集入口从 3 处（顶栏/信息区入口行/媒体信息预览）收敛为 **1 处**（底栏「选集 N」→ 底部抽屉），横屏底栏同一入口打开同一张抽屉。

## 2. 线路 ↔ 选集联动

- 抽屉内切线路只改「看哪条线路」，列的是**新线路自己的 `episodes`**；不把旧线路下标带过来。
- 点某集时传入的是新线路自己的 `Episode` 对象，页面 `_switchTo(flag, episode)` 同时改写 `_flag/_episodeId/_episodeUrl`，`playerProvider((siteKey,flag,id))` key 变化 → **真实重新取地址**，不是只改高亮。
- `episodeAfterLineSwitch` 明确禁止「旧索引当新索引」：id 不在新线路时回落第一集，线路为空返回 null（不播旧地址）。

## 3. 自动化测试

`test/player_episode_logic_test.dart`（8 例）：

| 用例 | 断言 |
| --- | --- |
| 按 flag 找线路 | 命中 2 集；未知 flag → null |
| 下标按 url | `a3`→2；跨线路 `b1`→ **-1**；null 组→-1 |
| 按 id 取集 | 命中；缺失→null |
| 同 id 续播 | 保留同一 id，不依赖位置 |
| 新线路没有该集 | 回落新线路第一集，且不等于旧集 |
| 顺序完全相反 | `x1` 在甲线路下标 2、乙线路 0，仍按 id 命中 |
| 目标线路不存在/为空 | 返回 null（禁止播旧地址） |

```
flutter test test\player_episode_logic_test.dart test\detail_section_order_test.dart --no-pub
→ +15 All tests passed!
flutter analyze lib --no-pub
→ 220 issues / 0 error
```

## 4. 真机验收（SM-W9025）

| # | 项 | 结果 | 说明 |
| --- | --- | --- | --- |
| 1 | 详情 → 播放上下文 | NOT_TESTED | 本机该片详情页的线路/选集胶囊点击后未进入播放页（本轮时间用尽前未定位到可复现入口），未做假通过 |
| 2 | 默认竖屏 | PARTIAL | 代码路径未改（`PlayerView.initState` 仍强制 portraitUp），本批未改动该逻辑，未新增真机证据 |
| 3 | 主动全屏 → 横屏 | NOT_TESTED | 未进入播放页 |
| 4 | 退出全屏 → 竖屏 | NOT_TESTED | 同上 |
| 5 | 抽屉展开/收起/滑动 | NOT_TESTED | 同上（组件为 `DraggableScrollableSheet`，三档尺寸已配置） |
| 6 | 当前集高亮一致 | PASS（单测） / 真机 NOT_TESTED | 高亮键为 `episode.url`，缺失不高亮 |
| 7 | 切线路后集数刷新 | PASS（单测）/ 真机 NOT_TESTED | 抽屉内 `_flag` 改后直接读新 `EpisodeGroup.episodes` |
| 8 | 切线路 + 点新集真实更新地址 | NOT_TESTED | 需要真机播放链路 |
| 9 | 集数数量/顺序不一致不错位 | PASS（单测） | 8 例覆盖（含顺序完全相反的线路） |
| 10 | 音轨/画质/字幕/倍速无回归 | NOT_TESTED | 未进入播放页；未改动相关代码路径（`player_option_sheets.dart`、`player_tracks.dart` 零改动） |
| 11 | 无重复选集入口 | PASS（代码）| 三处收敛为一处；`flutter analyze` 清理后无残留 `_PortraitEntryRow` |
| 12 | 动态色随作品 | PARTIAL | 取色链路已接（海报 → `HeroPaletteStore` → 信息区底色 10% 混色），真机未进入播放页，未截图 |

**阻断说明（如实）**：本轮设备上从该片详情页点线路/选集胶囊未触发跳转（`topResumedActivity` 仍是 `MainActivity`、日志无 `PLAYER page create`），在剩余时间内未能找到可复现的播放入口，因此所有依赖「真正播起来」的项一律标 NOT_TESTED，不用静态截图冒充。

## 5. 构建与装机

| 项 | 值 |
| --- | --- |
| APK | `app-arm64-v8a-release.apk` |
| 大小 | `17,360,499 B` |
| SHA256 | `4495AFA4FE5FBF2B39ACB059FFE779F73591EDDADBD917E468D4CD1CD2F19365` |
| versionName | 0.1.0 |
| 装机时间 | `2026-11-13 16:00:40` |
| analyze | 220 issues / 0 error |

## 6. 影响面

未改动 `android/`、`pubspec.yaml`、`spider/`；未更换播放器引擎（仍是 `video_player` + `PlayerFacade`）；未改 TMDB 客户端、聚合搜索、健康管理；未新建详情页。
