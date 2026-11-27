# MAZHA TMDB 网络审计（YXI 第一阶段）

审计时间：2026-11-27
只读审计，未改动 `lib/**`

## 一、MAZHA 侧的端点与可配置性（代码事实）

| 项 | 事实 | 位置 |
|---|---|---|
| API 默认基址 | `https://api.themoviedb.org/3` | `lib/metadata/tmdb_settings.dart:60`（`kOfficialBaseUrl`） |
| API 可覆盖 | 设置页可填任意「可访问的镜像/代理」；构建期 `--dart-define=TMDB_BASE_URL=…` | `tmdb_settings.dart:59-62`、`:173-174`（缺 scheme 自动补 `https://`）；UI 提示文案 `lib/ui/settings/tmdb_section.dart:78` |
| 图片基址来源 | **只来自 API `/configuration` 的 `images.secure_base_url`**，失败时用 fallback 常量 | `tmdb_config.dart:41`（`https://image.tmdb.org/t/p/`）、`:111-117`（读取 `secure_base_url`） |
| 图片基址能否独立覆盖 | **不能**。全仓检索 `图片代理 / 镜像 / proxyImage / imageProxy / wsrv / weserv / photon / imgproxy`：只有 `tmdb_settings.dart:59`、`:62`、`tmdb_section.dart:78` 三处**注释/提示文案**，没有任何图片代理实现 | 同上检索结果 |
| 图片 URL 唯一拼装点 | `TmdbImageService.url(path, kind)`，页面禁止硬编码 | `lib/metadata/tmdb_image_service.dart:1-35`；`static TmdbImageConfig active` `:14`；尺寸挑选 `:37-68`；期望宽度 `TmdbImageConfig.desiredWidth` `tmdb_config.dart:80-93` |
| 请求超时 | 默认 8s；`connectTimeout 6s`、`receiveTimeout 8s` | `lib/metadata/tmdb_client.dart:29`、`:38-39`；`.timeout(timeout)` 分布 `:148/186/294/367/609/674/754/802/888` |
| 失败分类 | `AUTH / NETWORK / HTTP / PARSE` | `tmdb_client.dart:110-130`；超时归并 `:639-641`、`:844-846` |
| 重试 | 只有 trending 一处「失败→回退到 fallback feed 再试」 | `tmdb_client.dart:888-901` |
| 图片加载 | 全部是 `Image.network(...)`，配 `errorBuilder` 出占位色块 | 详情 `unified_detail_view.dart:973-976`、`:1059`、`:1078`、`:1169-1172`；发现 `discover_view.dart:407-410`、`:550-553`、`:674-677`；hero `immersive_hero.dart:315-319`；公司页 `company_detail_view.dart:151-154` |
| 图片缓存 / 重试 / 原图回退 | **均无**：没有 `cached_network_image`、没有磁盘缓存、没有「失败换 original 尺寸再试」、没有代理重试 | 同上（`errorBuilder` 直接给色块） |

## 二、本机实测（必须按「本机」读，不等于设备）

测试命令：`Invoke-WebRequest -Method Head -TimeoutSec 12`，本机（Windows 开发机）执行。

| 目标 | 结果 | 耗时 |
|---|---|---|
| `https://api.themoviedb.org/3/configuration` | HTTP **401**（未带 key，属预期） | 1,581 ms |
| `https://image.tmdb.org/t/p/w92/<fake>.jpg` | HTTP **404**（路径无效，属预期） | 1,170 ms |
| `https://image.tmdb.org/t/p/w500/<fake>.jpg` | HTTP **404** | 695 ms |

DNS 解析：

```
api.themoviedb.org   -> 198.18.0.117
image.tmdb.org       -> 198.18.0.118
```

**解读（关键，不许含糊）**：`198.18.0.0/15` 是基准测试保留段，本机实际走的是本地代理的 fake-IP。所以：

1. 能拿到 401/404 说明 **TLS 与 HTTP 链路是通的**（不是超时、不是 DNS 失败）；
2. 但这只能证明「有代理的本机能到」，**不能**证明 W25 设备在移动网络/家庭宽带下能直连 `image.tmdb.org`；
3. 因此「图片加载失败」在设备上必须实测，**不能**归因为「TMDB 没有这张图」——本审计里 `errorBuilder` 会直接把任何失败画成色块，用户看到的就是「没有图」。

## 三、上游的限流事实（用于对齐，不是给 MAZHA 抄）

| 项 | 值 | 依据 |
|---|---|---|
| Worker 每分钟每 IP 上限 | **200**（此前 20） | `66a32e7 TMDB Worker: 200 lookups a minute per IP (was 20)`（PR #2497，HEAD 合并 `29e2f7d`） |
| 每日上限 | **取消** | `7ca6121 TMDB Worker: no daily cap on lookups`（PR #2496，`ba7a202`） |

MAZHA 当前**没有 Worker、没有客户端限流**：直接打官方 API，靠 8s 超时与一次性 fallback 顶住（`tmdb_client.dart:888-901`）。这在国内网络下等价于「要么快，要么整页无图」。

## 四、故障表现矩阵（代码即可推导，不需猜）

| 场景 | MAZHA 现在的行为 | 依据 |
|---|---|---|
| 无 API key / key 失效 | 分类 `AUTH`，详情页显示「未配置」或「未匹配」提示 | `tmdb_client.dart:110-130`；`unified_detail_view.dart:135-150` |
| API 超时（>8s） | 分类 `NETWORK`，详情页退化为站源信息（标题/演员来自 `vod`） | `tmdb_client.dart:639-641`；`unified_detail_view.dart:122-169` |
| API 通、图片域不通 | 元数据齐全，但 Hero/海报/剧照**全部色块**，且**没有重试** | `unified_detail_view.dart:973-976`、`:1169-1172` |
| 图片慢（非不通） | `Image.network` 无超时控制，占位一直空白；无骨架、无低清先出 | 同上 |
| 匹配不到 TMDB 条目 | 显示「未匹配」，但站源选集/线路完全可用 | `unified_detail_view.dart:144-150`、`:170-179` |
| API 换成镜像、图片仍指官方 | 镜像只替 API；`/configuration` 若原样透传 `image.tmdb.org`，图片依旧打不通 | `tmdb_config.dart:111-117`（图片基址只认 `secure_base_url`） |

## 五、必须补齐的能力（结论）

1. **图片代理/镜像独立开关**：与 API 基址分开配置（现在只有 API 可配）。否则「换了 API 镜像仍然没图」。
2. **图片加载要分级**：低清先出（如 `w92/w185`）→ 高清替换；失败后按 `original` 或代理重试一次；仍失败才出占位。
3. **缓存**：内存 + 磁盘（同一 URL 不重复拉），这是「滚动详情页不闪白」的前提。
4. **超时与重试**：`Image.network` 没有超时，必须换成可控的加载器（或给 `NetworkImage` 加代理层）。
5. **实测而非推断**：设备侧（W25，外屏/内屏）必须在「无代理」网络下分别测 `api.themoviedb.org` 与 `image.tmdb.org`，记录真实结果；本轮**设备侧 NOT TESTED**。

## 六、本轮未取证

1. W25 设备在真实网络下对 `api.themoviedb.org` / `image.tmdb.org` 的可达性与耗时（本轮只测了开发机）。
2. `TMDB_BASE_URL` 指向镜像时，`/configuration` 的 `images.secure_base_url` 是否被镜像改写（取决于是哪个镜像，未实测）。
3. 图片在 4G/5G 与 Wi-Fi 下的差异（未测）。
