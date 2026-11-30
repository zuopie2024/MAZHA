# P2E：全局 Expressive 交互统一、消息胶囊、详情与发现页视觉融合

## 一、基线与产物

| 项 | 值 |
| --- | --- |
| 基线（P2D） | `c13455b`（代码）+ `b884901`（证据），APK 2167 |
| 本轮代码改动 | 见文末提交 |
| Release APK | **2171**，`versionCode=2171`，`lastUpdateTime=2026-11-30 14:59:42` |
| APK 大小 / SHA256 | `37,795,686 B` / `CD406F90FD829444546CC5C2396A91F08589328FEBDF6D233C9E1D24647F56DD` |
| 安装结果 | `adb install -r` Success；真机 SM-W9025（内屏 1856×2160 / 420dpi） |
| analyze | `dart analyze lib` **0 error**（291 条 warning/info） |
| 测试 | `flutter test --no-pub` **1097 passed / 18 failed**；失败 18 条与基线（1086/18）同源，新增 11 条全过 |

## 二、新增可复用组件

### 1. `lib/ui/feedback/message_capsule.dart`（顶部悬浮消息胶囊）

- `AppFeedback.show(context, {message, icon, actionLabel, onAction, duration})`，另有 `success/info/error` 便捷入口。
- 深色胶囊 `Color(0xF21C1B20)`、`BorderRadius.circular(999)`、最大宽度 520，内容为「图标 18 + 文本 13.5 + 可选操作按钮（48×40 触控）」。
- 从安全区顶部滑入（`SlideTransition(Offset(0,-0.45))` + `FadeTransition`，进 260 ms / 出 200 ms），**不占据页面布局**。
- 队列串行：同一时刻只有一条；新消息替换当前条，不叠成摞。
- `duplicateWindow = 1200 ms`：相同文案在窗口内被丢弃，避免连续刷屏。
- 页面销毁/切换时组件随 Overlay 一起移除，`dismiss()` 支持手动关闭。

### 2. `lib/ui/widgets/connected_button_group.dart`（相连按钮组）

- `ConnectedButtonGroup(actions: List<ConnectedAction>, height: 48, showLabels: false)`。
- 外侧段 `Radius.circular(height/2)` 半圆端头，内侧段 `Radius.circular(12)` 小圆角，段间 2 dp 缝隙紧密相连。
- `flex` 控制不等宽（主操作 2 份，其余各 1 份）；`selected` 用 `primary@0.16` 底 + primary 图标；`enabled=false` 降透明度且不响应；`Semantics(button/selected/enabled)`。

### 3. `lib/ui/widgets/glass_panel.dart`（毛玻璃与海报渐变）

- `GlassSurface`：`ClipRRect` + `BackdropFilter`（默认 blur 16）+ 半透明 tint + 1 px 边，是真模糊不是纯色。
- `PosterFade`：四段 `LinearGradient`（透明 → 18% 混色 55% → 10% 混色 92% → surface），用于海报与内容的连续过渡。

## 三、详情页

- **主操作组**（`unified_detail_view.dart`）：`ConnectedButtonGroup(showLabels: true)` 四段 ——
  1. 可播放时「立即播放」/ 无可播目标时「搜索片源」（flex 2，权重最高）；
  2. 换源（`hits.length > 1` 才点亮）；
  3. 追剧铃铛（`_canFollow` 为假时禁用，电影不显示可点状态）；
  4. 收藏星标（`favoritesProvider` 真实状态）。
- **搜索片源真实链路**：`_searchSources()` → `aggregateSearchProvider(keyword)`（`lib/providers/catvod_providers.dart:605`），关键字取 TMDB 标题或站源标题；搜索中显示加载对话框，命中后 push 带 hits 的新 `UnifiedDetailView`，未命中弹错误胶囊并带「重试」操作。**没有恢复旧的装饰性等宽大按钮**。
- **订阅段说明**：MAZHA 没有「按作品订阅」的业务（只有配置级订阅源），因此第二段使用真实的「换源」，不伪造订阅状态（详见第七节）。
- **演员头像**：`_CastAvatar` 由圆形改为 76×48 横向椭圆（`BorderRadius.circular(h/2)`），`Alignment.topCenter` 保证面部居中；无图用同尺寸圆角占位，姓名/角色规则不变。
- **简介**：`_ClampedText(maxLines: 4)` 取代 `_ExpandableText`，删除「展开全部」按钮与展开状态，超长自然省略号，不留空白。
- **海报融合**：`DetailHero` 底部覆盖渐变由 4 段改 5 段（alpha 0 / 0.28 / 0.68 / 0.92 / 1.0，stops 0/0.30/0.62/0.86/1.0），取消原先偏硬的过渡带。
- **播出日历**：季切换改为 `ConnectedButtonGroup`（第 1/2/3 季，选中态填充），内容保持 P2D 的平铺行（84×47 剧照 + `S/E · 集名` + 日期 · 时长），分组「即将播出 / 已播出 / 暂无日期」，无卡中卡。
- **全部集数抽屉**：季切换同样改相连组；集数行沿用「站源集为真、TMDB 只补图与时长」，站源没有的集显示「站源无此集」灰显且不可点。

## 四、发现页

- `immersive_hero.dart` 新增 `_HeroGlassBand`：`ShaderMask(dstIn)` + `BackdropFilter(blur 14)` + `tint@0.26`，纵向权重 `[0, 0.55, 1.0]` 渐显，让 Hero 底部与内容之间出现真实的背景模糊层，而不是叠一层纯色。
- Hero 内容区文字仍保持 `onSurface` 高对比；滚动时模糊带随笔移动，无矩形边界、无闪烁（真机滚动 3 次未见撕裂）。

## 五、观看记录

- **删除重复入口**：`mine_view.dart` 不再渲染 `HistoryEntry`，观看记录只保留底部 Dock「记录」入口。
- **重复堆叠根因**：`WatchRecord` 按「每次播放」落库，键含 `episodeUrl`，所以同一部剧的多集、以及站源不同线路给出的不同 `vodId`，都会各自成行 —— 这是**存储粒度**而非写入 bug。修法是在展示层按「来源 + 作品名」折叠（`collapseHistoryByWork`），底层数据一字未改、不清空、不迁移。
- **切换跳动**：分区容器改为 `IndexedStack(index: _tab, sizing: StackFit.expand, children: [historyBody, WatchlistPane])`，根布局固定、不重建、切换不重挂列表；顶部 `ShellAppBar` + 分区胶囊高度恒定，内容滚动独立。
- 真机：观看记录 **40 → 8**（去重后作品数），追剧 **3**，两者计数互不影响；连续切换 10 次后仍停在同一布局。

## 六、动效与真机取证

证据目录 `docs/evidence/yxi_p2e/`：

| 文件 | 内容 |
| --- | --- |
| `p2e_1_detail_four_segment_group.png` | 四段相连组（搜索片源 flex 2 + 换源 + 追剧 + 收藏） |
| `p2e_2_message_capsule_follow.png` | 追剧成功后顶部深色胶囊（图标 + 文案，无操作） |
| `p2e_3_detail_hero_rest_no_expand.png` | 海报静止态 + 简介无「展开全部」 |
| `p2e_4_cast_ellipse_avatars.png` | 演员 76×48 椭圆头像横排 |
| `p2e_5_air_calendar_flat_season_group.png` | 播出日历：季相连组 + 平铺行（真实剧照/日期/时长） |
| `p2e_6_discover_glass_hero.png` | 发现页 Hero 毛玻璃覆盖 |
| `p2e_7_discover_scrolled_blend.png` | 发现页滚动后海报与内容融合 |
| `p2e_8_history_default_dedup_8.png` | 观看记录默认分区、去重后 8 条 |
| `p2e_9_history_following_tab_3.png` | 追剧分区 3 条，顶部骨架不动 |
| `p2e_10_history_after_10_switches.png` | 连续切换 10 次后的稳定布局 |
| `p2e_11_detail_scrolled_hero_edge.png` | 详情续滚到 Hero 交界处的状态（见限制） |

动效说明：胶囊进出用 260/200 ms 位移动画，静态截图无法证伪，因此以「进入后 700 ms 抓图 + 3 s 后同位置空白」两点取样；四段组按压态、日历季切换均为即时动画，已用前后两帧确认状态变化。

## 七、边界与限制

- **订阅段未伪造**：MAZHA 无按作品订阅能力，第二段用了真实「换源」，未把追剧状态冒充订阅。
- **Hero 续滚边界**：详情页滚过 Hero 后，海报底边随内容上移，交界处仍能看到一条较淡的分界（`p2e_11`），首屏静止态与发现页是连续的。标 **PARTIAL**。
- **未覆盖**：外屏竖屏、半展开、横屏（设备全程展开，未用改分辨率伪造）；带操作按钮的消息胶囊在真机未构造出失败场景（单测已覆盖 `onAction` 回调）；集数抽屉的「大量集数滚动」样本最多 8 行。
- **保护范围**：`lib/ui/player/**`、播放内核与 URL 恢复、订阅源与 active subscription、加载合并规则、`CloudDriveStore`、TMDB base 架构、`WatchlistStore` 协议、收藏结构、观看历史结构、评分徽标逻辑 —— 全部未改；历史只改展示层。

## 八、结论

| 项 | 结论 |
| --- | --- |
| 顶部消息胶囊（显示/退出/队列/去重） | PASS（真机 + 单测） |
| 消息胶囊带操作按钮 | PARTIAL（单测覆盖，真机未构造失败场景） |
| 四段 Connected Group | PASS |
| 搜索片源真实业务 | PASS（聚合搜索 → 新详情） |
| 演员椭圆头像 | PASS |
| 简介取消展开 | PASS |
| 播出日历平铺 + 季相连组 | PASS |
| 全部集数/站源层级 | PASS（沿用 P2D 数据规则） |
| 详情海报静止融合 | PASS |
| 详情海报续滚交界 | PARTIAL |
| 发现页毛玻璃 / 滚动融合 | PASS |
| 观看记录去重（40 → 8） | PASS（展示层折叠，底层不改） |
| 分区切换稳定 | PASS |
| 外屏 / 半展开 / 横屏 | NOT TESTED |
