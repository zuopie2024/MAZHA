# YXI-P2 阶段二：追剧关注与 TMDB 官方播出日历

基线：`7080cc4`（P2 阶段一，评分徽标 + 全局差距矩阵）
本轮只做「追剧关注 + TMDB 官方播出信息 + 两个入口」，不改播放器、订阅源、网盘、收藏/历史/设置与评分徽标行为。

## 一、数据模型

新增 `lib/metadata/tmdb_models.dart` 的 `TmdbEpisodeAir`（`@immutable`）：

| 字段 | 来源（TMDB 原始键） | 说明 |
| --- | --- | --- |
| `season` | `season_number` | 季号，缺失为 0 |
| `episode` | `episode_number` | 集号，缺失为 0 |
| `name` | `name` | 集名 |
| `airDate` | `air_date` | 官方播出日期 `yyyy-MM-dd`，缺失为空串 |
| `stillUrl` | `still_path` | 该集缩略图（走现有 `tmdbImage(..., TmdbImageKind.still)`） |
| `overview` | `overview` | 集简介 |

派生：`code`（`S1E9`，季或集缺失返回空串）、`airDay`（严格 `^\d{4}-\d{2}-\d{2}$` + 日历合法性校验，非法返回 `null`）、`hasAirDate`、`isUpcoming(now)`（UTC 日期比较，不做本地时区推测）。

`TmdbInfo` 增 `nextEpisode` / `lastEpisode`（`TmdbEpisodeAir?`），在 `lib/metadata/tmdb_client.dart` 的 `_parseDetail` 里由 `_episodeAir(raw['next_episode_to_air'])` / `_episodeAir(raw['last_episode_to_air'])` 解析；`_episodeAir` 对非 Map、全空对象一律返回 `null`——**没有数据就是没有数据，不补默认日期**。

## 二、持久化

新增 `lib/data/watchlist.dart`：

* `class FollowedShow`：`tmdbId`（唯一键）、`title`、`posterUrl`、`followedAt`、`airCheckedAt`、`nextAirDate`、`nextSeason`、`nextEpisode`、`nextName`；`toJson` / `fromJson` 双向，缺 ID 或缺标题的记录直接丢弃。
* `WatchlistStore extends Notifier<List<FollowedShow>>`，键 **`watchlist.v1`**（与站源收藏 `favorites.v1` 完全分离，互不读取、互不覆盖）；`load()`、`toggle()`、`remove()`、`applyAir()`、`_dedupe()`（同一 `tmdbId` 只保留关注时间最早的一条）。
* `applyAir(episode)`：把一次**真实** TMDB 查询结果写回；`episode == null` 时清空日期，避免留下过期播出信息。
* `sortedFollowedShows()`：有官方日期的按日期升序在前，同日再按标题；无日期按关注时间倒序在后。

## 三、两个入口

1. **详情页 05 段横条**（`lib/ui/detail/detail_air_bar.dart`）：有官方下一集时显示 `S1E9 · 2026-11-30` + 集名 + 缩略图；无下一集但已查询写「暂无官方播出安排」；查询失败写「播出信息暂时取不到」；加载中写「正在查询官方播出信息」。右侧「追剧 / 已追剧」胶囊。
   入口条件 `_canFollow(tmdb)`：`kind == tv && id > 0` —— **电影不渲染该横条**。横条插在 `ratingRow` 之后、`statusNotes` 之前，不打乱 14 段既有顺序。
2. **追剧列表**（`lib/ui/watchlist/watchlist_view.dart`，入口 `lib/ui/watchlist/watchlist_entry.dart` → 我的 → 追剧）：海报 52×78 + 标题 + `S1E9 · 日期`（或「暂无官方播出安排」）+ 集名 + 取消追剧按钮；下拉或右上角刷新会**逐条**真实请求 TMDB `/tv/{id}` 并回写；全部失败时顶部出现「播出信息没能全部更新」；空列表给空态。

## 四、元信息胶囊归位

`_MetaCapsules` 回到 Hero Logo 正下方（`pageChildren` 中 Hero 之后第一个元素），居中、`Wrap` 全量显示、不裁剪；搜索片源行紧随其后。

## 五、通知边界

本轮**没有**引入后台服务、定时轮询或推送：只在用户打开详情页 / 追剧页并主动刷新时请求 TMDB；不宣称自动新集提醒。系统通知留后续阶段。

## 六、缺陷与修法（本轮真机发现）

| 现象 | 根因 | 修法 |
| --- | --- | --- |
| 追剧页左上角出现灰色方块、返回箭头缺失 | 该页用了 `package:flutter/material.dart` 的 `Scaffold/AppBar`，与全局 `material_ui` 主题混用 | 三个新文件统一改 `package:material_ui/material_ui.dart`（2161 起正常） |
| 点刷新立刻显示「播出信息没能全部更新」 | 冷启动时 `tmdbCredentialsProvider` 还没落地，`ref.read(tmdbClientProvider)` 拿到未配置客户端 → `info()` 不发请求直接返回 null | 刷新前 `await ref.read(tmdbCredentialsProvider.future)`，并对未配置单独给「TMDB 未配置」提示（2162 起正常） |

## 七、测试

`test/watchlist_test.dart`（新增，13 条全过）：

* `TmdbEpisodeAir`：合法日期解析、非法/缺失日期返回 null、季集缺失不拼 `S/E`、`isUpcoming` 边界；
* `FollowedShow`：JSON 往返、缺 ID/标题丢弃、`withAir(null)` 清空；
* `sortedFollowedShows`：有日期升序在前、无日期按关注时间在后；
* `WatchlistStore`：关注/取消、同 ID 去重、冷启动 `load()` 恢复、`applyAir` 写入与清空、未关注时忽略、非法入参不写入。

## 八、真机证据（W25，SM-W9025 内屏 1856×2160 / 420dpi，Android 15）

| 截图 | 说明 |
| --- | --- |
| `docs/evidence/yxi_p2b/p2b_1_detail_air_bar_2161.png` | 详情页 05 段：`S1E9 · 2026-11-30`、`第 9 集`、缩略图、「追剧」；上方是回到 Logo 下方的元信息胶囊 |
| `docs/evidence/yxi_p2b/p2b_3_follow_toast_2161.png` | 点击追剧后的 SnackBar「已追剧，可在「追剧」里看官方播出」 |
| `docs/evidence/yxi_p2b/p2b_2_detail_followed_2161.png` | 复用后的「已追剧」态（铃铛 + 高亮胶囊） |
| `docs/evidence/yxi_p2b/p2b_7_mine_watchlist_entry_2160.png` | 我的 → 追剧入口「已关注 1 部 · 官方播出日期」 |
| `docs/evidence/yxi_p2b/p2b_4_watchlist_refresh_failed_2161.png` | 2161 刷新失败的红色提示（缺陷态，留作对照） |
| `docs/evidence/yxi_p2b/p2b_5_watchlist_refresh_ok_2162.png` | 2162 刷新成功，行保持 `S1E9 · 2026-11-30`；同轮探针记录 `/tv/329096` 200 / 1234 ms |
| `docs/evidence/yxi_p2b/p2b_6_watchlist_empty_after_unfollow_2162.png` | 取消追剧后回到空态 |

真机连续操作：详情页追剧 → 我的 → 追剧 → 刷新 → 取消追剧 → 空态；另有 `adb shell am force-stop com.m3catvod` 后冷启动，追剧列表仍显示该剧（持久化 PASS）。

脱敏响应样本：`docs/evidence/yxi_p2b/tmdb_tv_329096_air_sample.json`（只留结构与 `next_episode_to_air` / `last_episode_to_air` 相关字段，无 key/token）。

## 九、结论

| 项 | 结论 |
| --- | --- |
| 详情页关注 / 取消关注 | PASS |
| 本地持久化（`watchlist.v1`）与重启恢复 | PASS |
| 同 TMDB TV ID 去重 | PASS（单测） |
| 电影不显示追剧入口 | PASS（`_canFollow` 仅 tv；Inception 诊断页无横条） |
| 官方下一集信息（季集/日期/集名/缩略图） | PASS |
| 无下一集 / 查询失败 / 加载中三态 | PASS（代码路径 + 真机失败态截图） |
| 追剧列表排序与空态 | PASS |
| 刷新（真实 TMDB 请求） | PASS（2162，`/tv/329096` 200） |
| 通知/自动提醒 | NOT TESTED（本轮按边界不做） |
| 外屏 / 半展开 / 横屏 | NOT TESTED（设备全程展开，未用改分辨率伪造） |
