# W25 真机 VPN 开关对照结果（TMDB 网络）

- 设备：SM-W9025 / Android 15 / 420 dpi / 内屏 707.0×822.9 dp
- 应用：MAZHA `versionCode=2121`，Release，未改任何 API 基址、图片基址或网络配置
- 时间：2026-11-27 09:41–09:49
- 取证方式：设备内 `ping` / `toybox nc` / `/system/bin/curl`（**设备侧探针**，不是开发机、不是浏览器）；应用内证据为同轮截图
- 原始数据：`docs/evidence/yxi_p0_vpn/vpn_off_device_probe.txt`、`vpn_on_device_probe.txt`

## 一、VPN 状态自证

| 检查 | VPN 关闭 | VPN 开启 |
|---|---|---|
| `ip -o link` 是否含 tun | **NO_TUN_IFACE** | 默认路由 `default dev tun0 table 1063` |
| `dumpsys connectivity` | 全部网络 `NOT_VPN` | 出站经 `tun0`（`remote_ip` 落在 `198.18.1.235/236` 假 IP 段） |
| `always_on_vpn_app` | `null` | — |

## 二、设备侧网络探针（逐项原始值）

| 探针 | VPN 关闭 | VPN 开启 |
|---|---|---|
| `ping api.themoviedb.org` | 2 发 **0 收，100% 丢包** | 2/2 收，RTT **0.673–0.753 ms** |
| `nc api.themoviedb.org 443` | **TCP_FAIL（nc: Timeout）** | 通（由 curl 结果间接确认） |
| `curl /3/configuration?api_key=invalid_probe_key` | **`code=000`**，dns 4.4 ms，conn 0，tls 0，**total 20.002 s**（`curl: (28) Connection timed out`），`remote_ip` 空；第二次同 20.0019 s / `code=000` | **`code=401`**，dns 10.1 ms，conn 12.0 ms，tls 550.1 ms，**total 800.4 ms**，`remote_ip=198.18.1.235`；第二次 total 900.0 ms |
| `ping image.tmdb.org` | 2/2 收，RTT **298–323 ms**（CNAME `tmdb-image-prod.b-cdn.net`） | 2/2 收，RTT **0.442–0.646 ms** |
| `nc image.tmdb.org 443` | **TCP_OK** | 通 |
| `curl /t/p/w92/<fake>.jpg` | **`code=404`**，dns 27.7 ms，conn 317.8 ms，tls 653.2 ms，**total 1.329 s**，`remote_ip=2400:52e0:1e02::1349:1`（IPv6 直连） | **`code=404`**，dns 9.0 ms，conn 10.6 ms，tls 652.9 ms，**total 1.001 s**，`remote_ip=198.18.1.236` |

> `code=000` + `total≈20 s` = TCP 握手阶段超时，连 TLS 都没开始（`conn=0`、`tls=0`）。`code=401` / `code=404` 说明请求真实到达了 TMDB（无效 key / 不存在的图片路径，服务端正常应答）。

## 三、应用内实测

| 项目 | VPN 关闭 | VPN 开启 |
|---|---|---|
| TMDB 发现页 | 能进入，但页面顶部报错：`TMDB 网络不可达 NETWORK · The request connection took longer than 0:00:06.000000 and it was abandoned…`（命中 `tmdb_client` 的 `connectTimeout: 6 s`）；热门电影/今日剧集/正在热映/正在播出/本周趋势/热门动漫 全部「这个模块暂无内容」+ 重试 | **完全正常**：Hero 大图 + 片名 Logo + 类型/日期/评分 + 简介 + 热门电影海报墙全部加载 |
| 详情页 | **NOT TESTED**（发现页无任何卡片可点，详情页无入口） | **NOT TESTED**（详情页需站源 vod 才能进入；本机订阅地址 `http://yingshi.fongmi.eu.org` 当前 `CERTIFICATE_VERIFY_FAILED: Hostname mismatch`，站点数 0） |
| 影片数据 | 未加载（API 连不上） | 已加载（Hero 元数据、评分、简介均为 TMDB 数据） |
| 海报 / 背景图 / Logo | 无（没有数据就没有图片 URL） | **海报墙、Hero 背景、影片 Logo 均正常显示** |
| 应用内 HTTP 状态码 | **NOT TESTED**（Release 包无探针日志；`logcat -s flutter` 仅 1 条 frame-time 告警） | **NOT TESTED**（同上） |
| 应用内请求耗时 | 仅 UI 报错给出 **6 s 连接超时**（应用自身给出的唯一数值） | **NOT TESTED** |
| 最终请求 URL | **NOT TESTED**（无探针） | **NOT TESTED**（无探针） |
| 失败原因 | API TCP 握手超时（运营商侧不可达），图片未发起 | 无失败 |

## 四、结论

1. **MAZHA 的 TMDB 元数据（`api.themoviedb.org`）在当前网络下必须依赖 VPN / 代理**：关闭时 TCP 443 无法建立，20 s 超时、`code=000`，应用只能给出「6 s 连接超时」并整页空态；开启后 0.8–0.9 s 返回 `401`（无效探针 key 的正常应答），发现页数据与图片全部正常。
2. **图片 CDN（`image.tmdb.org`，实际 CNAME 到 `tmdb-image-prod.b-cdn.net`）不依赖 VPN**：关闭 VPN 时 TCP 443 仍可建立、`404` 正常返回，耗时 1.33 s（走 IPv6 直连 298–323 ms RTT）；开启 VPN 后降到 1.00 s。也就是说「TMDB 必须挂梯子」这句话对 **API 成立、对图片域名不成立**。
3. 因此仅做「图片走代理/CDN」并不能救回发现页——**元数据 API 才是硬依赖**；反过来，即使 API 通了，也不应假设图片必须同域代理（当前图片域在国内可直连）。
4. 详情页两轮都 **NOT TESTED**，与网络无关：本机订阅地址证书主机名不匹配导致站点数为 0，详情页没有入口。这一项要等订阅源恢复后单独补测。

## 五、明确区分

- **PASS**：VPN 状态自证；设备侧 API/图片的 `code` 与耗时（两轮各 1 次主测 + API 复测）；发现页在 VPN 开/关下的加载与报错表现；Hero 背景 + 影片 Logo + 海报墙在 VPN 开启时正常显示。
- **FAIL**：VPN 关闭时 API 不可达（这是被测网络事实，不是代码缺陷）。
- **NOT TESTED**：应用内 HTTP 状态码与耗时（探针未做，属 YXI-P0 补充任务第二阶段）；最终请求 URL；详情页（两轮均无入口）；两轮的应用侧原始诊断日志（Release 无输出）。
