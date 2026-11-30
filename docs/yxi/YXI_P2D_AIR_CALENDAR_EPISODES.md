# YXI-P2D：播出日历、剧集封面、全部集数抽屉与观看记录整合

基线：`f819662`（P2C，APK 2166）。本阶段不推翻详情页结构，不回退 P2C 的去重成果。

## 一、观看记录 / 追剧 合并为一个页面

- `lib/ui/history/history_view.dart`：页面顶部新增两个分区胶囊（`_SectionTab`）——
  「观看记录 N」与「追剧 N」，**默认观看记录**；选中态用 `surfaceContainerHighest`
  实底 + `primary@0.45` 细边，未选中用 `surfaceContainerHigh@0.55` 弱化。
- 两个分区各自独立：观看记录沿用原 `HistoryCard` 列表（排序/筛选/删除/续播、
  「清空」只在观看记录分区出现），追剧渲染新的 `WatchlistPane`（无 Scaffold 的内容区，
  自带加载/刷新/失败/空态与计数）。
- 数据边界不变：追剧仍是 `WatchlistStore` / `watchlist.v1`，历史仍是
  `watchHistoryProvider` / `visibleWatchHistoryProvider`，两边互不写入；
  取消追剧不删历史，清空历史不动追剧。
- `lib/ui/mine/mine_view.dart`：删除上一阶段新增的独立追剧入口行（只删这一行 + import）。

## 二、播出信息 → 可展开的播出日历

- 新文件 `lib/ui/detail/detail_episode_media.dart`：
  - `DetailAirEntry`：轻量入口（图标 + 「下一集 S1E5 · 2026-12-03」+ 集名 + 右侧箭头），
    点开 `showDetailAirCalendar` 抽屉；加载中/失败/无日期各有文案，**电影不渲染**。
  - `showDetailAirCalendar`：底部抽屉，标题「播出日历 · TMDB 官方」+ 关闭按钮 +
    季切换 chips（`seasonCount > 1` 时）+ 分组列表「即将播出 / 已播出 / 暂无日期」，
    每行 = 官方剧照（或占位）+ `S1E5 · 集名` + `日期 · 时长`；即将播出用 primary 色日期。
    数据只来自 `/tv/{id}/season/{n}` 的 `episodes`；季详情拿不到时退回
    `last_episode_to_air` / `next_episode_to_air` 里真实存在的两集，并明确写
    「TMDB 只提供了下列集的官方日期」；两者都没有才显示「暂无官方播出安排」。
- 详情页改为 `hasAirData = 剧集 && (nextEpisode != null || lastEpisode != null)` 才显示入口，
  不再有「点不动的只读横条」。

## 三、选集缩略图 → 真实剧集封面

- `TmdbSeasonInfo` 增 `episodes`（默认空），`TmdbEpisodeAir` 增 `runtimeMinutes`；
  `TmdbClient.tvSeason()` 解析 `episodes[]`（`_episodeAir` 复用、缺季号用请求季号、
  按集号升序、`runtime` 取分钟）。
- `EpisodeThumb`：有 `still_path` → `TmdbPicture` + 集号角标；无图 → 主题渐变 +
  大号集号 + 电影纹理图标的**设计占位**（不是纯灰块/「未知」）；失败同样回落占位。
- 详情页横向选集条按 `stillForEpisode(seasonInfo, i + 1)` 取图，**按集号一一对应**，
  绝不把同一张图套给所有集；当前点播的集用 primary 色标题标记。
- 季数据走 `tmdbSeasonProvider((id, season))`，随 Provider 缓存；切季由 Riverpod
  自动取消旧 future，页面不再手工堆请求。

## 四、「全部集数」抽屉

- 详情页选集标题行新增唯一入口「全部集数」（与「站源」按钮同一行，不占顶部操作区）。
- `showEpisodePicker`：底部抽屉，标题「全部集数」+ 关闭、当前线路 + 「站源 N 集」、
  季切换 chips（TMDB 季数 > 1 时）、列表 = 站源真实集数；
  映射规则 **站源第 i 集 ↔ TMDB 第 i 集**（`episode_number == i`）：
  能对上就用官方封面/标题/时长，对不上标「站源无此集」且**不可点播**，绝不错配；
  点击沿用 `playSourceEpisode` 并关闭抽屉，返回详情页更新选中态。
- 站源集数始终以 active source 的真实列表为准，抽屉不会触达其他订阅源。

## 五、详细信息区重设计

- 保留去重规则：年份/片长/类型/评分不重复出现，类型区块不回归。
- 新结构：`surfaceContainerHigh@0.55` 圆角 18 的轻容器 →
  顶部「N 季数 / N 集数」小型 stat 胶囊 → 细分隔线 → 图标 + 小标签（84dp 对齐列）+
  可换行的值；作品字段与站源字段之间再一条细分隔线。
- 无有效字段时整段 `SizedBox.shrink()`；不做大卡片堆叠、不加装饰标题。

## 六、验证

- `flutter analyze lib --no-pub`：**0 error**。
- `flutter test --no-pub`：**1086 passed / 18 failed**，与基线（1081/18）同源，
  +5 为新增 `test/detail_episode_media_test.dart`（封面映射不错配、EpisodeThumb 有图/无图、
  分区默认与切换、计数独立）。
- W25 真机（内屏 1856×2160 / 420dpi）：见 `docs/evidence/yxi_p2d/`。
- 未验证：外屏 / 半展开 / 横屏；多季切换（本次样本只有 1 季，chips 未出现）；
  大量集数长列表滚动（样本站源仅 2 集，抽屉滚动实测最多 8 行）。

## 七、已知限制

- 播出日历只能呈现 TMDB 官方数据；TMDB 未给 `air_date` 的集会在「暂无日期」组里
  显示「暂无日期」，不会编造日期。
- 封面映射按集号对齐；站源集号与官方集号体系不同（例如站源把特别篇算作第 1 集）时，
  会退回占位而不是用错误的剧照。