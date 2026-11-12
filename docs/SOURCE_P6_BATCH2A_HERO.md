# P6-BATCH2-A 发现页沉浸式 Hero

本批只改发现页首屏，导航、详情、播放、个人中心、搜索均未触碰。

## 实现

### Hero 结构（`lib/ui/discover/immersive_hero.dart`）

- 单一数据源：`_index` 决定「屏幕上的这一张」和「点进去的那一部」，指针滑动、自动轮播、点击都走 `_go(index)`。之前用 `PageView.onPageChanged` 维护索引，手势闭包里会捕获上一帧的 item，实测出现「看到的是 A、点进去是 B」。
- 背景：真实 TMDB backdrop，`AnimatedSwitcher` 420ms 交叉淡入（旧图先留到新图就绪，不闪白/闪黑），加载失败用当前主色兜底。
- 高度：屏高 62%，clamp 420..720；上下各一层渐变——顶部用页面底色压到透明（消掉图片上边缘的硬线），底部四段过渡到 `colorScheme.surface`，与下面内容区自然衔接。
- 标题：TMDB Logo 优先（`ConstrainedBox(maxHeight: 84, maxWidth: 300)` + `BoxFit.contain`，保持比例），无 Logo 或加载失败回落到裸 `TextStyle` 标题（不继承主题字距，中文不会被拉成「奥 德 赛」）。
- 辅助信息：类型 / 上映日期 / `★ 评分` 一行，简介最多 3 行，轮播点（当前 18×6）。演员、平台、公司、完整剧情都不进 Hero。
- 预告片：只有拿到可用直链才显示入口；本轮数据里 TMDB 只给 YouTube key，没有直链，所以不显示任何胶囊，保持静态海报。

### 动态取色（`lib/ui/discover/hero_palette.dart`）

- `paletteFromPixels()` 纯函数：ARGB 像素按 32 级量化到桶、按饱和度加权，跳过近黑（maxC<26）与近白（minC>238），主色亮度夹在 0.30–0.56、辅色按色相距离挑选并夹在 0.42–0.68，避免亮黄海报压不住白字。
- `HeroPaletteStore`：按图片 URL 缓存结果，同一地址只下载一次；下载/解码失败返回 null，上层保留上一张配色。
- `discover_view` 用 `AnimatedContainer(600ms)` 把主色渐变铺到整页（页面背景 → 内容区），不只是 Hero 一块。

### 数据（`tmdb_models` / `tmdb_client` / `tmdb_providers`）

- `TmdbVideo`（key/site/type/name/official/language + `playable` + `watchUrl`），`TmdbInfo.videos` 与 `bestTrailer(language)`（同语言 official → 任意 official → 同语言 → 第一条）。
- 详情请求 `append_to_response` 增加 `videos`。
- `tmdbDetailProvider(kind,id)` 直接取详情；`tmdbHeroItemsProvider` 取 trending movie/tv 交替合并、过滤无 backdrop 与重复、取前 5 再补详情。

## 测试

`flutter test test\hero_palette_test.dart test\hero_idle_gate_test.dart test\history_card_test.dart test\aggregate_search_coverage_test.dart --no-pub` → **19 passed**。

新增 9 例覆盖：主色色相落在源图区间、近黑/近白被忽略、亮度夹取、尺寸不匹配回落、主辅色不同、URL 缓存命中、静止计时触发/重置/释放。

`flutter analyze lib --no-pub` → 205 issues / **0 error**。

## 真机验收（SM-W9025 内屏 1856×2160）

| 项 | 结果 |
|---|---|
| 首屏海报沉浸（铺满、无矩形硬边、渐变过渡） | PASS |
| 官方 Logo 清晰、比例正确 | PASS（`指环王：力量之戒`、`Jimmy Kimmel Live!` 均按原比例显示） |
| 简介简洁（3 行） | PASS |
| 轮播：手滑切换 + 直播点同步 | PASS |
| 自动轮播 | PASS（8s，手滑后重新计时） |
| 动态色随作品变化 | PASS（`指环王` 暖橙背景 vs 另一张冷青背景，整页渐变同步） |
| 明暗海报下文字可读 | PASS（顶部/底部双层遮罩 + 亮度夹取） |
| 滚动衔接 | PASS（Hero 底部渐变落到 surface，与「热门电影」无硬边） |
| 点击进唯一详情且作品一致 | PASS（同一指令内截图 + 点击：Hero「吉米·坎摩尔直播秀」→ 详情同名，2003 / 脱口秀·喜剧 / TMDB 5.3 一致） |
| 返回发现页保留轮播状态 | PASS（返回后仍是同一部，继续自动轮播） |
| 静止 10 秒预告片 | NOT_TESTED（TMDB 只给 YouTube key，没有可直链播放的官方源；当前按设计保持静态，未引入第三方解析） |

中途修掉的两个真实缺陷：

1. `_onPageChanged` 里嵌套 `setState`（`setState(() { setState(...) })`）会抛异常并让覆盖层与页面不同步 —— 合并成一次 `setState`。
2. 手势闭包捕获旧 `item`，导致点进去的作品和屏幕上的不一致 —— 点击时改用 `_current`，并把索引改成唯一入口 `_go()`。

## 证据

`docs/evidence/source_p6_hero/`：`p6hero_slide_lotr.png`、`p6hero_slide_b.png`、`p6hero_slide_c.png`（两张不同作品、整页配色不同）、`p6hero_to_detail.png`、`p6hero_idle_10s.png`。

## 未做

豆瓣模块、人物时间轴、平台/公司页、发现页布局自定义、详情页重做、播放页重做、搜索与导航改动，均留到后续批次。
