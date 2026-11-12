# SOURCE-P3-3-FIX-3：TMDB 认证兜底 + 图片配置系统

本轮两件事：①让发现页在「用户旧 Token 失效」时也能真实加载；②把 `/3/configuration` 接成统一图片配置与 `TmdbImageService`。

## 1. 认证兜底（修复第一阶段阻断点）

**现象**：设备上存着早期测试写入的失效 Token，用户凭据优先 → TMDB 返回 `AUTH 401: Invalid API key` → 发现页全空。

**修复**：`TmdbClient` 增 `fallbackReadToken` / `usingBuiltin`；任一请求返回 401 时，用内置只读 Token 重试一次；`TmdbFeed.usedFallback` 标记「本次用了内置凭据」，消息提示「自定义凭据已失效，本次使用内置凭据」。用户自定义凭据仍优先，只是不再被旧值卡死。

## 2. 图片配置系统

| 文件 | 作用 |
| --- | --- |
| `lib/metadata/tmdb_config.dart` | `TmdbImageConfig`：`secure_base_url`、`backdrop/poster/logo/profile/still_sizes`、`change_keys`、`fetchedAt`；`fromImages()` / `toJson()` / `fromJson()` / `isFresh(ttl=7d)`；`fallback` 常量；`desiredWidth(kind)` |
| `lib/metadata/tmdb_image_service.dart` | `TmdbImageService(config)`：`url(path, kind)` 与 `pickSize(kind)`；空路径 → null、完整 URL 原样返回、去掉前导 `/`、按接口尺寸挑「不小于期望宽度的最小档」，无更大档取最大档；`TmdbImageService.active` 为全局生效配置 |
| `lib/providers/tmdb_image_providers.dart` | `tmdbImageConfigProvider`：先读本地缓存（7 天新鲜度）立即返回并后台刷新，过期/无缓存才等网络；失败保持缓存或 `fallback`；`tmdbImageServiceProvider` |
| `lib/metadata/tmdb_client.dart` | 新增 `configuration()`：`/configuration`，401 时走兜底；解析 `images` + `change_keys`；`_cardOf` 与详情构造改用 `tmdbImage(path, kind:)` |
| `lib/metadata/tmdb_card.dart` | `tmdbImage()` 不再硬编码域名，改为委托 `TmdbImageService(TmdbImageService.active)` |

页面（发现页 Hero/电影/人物、统一详情页海报/背景）继续消费 `TmdbCard`/`TmdbInfo` 已生成的 URL，因此自动获得「按接口尺寸选择」的能力，无需页面散落拼接。

`change_keys` 本轮只做模型与本地保存，不驱动任何同步逻辑。

## 3. 测试

`flutter test test/tmdb_image_service_test.dart test/tmdb_settings_test.dart` → **18 passed**：

- 配置解析：完整字段、缺失回落默认、结尾斜杠补齐；
- 尺寸选择：海报 `w500`、需求超最大档取最大（logo → `w92`）、背景 `w1280`；
- URL 生成：普通路径、空路径 null、完整 URL 透传、无前导斜杠；
- 凭据：脏串抽取、Bearer 前缀、32 位 Key、掩码不泄露、baseUrl 归一、脱敏。

`flutter analyze lib/metadata lib/providers` → 0 error（余下为既有 info）。

## 4. 真机验收（SM-W9025）

设备无法直连 TMDB，沿用「本机代理 + `adb reverse tcp:8099`」以及 `--dart-define=TMDB_BASE_URL=http://127.0.0.1:8099/3` 的验收包。

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 认证兜底生效（旧 Token 401 → 内置） | PASS | 页面由空白变为真实内容 |
| Hero 背景加载 | PASS | `docs/evidence/source_p3_3_fix/p33_images_hero.png` |
| 电影海报 | PASS | 同上（热门电影横排） |
| 人物头像 | PASS | `fix_discover_sections.png`（本周趋势人物） |
| 剧集海报 | PARTIAL | 豆瓣区为「待接入」占位；TMDB 剧集数据在趋势接口中，页面暂无一等区块 |
| 详情背景 / Logo | PARTIAL | 背景可用；Logo 尚无展示位 |
| 配置缓存与断网降级 | PARTIAL | 代码路径 + 单测覆盖；设备端未做断网复测 |
| 点作品进统一详情页 | PASS | `fix_discover_to_detail.png`（奥德赛，66 资源 / 7 来源） |
| 站源聚合/资源中心/播放器不受影响 | PASS | 聚合 `AGG plan sid=1 kw=奥德赛 src=30` 正常；详情页资源行可进原站 |

## 5. 构建

| 包 | 大小 | SHA256 |
| --- | --- | --- |
| 验收包（代理 base URL） | 17,218,975 B | `794E4573C2C3B225ADDCED6CC6720BE99950A70DCEFB66942566FA37904B1DF4` |
| 正式包（官方域名） | 见提交后构建记录 | — |

## 6. 已知限制

1. 大陆网络无法直连 `api.themoviedb.org`，正式包在该网络下仍会显示 NETWORK；需要在「API 域名」填可用镜像/代理，或后续做服务端中转。
2. 剧集海报、Logo 目前没有独立展示位，仅验证了 URL 生成与背景/海报/头像加载。
3. 图片磁盘缓存沿用既有 `VodImage` 的内存/网络策略，本轮未新增磁盘缓存层。
