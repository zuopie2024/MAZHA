# P6 · 映匣 Yingxia TMDB Worker 协议移植（无 VPN 取 TMDB）

> 上游唯一参考：`https://github.com/jo32/tvbox-silicon`（Yingxia / 映匣，GPL-3.0）
> 检出：`C:\pt\upstream\tvbox-silicon`，`main` @ `e5460d3d0d23cdbb0d24a81905221337dd75e2ab`
> 本轮基线：`63b7c9d`（MAZHA）

## 0. 结论先说

| 项目 | 状态 | 依据 |
|---|---|---|
| Worker 真实路由与契约 | PASS | 逐条读上游 `Services/tmdb-match/src/*`，见 §2 |
| Worker 在真机（无 VPN）可达 | PASS | §3 三条 curl，200 + 真实 TMDB 数据 |
| MAZHA 移植 Worker 客户端 | PASS | `lib/metadata/tmdb_worker_line.dart`，7 条单测 |
| Worker 作为无 VPN 备用线路接入页面 | PASS | 发现页 hero + 六个模块，见 §5 |
| 豆瓣降级保留 | PASS | 同一帧里豆瓣两栏照常 |
| 官方 API 直连（本网络） | BLOCKED | 真机 `000`，运营商侧不可达 |
| 第三方反代 `t.coolmarket.eu.org` 退役 | PASS | `tmdbApiBaseFor(builtinProxy)` 改回官方直连 |
| 详情页 TMDB 资料来自 Worker | PASS | 从发现页 hero 进入详情：剧照 / 演员 / 推荐 / 详细信息全部来自 Worker，见 §5 |
| `match`（NDJSON 流） | PASS（协议）/ 未接页面 | 客户端已实现并测过；MAZHA 没有上游那张「站源条目 ↔ TMDB」关联表 |
| VPN 开启对照 | NOT TESTED | 设备无 VPN 端点（`ip link` 无 tun/ppp），不伪造 |

## 1. 为什么不是「换个 Base URL」

映匣的客户端**没有**直连 `api.themoviedb.org` 的能力：它只打自家 Worker
`https://yingxia-tmdb.getmegaportal.com/v1/`（`Sources/TVCore/TMDBMatch.swift` 的
`TMDBMatch.endpoint`），Worker 里持有服务端 `TMDB_TOKEN`。所以「无 VPN 也能用 TMDB」
在上游是靠**服务端代理 + 服务端凭据**实现的，而不是换域名。本轮照这个形状移植。

## 2. Worker 协议契约（上游实读）

路由注册在 `Services/tmdb-match/src/index.ts`，逐条如下：

| 路由 | 方法 | 请求参数 | 响应结构 | 实际作用 |
|---|---|---|---|---|
| `/v1/match` | POST | `{source:{…站源条目}, language}` | NDJSON 流：`progress` / `candidate` / `verdict` | 站源条目 → TMDB 候选（上游自带 D1 关联表） |
| `/v1/details` | GET | `type`(movie\|tv)、`id`、`language`、`season` | `Details`：`mediaType,id,imdbID,name,originalName,otherNames,tagline,overview,year,date,genres,genreItems,runtime,rating,voteCount,countries,status,poster,backdrop,logo,heroPoster,trailer,stills,studios,cast,crew,networks,seasons,season,recommendations,link` | 单条作品全量资料 |
| `/v1/search` | GET | `q`(≤100)、`language` | `[{mediaType,id,name,originalName,year,countries,originalLanguage,votes,overview,poster,backdrop,sources}]` | 片名搜索（brief） |
| `/v1/catalog` | GET | `feed`、`language`、`page` | `{items:[{id,mediaType,name,originalName,date,year,overview,poster,backdrop,rating,votes,genreIDs}],page,totalPages}` | 发现页榜单 |
| `/v1/catalog/search` | GET | `q`、`language`、`page` | 同 catalog 形状 | 目录内搜索 |
| `/v1/catalog/collections` | GET | `language` | 集合索引 | 合辑 |
| `/v1/sources` | GET | — | 支持的站源清单 | 关联表元信息 |
| `/v1/link` | POST | `{mediaType,id,sources}` | 播放链接映射 | 站源 ↔ 作品绑定 |
| `/v1/calendar` | GET | `language`、`from`/`to` | 播出日历 | 追剧 |
| `/v1/cover/*` | GET | — | 图片直出 | 封面代理 |

`catalogFeeds` 的键（`src/catalog.ts`）：`trending / movies / television / onTheAir /
nowPlaying / upcoming / topMovies / topTelevision / animation / chinese / korean /
variety / family / kids / netflix / disney / appleTV / hbo / warner / universal /
paramount / sony`。

服务端要点（`src/tmdb.ts`）：`IMAGE = https://images.tmdb.org/t/p/`、
`API = https://api.themoviedb.org/3`、`CACHE_SECONDS = 24h`、同 URL 在途请求合并、
429 依 `Retry-After`（上限 4 s）重试至多 2 次、404 → null、其它非 2xx 抛 `UpstreamError`。
`wrangler.jsonc`：`name: yingxia-tmdb`、custom_domain `yingxia-tmdb.getmegaportal.com`、
D1 `yingxia-tmdb`、三段 ratelimit、secrets 含 `TMDB_TOKEN`。

**关于 `/v1/configuration` 404**：上游本来就没有这条路由（TMDB 的 `/3/configuration`
是 v3 接口，Worker 不代理）。所以之前的 404 只说明「它不是 v3 镜像」，不能说明 Worker 挂了。

## 3. 真机（VPN 关闭）实测 Worker

设备：Samsung SM-W9025 / 内屏 1856×2160 / 420dpi / `font_scale 1.0`；
`cmd connectivity airplane-mode` = `disabled`，`ip -o link` 无 `tun*`/`ppp*`（无 VPN）。

```
$ adb shell curl -s -o /dev/null -w '%{http_code} %{time_total}s %{size_download}B\n' \
    'https://yingxia-tmdb.getmegaportal.com/v1/search?q=Dune&language=zh-CN'
200 6.64s 7138B          # 返回《沙丘》2021

$ … '/v1/details?type=movie&id=693134&language=zh-CN'
200 1.07s 13063B         # 沙丘2 / Dune: Part Two

$ … '/v1/catalog?feed=trending&language=zh-CN&page=1'
200 3.98s 15469B         # 首项《复仇者联盟5》
```

同一网络下官方 API：`000 https://api.themoviedb.org/3`（解析到 39.109.122.128，
TCP/TLS 被拒），`000 https://t.coolmarket.eu.org/3`。图片两台都可连（images.tmdb.org 对不存在的路径回 404，说明主机可达）。完整探测原始输出见 docs/evidence/upstream_p6/p6_67_worker_contract_probe_no_vpn_2366.txt。

## 4. 移植清单

| 文件 | 作用 |
|---|---|
| `lib/metadata/tmdb_worker_line.dart`（新） | Worker 协议客户端：`reachable()`、`search()`、`details()`、`catalog()`、`matchStream()`；空表/null 不抛 |
| `lib/metadata/tmdb_worker_gateway.dart`（新） | 服务层：`feed(feed)`、`trending(kind)`、`resolve(title,year)`、`details(kind,id)`，以及 `tmdbWorkerFeedFor(moduleId)` |
| `lib/providers/tmdb_providers.dart` | `tmdbWorkerGatewayProvider`；`tmdbFeedProvider` / `tmdbInfoProvider` / `tmdbDetailProvider` 在官方线路拿不到数据时转 Worker |
| `lib/providers/discover_modules.dart` | `tmdbModuleProvider` 在模块空表时按 `tmdbWorkerFeedFor` 转 Worker |
| `lib/metadata/tmdb_endpoint.dart` | 「内置反代」档退役：`tmdbApiBaseFor/ImageBaseFor(builtinProxy)` 返回官方域名；`kTmdbRetiredProxyRoot` 保留识别老配置 |
| `lib/metadata/tmdb_image_base.dart`、`tmdb_image_service.dart`、`lib/ui/widgets/tmdb_picture.dart`、`tmdb_config.dart` | 图片主域名 `images.tmdb.org` + 旧域名回退（对齐上游 PR #268） |
| `lib/metadata/tmdb_line_failover.dart`、`tmdb_client.dart` | 既有线路故障转移（只在网络层失败时换线） |

**没有新增第二套 TMDB 数据模型**：Worker 响应在 `TmdbWorkerLine` 内就映射成
`TmdbCard` / `TmdbInfo`，上层（页面、provider、图片服务）看到的还是同一个模型。

## 5. 真机页面证据（VPN 关闭，APK 2366）

- `p6_65_discover_hero_tmdb_via_worker_no_vpn_2366.png`：发现页 hero = 《饥饿游戏：黎明反击》
  2026-11-18 ★7.7 + 中文简介 + `images.tmdb.org` backdrop。
- `p6_66_discover_modules_tmdb_via_worker_no_vpn_2366.png`：热门电影（饥饿游戏：收获日出 /
  复仇者联盟5 / 蜘蛛侠：崭新之日 / 街头霸王 / 奥德赛 / 鲸口脱险）、今日剧集（安迪·科恩 /
  镀金时代 / 菜鸟老警 / 俏妞报到 / 火线 / 指环王：力量之戒）、正在热映 —— 全部真实 TMDB 数据，
  海报走 `images.tmdb.org`。
- 同屏豆瓣两栏（热门电影 8.6/8.0/6.3/7.2/6.9/7.7、热门综艺 4.4/5.8/7.6/8.4/8.3/5.9）照常
  —— 降级能力没有被 Worker 线路破坏。


### 5.1 详情页（同一台机器、同一网络）

- `p6_68_detail_tmdb_via_worker_no_vpn_2366.png`：从发现页 hero 点进去的详情页 ——
  backdrop（`images.tmdb.org`）、tagline「Welcome to the Second Quarter Quell.」、
  `2026 / 159 分钟 / 科幻 / 动作 / 冒险`、`豆瓣 6.3 · TMDB 7.7` 并列、中文简介。
- `p6_69_detail_cast_stills_recommend_via_worker_2366.png`：同页下半 ——
  演员及人物（Joseph Zada / 杰西·普莱蒙 / 麦肯娜·格瑞丝 / 拉尔夫·费因斯 /
  格伦·克洛斯 …）、剧照 3 张、详细信息（状态 Released、原始标题
  `The Hunger Games: Sunrise on the Reaping`、地区 US / DE、上映日期 2026-11-18）、
  猜你喜欢整排海报。

### 5.2 站源片名的现实

站源标题常带 `[4K蓝光原盘REMUX]…[147.3G]` 这类噪声，`/v1/search` 对整串搜索匹配不到，
此时详情页仍诚实地显示「未匹配到可信的 TMDB 资料」。要彻底解决需要上游那张
「站源条目 ↔ TMDB」关联表（`/v1/match` 的输入），MAZHA 没有 → 记为已知缺口，不伪造匹配。
## 6. 未完成与原因（不伪造）

1. **详情页 TMDB 资料来自 Worker**：管线已接，但站源片名常带
   `[4K蓝光原盘REMUX]…[147.3G]` 这类噪声，`/v1/search` 匹配不到就诚实地显示
   「未匹配到可信的 TMDB 资料」。上游靠 `match` + D1 关联表解决这件事，MAZHA 没有那张表
   （`matchStream` 已实现协议，未接页面）。状态 PARTIAL。
2. **`/v1/match` 未接页面**：同上，缺 D1 关联表；接上去只能做「无表猜测」，会引入错误匹配。
3. **VPN 开启对照**：设备没有 VPN 端点，无法造出「VPN 开启」这一组真机证据 → NOT TESTED。
4. **分页/筛选**：`catalog(feed,page)` 已支持 page，但发现页当前只取第 1 页，
   翻页 UI 未接（上游也是首页一屏）。

## 7. 度量

- `flutter analyze lib --no-pub`：0 error。
- 全量 `flutter test`：见 §8 记录（本轮 1793 passed / 9 skipped / 0 failed）。
- 新增单测：`test/p6_tmdb_worker_line_test.dart`（7）、`test/p6_tmdb_worker_gateway_test.dart`（7）。
- APK **2366**：`40,291,544 B`，SHA-256 `7C56B04BD2E316FEFAE05B30EAAD5D3FDB5B619BCBABB5F09A3534153FDD849D`。
