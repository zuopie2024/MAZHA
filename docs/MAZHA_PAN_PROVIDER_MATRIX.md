# MAZHA 网盘能力矩阵（阶段 D 最后一轮 P1）

> 逐家按九项记录：官方授权方式 / 登录状态识别 / Token 或 Cookie 管理 / 文件查询与下载地址解析 /
> CDN 地址有效期 / 请求头 / Range 能力 / 播放器接入 / 真实播放验证。
>
> **通用 Provider 接口存在 ≠ 该家已接入。** 本表只写代码里真的有的东西，缺的写 BLOCKED 并给原因。

结论速览：

| 家 | 授权 | 下载地址 | 播放器接入 | 真实播放 | 判定 |
|---|---|---|---|---|---|
| 夸克 | 原生电视扫码（MethodChannel）+ 网页 cookie 兜底 | `playUrl` / `saveSharePlayByFid` | `_playQuark` → `PlayerContent` → `PlayerView` | 未验证 | **PARTIAL** |
| 阿里云盘 | 官方网页登录（refresh_token 或 WebView 取码） | `downloadUrlOpen` / `downloadUrlOfOwnFile` | `aliyun_view.dart:440 PlayerView` | 未验证 | **PARTIAL** |
| UC 网盘 | 无 | 无 | 无 | 无 | **BLOCKED** |
| 百度网盘 | 无 | 无 | 无 | 无 | **BLOCKED** |

---

## 1. 夸克网盘（PARTIAL）

| 项 | 现状 | 证据 |
|---|---|---|
| 官方授权方式 | 电视端原生扫码：Android 侧 `MethodChannel('m3catvod/quark')` 的 `startAuth`/`poll`/`exchange`；网页协议（`getTokenForQrcodeLogin` → `getServiceTicketByQrcodeToken`）作为 `QuarkPan` 兜底 | `lib/data/native_quark_qr_backend.dart`（`channelName`、`nq*` 方法映射）；`lib/catvod/quark_pan.dart:9`、`:129` `newSession`、`:160` `poll`、`:193` `exchangeTicket` |
| 登录状态识别 | 原生侧 `status.loggedIn`（`NativeQuarkQrBackend.hasNativeSession`）+ 网页侧 cookie `__puus` 与 `x-pan-token` | `native_quark_qr_backend.dart` `hasNativeSession()`；`quark_pan.dart:57-60`、`:96` |
| Token / Cookie 管理 | 网页侧自管 cookie 容器（`_installCookieJar`/`_absorbCookies`/`cookieHeader`），落盘在 `quark_cookie`；原生 token 留在 Android 侧不进 Dart | `quark_pan.dart:45,51,55,60,65,72,94`；`lib/catvod/quark_pan.dart:431` `QuarkCredential` |
| 文件查询与下载地址解析 | `quarkTvApi.playUrl(fid)` 直取；失败则 `saveSharePlayByFid(pwdId, fid)` 转存后再取 | `lib/catvod/catvod_repository.dart:1142`、`:1174` |
| CDN 地址有效期 | **没有本地过期跟踪**：直链有效期由 CDN 决定，`MediaTransportPlan.expiresAt` 对网盘直链为空；地址失效只能靠播放失败后的 `reResolveAddress` 恢复 | `catvod_repository.dart:973-1000`（`MediaPlanBuilder.build` 无 `expiresAt`）；`lib/catvod/playback_recovery.dart` `RecoveryPlanner` |
| 请求头 | 播放用 `content.header`（站点/网盘给的 header）进 `MediaTransportPlan`；需要头时走本地代理 `segment_proxy` | `catvod_repository.dart:992-1008`；`lib/catvod/media_plan.dart` `needsProxy/proxyReason` |
| Range 能力 | 探测用 `Range: bytes=0-1`，解析 `content-range` 得总长；206→支持、200→不支持 | `catvod_repository.dart:1043`（`_probeMedia`）、`:1052` |
| 播放器接入 | `player()` → `_playQuark` → `_finalizePlayback` → `PlayerContent(transport)` → `PlayerView` | `catvod_repository.dart:907`、`:1125`、`:975` |
| 真实播放验证 | **未验证**：当前设备未登录夸克，且没有可用分享/自有文件可播 | 见 `docs/MAZHA_PHASE_D_FINAL_REPORT.md` 阻塞项 |

未做：CDN 过期时间的主动预判与提前续期（现在只有失败后恢复）。

## 2. 阿里云盘（PARTIAL）

| 项 | 现状 | 证据 |
|---|---|---|
| 官方授权方式 | 官方网页登录：粘贴自有 `refresh_token`，或在隐藏 WebView 里走官方登录页并由页面事件（`onPageFinished`）判定 | `lib/data/pan_qr_provider.dart` `AliyunQrProvider`（`capability=webAssistedQr`、`engine=webView`）；`lib/ui/pan/aliyun_qr_login_view.dart:16`、`:47-69` `_extractJs`、`:85-99` 隐藏 WebView |
| 登录状态识别 | `AliyunTokenStore` 有 session 即已登录；`AliyunAuth.ensureFresh` 在过期前刷新 | `lib/catvod/aliyun_token_store.dart`；`lib/catvod/aliyun_auth.dart:65/78/86` |
| Token 管理 | `accessToken` + `refreshToken` + `expiresAt`（提前 60 s 视为过期），落 `aliyun.session.v1`，**不进导出包** | `lib/catvod/aliyun_pan.dart:623-638`；`backup_package.dart` `excludedSections` 含 `aliyun.session.v1` |
| 文件查询与下载地址解析 | `shareByAnonymous`（匿名分享信息）、`copyShareOpen`（转存）、`downloadUrlOpen`（分享直链）、`downloadUrlOfOwnFile`（自有文件） | `aliyun_pan.dart:144`、`:398`、`:428`、`:320`；调用点 `lib/ui/pan/aliyun_view.dart:410/416/427` |
| CDN 地址有效期 | **有**：服务端返回 `expiration`，`AliyunDownloadTarget.permanent` 区分永久/临时 | `aliyun_pan.dart:45/56/60/70`、`:650/656` |
| 请求头 | API 用 `kAliyunWebHeaders`（`Referer: https://www.alipan.com/` + 桌面 UA）；播放直链**由 PlayerView 直连**，未把这些头带进播放器 | `aliyun_pan.dart:103-106` |
| Range 能力 | 与其它直链同一套探测（`Range: bytes=0-1`）；阿里 CDN 一般支持 206，但本轮未在真机取到可播直链 | `catvod_repository.dart:1043` |
| 播放器接入 | `aliyun_view.dart:440` 直接把 `target.url` 交给 `PlayerView(siteKey:'aliyun', episodeId: url)`；`player()` 对 `http(s)` 开头的 id 走 `_directMediaContent` 快路径 | `lib/catvod/catvod_repository.dart` `_directMediaContent`、`_finalizePlayback` |
| 真实播放验证 | **未验证**：本机没有可用阿里账号与可播文件 | 同上阻塞项 |

未做：把 `kAliyunWebHeaders` 通过本地代理带进播放（现在只用于 API 调用）。

## 3. UC 网盘（BLOCKED）

- 只有**链接识别**：`lib/catvod/cloud_drive.dart:62 kindOf` 把 `drive.uc.cn` 归为 `uc`，`:108 kinds` 列表含 `uc`，`:118` 预留了 `cloud_drive_uc_credential` 键。
- 没有：授权流程、登录态识别、任何官方 API 调用、下载地址解析、播放器接入。
- 阻塞原因：UC 网盘没有公开、稳定、可长期使用的开放授权接口；现有第三方实现来自内置网页协议，属于易变且不可验证的路径。**不伪造登录状态、不造空壳页面。**

## 4. 百度网盘（BLOCKED）

- 只有**链接识别与日志**：`lib/catvod/catvod_repository.dart:645`（`lower.contains('baidu.com')` 判为网盘类）、`lib/config/subscription_crawl.dart:523` 域名表、`android/.../CatVodEngine.java:1014` 正则含 `pan\\.baidu\\.com/s/`、`PanLogSelfTest` 只验证脱敏日志。
- 没有：授权、登录态、API 调用、下载地址、播放器接入。
- 阻塞原因：百度网盘开放平台需要企业资质与审核，个人侧只有网页/客户端私有协议；在没有真实授权与真实媒体地址前，只能标 BLOCKED。

## 5. 与 138 条矩阵的对应

- 2.10-2 二维码登录：**只有底层 → 已接线**（本轮 P0，单测 8 条），真机扫码未验证 → 仍 **PARTIAL**。
- 2.10-5 云盘流播放 / 2.10-7 直链·Range·反代 / 2.10-8 Cookie·Authorization 透传：仍 **待验证**（无真实起播）。
- 新增两家（UC / 百度）= 138 条矩阵 2.10 域内「未接入」，本轮确认 **BLOCKED** 而非「部分实现」。
