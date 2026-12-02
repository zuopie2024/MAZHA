# P4 直播台标（tvg-logo）移植与真机验证

> 上游：`C:\pt\up\FongMi\app\src\main\java\com\fongmi\android\tv\api\parser\LiveParser.java`
> 本轮 MAZHA 提交：见文末；APK 2301。

## 1. 缺口（真机可见）

`lib/ui/live/live_view.dart` 的 `_ChannelTile` 只渲染两行文字：频道名 + 第二行（有当期刊目就写节目名，否则写 `多路地址/单路地址`）。
`LiveChannel.logo` 字段从 M3U 的 `tvg-logo` 解析出来之后**没有任何地方消费** —— 也就是说解析做了、显示没做。

真机订阅里的直播源 `http://193.123.86.190:14888/TV/iptv.php`（39,148 B）实测：

| 属性 | 条数 | 样例 |
| --- | --- | --- |
| `tvg-logo` | **211** | `https://gcore.jsdelivr.net/gh/taksssss/tv/icon/CCTV1.png` |
| `tvg-chno` | 0 | —— |

所以这不是「源里没数据」，而是**我们没画**。

## 2. 落地

`lib/ui/live/live_view.dart`：

- `_ChannelTile.build` 的结构由「单列两行文字」改成 `Row`：左侧台标 26×26（水平 padding 从 12 收到 10 给台标腾位置），右侧 `Expanded` 里仍是频道名 + 副标题。
- 新增 `_ChannelLogo({required LiveChannel channel, required ThemeData theme})`：
  - `static const double size = 26`；
  - `ClipRRect` + `AppRadius.all(7)`（和卡片圆角体系一致）；
  - `logo.trim()` 为空 → `_LogoFallback`；否则 `Image.network(logo, width/height: size, fit: BoxFit.contain, errorBuilder: … _LogoFallback)`。
  - `fit: BoxFit.contain` 而不是 `cover`：台标多是透明 PNG 或非正方形（如 `BRTV` 是横排字标），`cover` 会切掉字母。
- 新增 `_LogoFallback({required String name, required ThemeData theme})`：`name.trim().characters.first.toUpperCase()`，空名退 `'?'`，底色 `surfaceContainerHighest` —— 取不到图时留一个首字方块，不空一块白，也不因为一张图挂掉整个网格。

没有改解析器：`lib/catvod/live/live_parser.dart` 早已把 `tvg-logo` 收进 `LiveChannel.logo`，本轮只是把它画出来。

## 3. 测试

`test/p4_live_logo_test.dart`（3 passed，走 `LiveView(loader: …)` 注入，不碰网络）：

| 用例 | 断言 |
| --- | --- |
| 带 `tvg-logo` 的频道会请求台标图 | 只有一个 `Image`；`NetworkImage.url == 'http://logo.local/cctv1.png'` |
| 没有 `tvg-logo` 的频道退回首字方块 | 只有一条频道出 `Image`；另一条出 `find.text('凤')` |
| 台标加载失败也不影响频道名与副标题 | `CCTV1`、首字 `C`、`凤凰中文`、`单路地址` ×2 都在 |

测试环境里网络图片必然失败，所以第三条同时覆盖了 `errorBuilder` 分支。

## 4. 真机取证（APK 2301）

| 项 | 值 |
| --- | --- |
| APK | 2301 |
| 大小 | `40,125,252 B` |
| SHA256 | `995469041E50431E121CBBDAE346AC140B6FF4AB4AD68DB21EB1250E517226C8` |
| 设备 | SM-W9025（内屏 1856×2160 / 420dpi） |

日志：

```
2026-12-02T20:45:41.717283 LIVE page load groups=6 channels=188 format=m3u
2026-12-02T20:45:42.623211 SOURCE_03_C live.epg url=https://gitee.com/taksssss/tv/raw/main/epg/112114.xml.gz bytes=218244 gz=1 channels=526 programmes=18462
```

- **央视频道 45**：每个瓦片左侧是真实的 CCTV 红标（CCTV1 / CCTV2 / CCTV3 / CCTV4 / CCTV5+ / CCTV6 … CCTV17），副标题是当期节目（`经济信息联播`、`越战越勇-2026-47`、`两京十五日26/26`、`海峡两岸-2026-336`、`军事纪实-2026-240` …）。
- **卫视频道 28**：安徽（画眉(24)）、北京 BRTV（伟大的长征(31)）、重庆、东方（电视连续剧：《嫁金…）、东南、广东（藏锋精编）、河北（胭脂(42)）、河南（出彩剧场花开如梦）、湖北（長江劇場）、湖南（古乐风华录(7)）、江苏（幸福剧场）、辽宁、山东（花漾剧场:归队(21)）、深圳（爱情有烟火(17)）、天津（黄大妮(30)）、浙江（玉簟秋(黄金剧场版)04）。
- `旅游卫视` 在这份 EPG 里没有当期时段 → 副标题退回「单路地址」，符合 `nowTitle == null` 的设计。

证据：

- `docs/evidence/upstream_p4/p4_39_live_channel_logos_cctv_2301.png`（470,929 B）
- `docs/evidence/upstream_p4/p4_40_live_channel_logos_satellite_2301.png`（513,376 B）
- `docs/evidence/upstream_p4/p4_41_live_logo_log_2301.txt`（237 B）

## 5. 结论

- **PASS**：`tvg-logo` 在真机渲染成真实台标（央视频道 + 卫视频道两组都已取证）；缺 logo / 加载失败都有首字方块兜底，且不影响频道名、副标题与点击播放。
- **PARTIAL**：`tvg-chno` 本轮未消费（这份源里 0 条，没有可验证的数据）；台标没有做磁盘缓存，每次进页面重新拉（jsdelivr 上有 CDN 缓存，暂未观察到慢）。
- **NOT TESTED**：台标 URL 是 http 且被系统或网络拦截时的表现（只验证了测试环境下的失败分支）；平板/横屏下的瓦片布局。

## 6. 观察（不是 bug）

这份播放列表本身带重复条目：`CCTV1` 出现两次、`CCTV2` 两次、`CCTV3` 两次……央视频道 45 个里含重复。上游 FongMi 的 `LiveParser` 也不做去重（同名同地址按原样进列表），本轮保持同口径，没有偷偷去重 —— 去重会让「同一频道不同线路」的写法被误删。
