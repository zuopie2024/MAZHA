# P2H — 详情页动态主色纠偏、操作区紧凑重构与多平台评分调研

基线：`6ff162803daaba0be9ae4f42b20e2d265f26405d`（P2G，APK 2177）
本阶段 APK：**2180**（`flutter build apk --release --no-pub --build-number 2180`）

## 1. 动态主色系统（重做）

P2G 的问题：取色源只认 `tmdb.posterUrl`，站源命中没有 TMDB 时永远拿不到作品色；异步返回也没有和作品身份绑定；整页只有胶囊变了色。

本轮改动：

| 项 | 实现 |
| --- | --- |
| 取色源 | `poster = tmdb?.posterUrl` 非空，否则 `_primary.vod.vodPic`（站源海报）；`backdrop` 优先参与渲染 |
| 三色 | `DetailAccent.color`（主）+ 新增 `secondary`（`saturation*0.86`, `lightness+0.14`）+ 新增 `shadow`（`saturation*0.95`, `lightness*0.58`，下限 0.05），同一次取色派生，不重复解码 |
| 首帧一致 | 先查 `PosterPalette.cached(source)` 同步 `setState`，命中即首帧就是作品色，避免「先中性再跳色」 |
| 身份绑定 | key = `source|poster|brightness|primary.hashCode`；异步返回时 key 变化直接丢弃，不污染新作品 |
| 只算一次 | 同一 key 命中缓存不再请求；滚动与重建不触发重新取色 |
| 平滑过渡 | 主题色经 `TweenAnimationBuilder<Color?>` 过渡，胶囊沿用 P2G 的 420ms 色值过渡 |
| 整页驱动 | `DetailTintBackground` 三段渐变改为 `color@0.34/0.24` → `secondary@0.18/0.13` → `shadow@0.10/0.06`（stops `0.0/0.42/1.0`） |
| 失败回退 | 取色失败走 `DetailAccent.fromSeed(primary)` 中性色 |
| 保护 | TMDB API Base / 图片 Base 分离、`TmdbPicture` 缓存与重试未改 |

真机验证（SM-W9025 内屏 1856×2160 / 420dpi，深色模式）：

- 《多喜一家人》→ 整页深棕（`p2h_1`）
- 《沙丘3》→ 整页暖橙（`p2h_2`）
- 《泥面人》→ 整页浅粉红（`p2h_3`）

三张海报的底色、按钮、胶囊、页面氛围色均随之变化，**不是同一套固定渐变**。

## 2. 海报 / 毛玻璃 / 正文的连续性

- 保留 P2G 的 `Positioned(top: -parallax, bottom: 0)`（图片高度 = height + parallax），任何滚动进度都不露海报底边。
- 毛玻璃带高度 `(height * 0.47).clamp(120.0, 280.0)`，`bottom: -1`，ShaderMask + BackdropFilter 覆盖渐变五段（alpha 0 / 0.28 / 0.68 / 0.92 / 1.0）。
- `p2h_7` 为滚动中段：海报延伸到顶部、Logo 上移、与正文之间是连续渐变，没有硬线和灰卡片。

结论：PASS（顶部 + 中段两帧；"即将退出 / 纯正文 / 回滚"未单独留帧，见 §8）。

## 3. 演员头像恢复

- 删除 `_RotatedOvalClipper`（整类）与 45° 旋转调用。
- 恢复 P2F 形态：`SizedBox(52×68)` + `ClipRRect(BorderRadius.circular(34))`，图片 `BoxFit.cover` 不变形、不旋转、人脸正向。
- 真机：`p2h_1` / `p2h_2` / `p2h_3` 底部头像均为纵向椭圆，无倾斜。

## 4. 站源 / 季 / 查看集数 → 右侧紧凑相连组

- `ConnectedButtonGroup` 新增 `compact`（`Row(mainAxisSize: MainAxisSize.min)`，每段按内容宽度，不 `Expanded`）。
- 详情页：`Align(centerRight, ConnectedButtonGroup(height: 36, compact: true, actions: [站源, if (seasonCount>1) 季, 查看集数]))`，高度明显小于主操作组（48），不占整行。
- 无季时该段完全不渲染（不留空位）：`p2h_1`（1 季）只有「站源 + 查看集数」两段。
- 「全部集数」统一改名「查看集数」，且是唯一集数入口。

## 5. 删除重复功能区

- `pageChildrenBody` 删除 `sourceAndEpisodes`、`episodeHeader`（选集标题 + 集数 + 站源按钮）、`lineChips`（线路芯片）、`episodeStrip`（横向选集条）。
- 底层能力保留：`showEpisodePicker`（查看集数）、`_openSourcePicker`（站源）、季切换、真实播放逻辑都还在，只是入口收敛到右侧紧凑组。
- 详情页结构：Hero → 元信息 → 主操作组 → 右侧紧凑组 → 评分 → 简介 → 演员 → 制作公司 → 剧照 → 预告片 → 详细信息 → 猜你喜欢。

## 6. 多平台评分系统

### 6.1 上游（Yingxia）链路复核

- `App/RatingBadges.swift`：`RatingValue` 按 豆瓣 → IMDb → Trakt → RT(tomato/popcorn) → TMDB → MC → LB 排序，卡片上 `compact` 只留 豆瓣 → IMDb/TMDB → Trakt。
- `Sources/TVCore/DoubanRating.swift`：Wikidata → 豆瓣 subject 映射 + 片名/年份回退，`fewestRatings = 10`，2 天缓存。
- `Sources/TVCore/ExternalRatings.swift`：Trakt / IMDb（out of 10）、letterboxd（out of 5）、metascore（0–100）、RT 双指数 + 60% fresh/upright 判定。
- `Services/tmdb-match`：Cloudflare Worker + D1，服务端聚合外部评分，客户端只查自己的 Worker。

### 6.2 逐平台结论（不允许用邻近平替）

| 平台 | 真实数据源 | 结论 | 说明 |
| --- | --- | --- | --- |
| TMDB | 现有 `vote_average` / `vote_count` | **PASS（沿用）** | 详情页 `RatingBadgeRow` 显示 `TMDB 8.5`，不换算 |
| 豆瓣 | 无官方开放 API，上游靠 Worker 抓条目 + Wikidata 映射 | **BLOCKED** | MAZHA 无可部署服务端与凭据，客户端直抓违反抓取边界且不稳定；未实现即不显示 |
| IMDb | 无公开 API，上游经 Trakt 的 `/search/tmdb/{id}` + `/ratings` | **BLOCKED** | 需 Trakt client id 与服务端中转；且不能把 Trakt 自身分标成 IMDb |
| Rotten Tomatoes | 无公开 API（上游 Worker 内部抓取） | **BLOCKED** | 影评人/观众双指数需独立来源，现无 |
| Metacritic | 无公开 API | **BLOCKED** | 0–100 分制需原始数据，现无 |
| 优酷 | 无公开作品评分 API | **BLOCKED** | 站内只有热度/播放量，按要求不得冒充评分 |
| 爱奇艺 | 同上 | **BLOCKED** | 同上 |
| 腾讯视频 | 同上 | **BLOCKED** | 同上 |

### 6.3 评分 Logo

`assets/` 目前只有 `fonts/`，**没有任何平台 Logo 素材**，也没有可核验的授权文件。按任务要求「不得用文字或自制图形冒充 Logo」，本阶段不新增 Logo 资源，评分徽标维持 P2G 的文字短名 + 品牌色的可识别样式，并在报告中把 Logo 项标 **BLOCKED（缺授权素材）**。

### 6.4 未做（明确记录）

优先级/开关/卡片数量设置、服务端聚合、缓存与刷新语义，全部依赖 §6.2 的真实数据源；在没有数据源时实现「设置界面 + 空徽标」等于制造占位评分，因此不做。

## 7. 我的 → 外观 → 配色风格

`lib/ui/theme/theme_center_view.dart` 的 `CapsuleSegmented<ThemeMode>` → `ConnectedButtonGroup(height: 44, showLabels: true, actions: [浅色, 深色, 自动])`：

- 保留 `ThemeMode.light/dark/system` 枚举、既有存储键与默认值、`setThemeMode` 逻辑。
- 真机：浅色（`p2h_4`）→ 点「深色」→ `am force-stop` + 重启 → 仍是深色且「深色」段选中（`p2h_5`），持久化 PASS。
- 文案沿用既有 l10n 键 `modeAuto`（中文显示「自动」），未新造第二套枚举；「跟随系统=自动」标 **PARTIAL**（措辞差异）。

## 8. 验证与结论

| 项 | 结论 |
| --- | --- |
| 详情页动态主色（三张海报） | PASS |
| 海报/毛玻璃/正文连续（顶部 + 中段） | PARTIAL（缺「即将退出 / 纯正文 / 回滚」独立帧） |
| 恢复 P2F 头像 | PASS |
| 右侧紧凑站源/季/查看集数 | PASS |
| 删除重复选集/资料季 | PASS（`pageChildrenBody` 已无这些块） |
| 分类色驱动整页氛围 | PASS |
| 多平台评分数据源 | BLOCKED（逐平台见 §6.2） |
| 评分 Logo | BLOCKED（无授权素材） |
| 评分来源设置 | NOT DONE（依赖数据源） |
| 外观三模式相连组 | PASS（文案「自动」= PARTIAL） |
| 外观重启持久化 | PASS |
| 外屏 / 半展开 / 横屏 | NOT TESTED |

自动检查：

- `flutter test --no-pub` **1097 passed / 18 failed**（基线同为 1097/18，失败集同源）
- `flutter analyze lib --no-pub` **0 error / 294 issues**（基线 289；+5 为删除重复块后残留的 unused_local_variable，无新增 error）
- 按新 IA 重写了两套测试（不掩盖）：`test/detail_scroll_tap_test.dart` 6 条改为「点『查看集数』打开抽屉」，`test/detail_view_l10n_test.dart` 的 `detail-episode-count` 断言改为英文「查看集数」文案
