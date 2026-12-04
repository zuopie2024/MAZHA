# P6 追平：TMDB 无 VPN 可用性（上游 `jo32/tvbox-silicon` 对照）

> 目标：**VPN 关掉也能把 TMDB 用起来**，并且失败时不难看、不空屏、不把用户卡死。
> 唯一参考上游：`https://github.com/jo32/tvbox-silicon`（Yingxia/映匣），
> 本地检出 `C:\pt\upstream\tvbox-silicon`，HEAD `e5460d3d0d23cdbb0d24a81905221337dd75e2ab`。
> 本文所有「上游行为」都能在上面的提交里逐行对上，不靠记忆。

## 0. 基线与提交

| 项 | 值 |
|---|---|
| 起点 HEAD | `d4f17a6`（`feat(p6): tell the user when tmdb fell back to the builtin credential`） |
| 本轮提交 | 见 `git log -1`（`fix(p6): keep tmdb usable without a vpn`） |
| 设备 | Samsung Galaxy Z Fold6（`SM-W9025`，Android 15，内屏 1856×2160 / 420dpi / `font_scale 1.0`） |
| APK | 2364，`40,267,012 B`，`SHA-256 FB090CAC5A9EF9058B9F5A3B362DA936206A4109393A07C04AEE4DF0A475BFE7` |

## 1. 上游怎么解决「中国网络里 TMDB 不可用」

### 1.1 PR #268（已合并，但不等于已部署）

GitHub API 实查：`title = "Load TMDB images from images.tmdb.org (#237)"`，
`state = closed`、`merged = true`、`merged_at = 2026-10-31T13:43:28Z`，2 commits / 6 files。

PR 正文给的现象：**中国移动网络里 `image.tmdb.org` 的 TLS 在握手中被重置**（按 SNI 命中），
文字接口（走自家 Worker）正常、**图片全挂**。改动：

| 文件 | 改了什么 |
|---|---|
| `Services/tmdb-match/src/tmdb.ts` | `IMAGE` 常量改成 `https://images.tmdb.org/t/p/` |
| `App/DiscoverArtwork.swift` | 尺寸升级判断改成 `["images.tmdb.org", "image.tmdb.org"].contains(source.host)` |
| `App/SitesView.swift` | 新增 `@State private var loadedBackdrop: URL?`；详情页 hero 只在 `backdrop == loadedBackdrop` 时切 TMDB 大图，否则继续用站源封面 —— 图片失败不出现空白横幅 |
| `App/TMDBViews.swift` | 抽 `TMDBArtwork.load(_:maxPixels:)` 与 `TMDBBannerMetrics.backdropPixels = 2400` |

**结论**：上游把「图片域名被墙」当成主因，用换域名 + 逐级回退 + 加载成功才切换三件事解决。
MAZHA 这一轮先对齐这三件事（见 §2.1）。

### 1.2 上游的 API 为什么在墙内也能用：它根本不直连 TMDB

`Sources/TVCore/TMDBMatch.swift` 里客户端只打自家 Worker：
`TMDBMatch.endpoint = https://yingxia-tmdb.getmegaportal.com/v1/`（DEBUG 可用 `-qaTMDB` 指本机）。
`match` 超时 120 s、`link` 20 s，详情/搜索/来源都走 Worker 的
`/v1/match`、`/v1/details`、`/v1/search`、`/v1/catalog`、`/v1/sources`、`/v1/link`、`/v1/calendar`。

Worker（`Services/tmdb-match/`）才是唯一跟 `api.themoviedb.org` 说话的一方：

```ts
// Services/tmdb-match/src/tmdb.ts
const IMAGE = "https://images.tmdb.org/t/p/";
const API   = "https://api.themoviedb.org/3";
const CACHE_SECONDS = 24 * 60 * 60;
```

同 URL 在途请求合并（`pending` map）、429 按 `Retry-After`（上限 4 s）重试至多 2 次、404 返回
null、其它非 2xx 抛 `UpstreamError`、成功写 Cloudflare `caches.default`。
`wrangler.jsonc`：`name: yingxia-tmdb`、`routes: yingxia-tmdb.getmegaportal.com`（custom_domain）、
三段 ratelimit（MATCH 200/60s、DETAILS 60/60s、CATALOG_SEARCH 120/60s）、D1 绑定、cron `41 3 * * *`。

**关键判断**：Worker 暴露的是**它自己的协议**（`/v1/*`），不是 TMDB v3 的透传。
实测（设备 shell 内）：

```
404  https://yingxia-tmdb.getmegaportal.com/
404  https://yingxia-tmdb.getmegaportal.com/v1/configuration
```

也就是说：**把 MAZHA 的 Base URL 指到上游 Worker 上是不可能工作的**，
复用它的能力必须移植 `/v1/match|details|search|catalog` 这套协议（§4 列为后续）。

## 2. MAZHA 这一轮真正改了什么

### 2.1 图片线路：双域名 + 逐级回退（对齐 PR #268）

| 文件 | 改动 |
|---|---|
| `lib/metadata/tmdb_endpoint.dart:57` | `kTmdbDirectImageBase` → `https://images.tmdb.org/t/p`；新增 `kTmdbLegacyImageBase = https://image.tmdb.org/t/p` |
| `lib/metadata/tmdb_image_base.dart` | 空兜底改用 `images.tmdb.org`；新增 `String? tmdbImageAlternateHost(String url)` —— 只在两台官方域名之间换 host，自定义代理/CDN 原样不动 |
| `lib/metadata/tmdb_image_service.dart` | `candidates()` 从「尺寸档 → original」扩展为「尺寸档 → original → **同尺寸的另一台官方域名**」 |
| `lib/ui/widgets/tmdb_picture.dart` | `TmdbPicture.fromUrl` 同样追加官方域名互换候选 |
| `lib/metadata/tmdb_config.dart` | `TmdbImageConfig.fallback.secureBaseUrl` 改 `images.tmdb.org`（附 PR #268 注释） |

回退链不变的三段式（原本就有，本轮没动结构）：URL 候选 → 站源海报 → 失败态占位。

### 2.2 API 线路：故障转移 + 自动恢复（不依赖 VPN 的备用线路）

新增 `lib/metadata/tmdb_line_failover.dart`：

```dart
class TmdbLineFailover {
  TmdbLineFailover({required List<String> lines, threshold = 2,
                    cooldown = const Duration(minutes: 5), DateTime Function()? clock});
  String get current;                       // 第一条不在冷却期的线路
  bool isCoolingDown(String line);          // 到期自动复活
  void reportFailure(String line);          // 连续 2 次 → 冷却 5 分钟
  void reportSuccess(String line);           // 成功即清零
  void markDown(String line); void revive(String line);
  List<String> usableExcept(String exclude);
}
```

`lib/metadata/tmdb_client.dart` 接线：

- ctor 新增 `apiAlternates` 与 `lineFailover`，未传时按 `[baseUrl, ...apiAlternates]` 自建；
- `_attachLineFailover()` 挂一个拦截器：**只有网络层失败**（`error.response == null`）才换线，
  4xx/5xx 是上游明确答复，换线路只会掩盖真实的鉴权/参数问题；
- 同一次请求里换过的线路记在 `options.extra['tmdbLineTried']`，不会来回弹跳；
- 换线成功走 `handler.resolve(...)`，全失败才把原始错误交回 `_failureFeed` 归成人话。

候选从哪来：`lib/metadata/tmdb_endpoint.dart` 新增

```dart
List<String> tmdbApiAlternatesFor({required TmdbConnectionMode mode, required String customRoot});
```

规则：直连排第一（官方线路），其次内置反代，最后自定义（没填根域就不算一条）。
`lib/providers/tmdb_providers.dart` 新增 `tmdbConnectionModeProvider` 并按当前档位算候选，
所以「主线路挂了 → 自动借用别的档位 → 冷却结束回到主线路」对用户是透明的。

### 2.3 API 与图片线路彻底独立

- API 基址：`tmdbApiBaseFor(mode, customRoot)`；
- 图片基址：`tmdbResolveImageBase(...)` —— 用户填了图片域名就用用户的，留空则跟随档位。

两者不再互相推导，选「内置反代」但图片用自己的 CDN、或者选「自定义 API + 官方图片」都成立。
`lib/metadata/tmdb_endpoint.dart` 的 `TMDB_DIRECT` 注释同步写清「图片域名与 API 域名是两个决定」。

## 3. 验证

### 3.1 代码/单测（真 socket，不是 mock）

| 套件 | 结果 |
|---|---|
| `test/p6_tmdb_image_hosts_test.dart` | **6 passed**：首选 `images.tmdb.org`、换 host 保留尺寸/路径、自定义域名不换、候选链含两台域名且不重复、自定义基址不掺官方域名、空路径无候选 |
| `test/p6_tmdb_line_failover_test.dart` | **10 passed**：阈值/冷却/恢复/全冷却回主线/去重，以及**真 `HttpServer`**——主线路 `127.0.0.1:1`（立刻拒绝）时自动用备用线路拿到 `Line Two Works`；没有备用线路时回 `NETWORK` |
| 六个 P6 套件串行合跑 | **22 passed / 9 skipped**（跳过的是需要 `slow_tmdb` 夹具的弱网套件，本轮未起夹具） |
| `flutter analyze lib --no-pub` | **0 error** |

### 3.2 真机：当前网络到底能不能用（APK 2364，设备 shell 内 curl）

证据文件 `docs/evidence/upstream_p6/p6_63_device_network_probe_no_vpn_2364.txt`：

```
000  https://t.coolmarket.eu.org/3/configuration        ← 内置反代，连不上
000  https://t.coolmarket.eu.org/t/p/w92/…jpg            ← 反代的图片侧同样连不上
000  https://api.themoviedb.org/3/configuration          ← 官方 API，被劫持/阻断
200  https://images.tmdb.org/t/p/w92/…jpg                ← 官方图片（新域名）可用
200  https://image.tmdb.org/t/p/w92/…jpg                 ← 官方图片（旧域名）也可用
404  https://yingxia-tmdb.getmegaportal.com/v1/configuration  ← 上游 Worker 不通透 TMDB
```

DNS 解析：`api.themoviedb.org → 39.109.122.128`（不是 TMDB 的 AWS 段，典型劫持）、
`t.coolmarket.eu.org → 18.178.194.147`（AWS 东京，但 TCP 不通）。

**结论（必须如实说）**：这台设备、这个网络、此刻，**TMDB 的 API 没有任何一条可达线路**
——官方域名被劫持、内置反代服务端挂了。所以「VPN 关掉 TMDB 全量可用」在当前网络
**无法只靠换 Base URL 达成**，必须有一条可达的中转（用户自建 Worker / 用户自己的代理 / 修复反代）。

### 3.3 真机：失败时的界面（PASS）

`docs/evidence/upstream_p6/p6_64_discover_degrades_to_douban_when_api_blocked_2364.png`：

- 顶部一行 `TMDB 网络不可达 NETWORK · 网络不可达，请稍后重试`（人话，不含异常类名/栈）；
- 豆瓣热门电影 6 条、豆瓣热门综艺 5 条**照常出图出分**；
- 热门电影 / 今日剧集停在「这个模块暂无内容」，没有白屏、没有一直转圈、没有把用户卡在发现页。

## 4. 结论与后续

| 项 | 状态 |
|---|---|
| 图片域名主备（`images.tmdb.org` ↔ `image.tmdb.org`）+ 逐级回退 | **PASS**（代码 + 6 条单测 + 真机两台域名均 200） |
| API 与图片线路相互独立（含自定义档） | **PASS**（`tmdbApiBaseFor` / `tmdbResolveImageBase` 分开，单测钉住） |
| API 线路故障转移 + 自动恢复（阈值/冷却/回滚主线路） | **PASS（代码 + 真 socket 单测）**，真机正例 **NOT TESTED**：当前网络没有任何可达线路可切 |
| 失败分类 / 超时人话 / 有限重试 / 401 回退内置凭据 | **PASS**（P6 §5、§9 已有记录） |
| VPN **开** vs **关** 两组真机对照 | **BLOCKED**：设备 `airplane_mode_on=0`、`dumpsys connectivity` 里没有任何 VPN 接口，本机也拿不到可用的 VPN 端点，无法造出「VPN 开启」那一组 |
| 上游 Worker 直接复用 | **BLOCKED（协议不兼容）**：Worker 只提供 `/v1/match|details|search|catalog|sources|link|calendar`，`/v1/configuration` 实测 404，不能当 TMDB v3 基址 |

**要让「无 VPN 可用」真正闭环，下一步只有两条路**（都不属于换个 Base URL）：

1. **移植上游 Worker 协议**：`POST /v1/match`、`GET /v1/details`、`GET /v1/search`、`GET /v1/catalog`，
   在 MAZHA 里做成第三条「线路」（类型 = Worker），图片继续走 `images.tmdb.org`。
   好处是有上游现成契约与缓存/限流设计，缺点是这是一整套协议移植，不是一小时的活。
2. **用户提供一条可达中转**（自建 Worker / 自己的反代）填进「自定义」档 —— 现在就能用，
   且图片、API 可分别配置。

两种都保留在案，本轮不假装已经解决。
