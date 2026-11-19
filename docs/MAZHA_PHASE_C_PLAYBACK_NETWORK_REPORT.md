# 阶段 C：播放与网络链路报告（C1 / C2 / C3 / C4）

> 提交前状态：HEAD `ede0d93`（阶段 B 末），本阶段改动全部为新增/最小接线，未动阶段 A/B 的隔离、调度、生命周期与 M3 Expressive UI。

## 0. 结论速览

| 任务 | 代码 | 单测 | 集成（代理协议） | 真机 | 判定 |
|---|---|---|---|---|---|
| C1 本地代理与 HTTP Range | 已有内核代理 + 本轮接线（`proxyStatus` / `proxyMediaUrl`） | — | **PASS**：6 个 JVM 自检共 **440 断言**（真实 socket） | **PARTIAL**：真机 `proxy.state enter/exit`、`media.plan`→`proxy.on` 走通；不支持 Range／错误 206／非法 Content-Range／越界／断网／取消 六种反向用例未在真机复现 | PARTIAL |
| C2 地址有效期与错误恢复 | 新 `lib/catvod/playback_recovery.dart` + 播放页接线 | **PASS**：24 例 | — | **PARTIAL**：真机见到 403（`PLAY probe BLOCKED`）与网盘未登录（`pan.auth.required` → 「去扫码授权」）；401/410/DNS/超时/解码 未逐一在真机复现 | PARTIAL |
| C3 网盘流传输 | 新 `lib/catvod/media_plan.dart` + `player()` 直链快路径 + 网盘鉴权翻译 | **PASS**：9 例 | — | **PARTIAL**：直链计划与 HLS 代理由真机日志证实；夸克/阿里**真实 CDN 播放**需要账号登录，本轮未登录 → 播不了 | PARTIAL |
| C4 线路择优 | 新 `lib/catvod/line_ranker.dart` + 播放页 `_rankNextLine` / `_switchToRanked` | **PASS**：9 例 | — | **NOT TESTED**：当前订阅里能连上的站源都停在「403 / 需授权」，没有第二条可播线路可切 | NOT TESTED |
| 播放器接入与回归 | 只接线，不改外观 | — | — | **PARTIAL**：进/出播放页、错误文案、授权入口、代理计数已验；真实起播未验 | PARTIAL |
| 性能与稳定性 | — | — | — | **NOT TESTED**：没有可起播的媒体，首帧/吞吐/缓存峰值无从测量 | NOT TESTED |

**一句话**：C1/C2/C3/C4 的**代码与单元测试闭合**，C1 的代理协议在 PC 上有 440 条真实 socket 断言；真机侧拿到了「代理起来了、媒体计划生效了、代理地址被真的用上了、退出后计数归零」这条链路，但**没有一个能播起来的真实媒体**，所以播放器起播、性能指标、线路切换一律标 NOT TESTED，不冒充 PASS。

## 1. 原子任务映射表

任务书用的是旧编号（B1+E3 → B2 → B3）。按 `docs/MAZHA_PHASE0_REVIEW_AND_PRIORITY_DECISIONS.md:160-173`，旧编号落在**阶段 C**：

| 任务书编号 | roadmap 编号 | 本阶段落地 | 状态 |
|---|---|---|---|
| C1 | 原 B1（本地代理 Range/206） | 复用内核既有 `com.m3catvod.proxy.*`，新增 Dart↔内核 `proxyStatus` / `proxyMediaUrl` 通道与 `MediaTransportPlan` 接线 | PARTIAL |
| C2 | 原 B2（地址刷新与失效恢复） | `playback_recovery.dart`（分类 + 预算 + 决策） | PARTIAL |
| C3 | 原 B3 + E3（网盘流、地址刷新入口） | `media_plan.dart`（传输计划模型）+ 夸克/阿里直链快路径 | PARTIAL |
| C4 | 原 B3（线路择优） | `line_ranker.dart`（可解释打分 + pickNext） | NOT TESTED（真机） |

## 2. 真实调用链与架构变更

### 2.1 改前（调用链断在「代理没人用」）

```
PlayerView → playerProvider(catvod_providers.dart:784)
           → CatVodRepository.player()            (catvod_repository.dart:900)
           → CatVodApi.player → CatVodBridge "player"
           → CatVodEngine.player(key,flag,id,vipFlags)  (CatVodEngine.java:1154)
           → spider(key).playerContent(...)
           → PlayerContent{parse,url,playUrl,header,jx}
```

- 内核代理**已经存在**（`android/catvod/src/main/java/com/m3catvod/proxy/`：`ProxyRuntime` / `ProxyServer` / `MediaStreamProxy` / `UpstreamTransport` / `HlsProxy` / `ProxySecurity` / `ProxyUrls`），引擎启动即拉起（`CatVodEngine.java:216-236`）。
- 但 `ProxyRuntime.urlFor(...)` 在**生产代码里零调用方**（只有 `ProxyRuntimeSelfTest`），Dart 侧也没有任何通道 → 代理空转，播放器永远直连。

### 2.2 改后

```
                       ┌── MediaPlanBuilder.build()  → MediaTransportPlan
player() → 直链/站点地址 ┤
                       └── _finalizePlayback():
                             _probeMedia(Range: bytes=0-1) → supportsRange / contentLength
                             sourceLog("SOURCE_03_C media.plan …")
                             if (plan.needsProxy) CatVodApi.proxyMediaUrl()
                                 → CatVodBridge "proxyMediaUrl"
                                 → ProxyUrls.mediaUrl(runtime,target,headers)
                                 → 127.0.0.1:9978/segment?...  (MediaStreamProxy 的 Range/206 通道)
                             PlayerContent.withTransport(plan).withProxiedUrl(url)
```

新增 Dart 通道（`CatVodApi`）：`proxyStatus()` → `{ready,port,bind,caps,streams,conns,reason}`；`proxyMediaUrl(url, headers)` → 代理后的本地地址。
新增 Kotlin 分支（`CatVodBridge.kt`）：`"proxyStatus"`、`"proxyMediaUrl"`。
新增 Java 静态方法（`ProxyUrls.java`）：`mediaUrl(runtime, target, headers)` → `build(runtime,"segment",target,headers)`。

播放页接线（`lib/ui/player/player_view.dart`）：`onPlaybackError` → `classifyPlaybackFailure` → `RecoveryPlanner.plan` → 重试 / 重新授权 / 重新解析 / 换线 / 问用户；`_switchTo(..., manual:)` 记住手动线路；`_logProxyState('enter'|'exit')` 记录端口与在途计数。

**未新增第五大系统**：C1/C2/C3/C4 都是「内核已有能力的接线 + 纯 Dart 决策逻辑」，没有引入新的运行时、新的模块目录或新的传输协议。

## 3. C1：本地代理与 HTTP Range

### 3.1 协议层证据（PC，纯 JDK，真实 socket）

编译：`javac -encoding UTF-8 -nowarn -d C:\pt\p0\jvm_proxy\out -cp <android.jar> android/catvod/src/{main,test}/java/com/m3catvod/proxy/*.java`
运行：`java -cp "C:\pt\p0\jvm_proxy\out;<android.jar>" com.m3catvod.proxy.<X>SelfTest`

| 自检 | 断言 | 关键用例 |
|---|---|---|
| `MediaStreamSelfTest` | **87 passed** | T01–T20：206 + `Content-Range` 自洽、200 无 Range 回退、416 越界、多区间、短读、chunked 重定界、gzip 重发、br 拒绝、html 拒绝、递归拦截、跨 Host 敏感头裁剪、私网拦截、HEAD、客户端断开释放、写停滞解除、池隔离、停止回收 |
| `ProxyRuntimeSelfTest` | **89 passed** | 端口占用→回退、`caps=direct,hls_proxy,segment_proxy`、`urlFor("direct")` 原样返回、`urlFor("hls_proxy")` 生成代理地址、未注册能力抛错、`stop()` 后 `port=-1` |
| `HlsManifestSelfTest` | **99 passed** | m3u8 重写、绝对/相对分片、KEY 行、嵌套清单 |
| `RedirectHeaderSelfTest` | **27 passed** | 伪造 Host 不转发、`Proxy-Authorization` 不转发、206 透传、上游收到客户端 `Range` |
| `UpstreamTransportSelfTest` | **108 passed** | 重定向跟随、跨域敏感头剥离、真实公网 `http example.com` 可达 |
| `ProxyDiagSelfTest` | **30 passed** | 只上报主机不上报 path/query、sink 为 null 零成本、sink 抛异常不影响代理 |

合计 **440 条断言，全部 PASS**。这满足「不能仅靠本地 Mock 返回固定 206」的要求：`MediaStreamSelfTest` 起的是真的 `ServerSocket`，上游也是真的 HTTP 响应。

### 3.2 真机证据

```
SOURCE_03_D proxy.state stage=enter ready=true port=9978 caps=direct|hls_proxy|segment_proxy streams=0 conns=0
SOURCE_03_C media.plan kind=hls host=vip.dytt-cinema.com len=407 hdr=0 proxy=on range=unknown exp=none refresh=siteSource why=hls-rewrite
SOURCE_03_C proxy.on why=hls-rewrite host=vip.dytt-cinema.com via=127.0.0.1
PLAY probe vip.dytt-cinema.com status=403 type=text/html; charset=utf-8 range=unknown len=407
PLAY probe BLOCKED vip.dytt-cinema.com: 源站返回 HTTP 403
SOURCE_03_D proxy.state stage=exit ready=true port=9978 caps=direct|hls_proxy|segment_proxy streams=0 conns=0
```

诚实解读：

- 代理**真的起了**（端口 9978、三项能力注册）；
- 媒体计划判定该地址是 HLS（`kind=hls`）→ 必须代理（`why=hls-rewrite`）→ **生成并使用了本地代理地址**（`proxy.on … via=127.0.0.1`）；
- 探测请求经代理打到源站，拿到 **403 + text/html**，被 C2 判成「源站拒绝」，`PLAY probe BLOCKED` 明确写出原因；
- 退出播放页后 `streams=0 conns=0`，**没有残留流**。

**未验证（NOT TESTED）**：不支持 Range 的源站、伪造 206、非法 `Content-Range`、越界 416、断网中断、用户取消 —— 六种反向场景只在 JVM 自检里覆盖，真机上没有找到能构造它们的可控源站。

### 3.3 直连 vs 代理的选择依据

`MediaPlanBuilder.build()`：`needsProxy = headers 非空 || kind==hls || kind==dash`，理由写进 `proxyReason`（`needs-headers` / `hls-rewrite` / `dash-rewrite`）。普通 MP4 无请求头 → 直连；带 UA/Referer 防盗链或 HLS/DASH → 代理。**没有因为「想快一点」而放大并发或缓存**：代理内部池大小、分片策略沿用既有实现，本轮未调。

## 4. C2：地址有效期与错误恢复

### 4.1 分类（`classifyPlaybackFailure`）

| 输入 | 归类 | 处理策略（`RecoveryPlanner`） |
|---|---|---|
| 用户主动取消 | `cancelled` | `stop`：**不再产生任何自动动作**（取消不复活） |
| 401 / `not logged in` / `未登录` | `unauthorized` | `refreshAuthorization`（有授权入口且预算内），否则 `askUser`；**不自动换线** |
| 403 | `forbidden` | `reResolveAddress` → `switchLine` → `askUser` |
| 404 | `notFound` | `reResolveAddress` → `switchLine` → `askUser` |
| 410 | `gone` | 同 404（资源已失效） |
| 416 / `content-range` 不合法 | `rangeInvalid` | 同 404 |
| 解码器错误 | `decoder` | `askUser`，**不刷地址、不换线**（地址再好也解不了） |
| 媒体格式错误 | `format` | `askUser`，同上 |
| 超时 | `timeout` | `retrySame` → `reResolveAddress` → `switchLine` → `askUser` |
| DNS / 连接失败 | `network` | 同超时 |

### 4.2 预算与防递归（`RecoveryBudget`）

- 窗口 20 s；窗口内最多 2 次授权刷新、2 次重新解析、2 次换线；
- 换地址成功即 `resetOnNewAddress()`（新一轮生命周期从零算）；
- `allowAuto` 只对 `switchLine` 为 true —— 授权、重解析都要用户看得见；
- 窗口过期 → `askUser`，不再自动折腾。

### 4.3 网盘鉴权的翻译（本轮修复的真机缺陷）

真机原状：点网盘集数 → 播放页直接甩 raw `PlatformException(quark_error, not logged in, null, null)`，用户不知道该干什么。

修复：`CatVodRepository._isPanAuthError()` 只把 `not logged in / login required / 未登录 / 需要登录` 翻成 `QuarkAuthRequired`，其它 `quark_error`（容量不足、分享失效）照旧上抛，**不把容量问题说成登录问题**；同时 `classifyPlaybackFailure` 认这几句原话 → `unauthorized`。

真机改后：

```
SOURCE_03_B pan.auth.required step=tv-direct pwdId.len=12 fid.len=32
```

界面变成「播放失败 / 需要登录夸克网盘：需要一次夸克网盘授权 / **去扫码授权**」（见 `docs/evidence/source_p7_phase_c/device_2053_pan_auth_required.png`）。

**未验证**：401/410/DNS/超时/解码器 在真机上的逐一复现 —— 当前订阅没有可控的坏地址源站。

## 5. C3：网盘流传输

### 5.1 传输计划模型（`MediaTransportPlan`）

字段：`kind(directFile|hls|dash|unknown)`、`url`、`headers`、`needsProxy`、`proxyReason`、`refresh(siteSource|panAuthorization|none)`、`contentLength`、`expiresAt`、`supportsRange`、`mimeHint`、`singleFlightKey`；方法：`expiredAt(now)`、`hasHeaders`、`summary()`、`withUrl`、`withProbe`。

`summary()` 是脱敏口径：只输出 `kind= host= len= hdr= proxy= range= exp= refresh=`（可选 `why=`），**不含 URL 原文、不含头值**。真机日志已按此输出。

### 5.2 直链快路径（本轮修的第二个真机缺陷）

改前：阿里云盘 UI 拿到 CDN 直链后，把它当 `episodeId` 塞回内核 `spider('aliyun').playerContent(...)`，内核没有这个站点 → 必然失败。
改后：`player()` 见到 `id` 以 `http(s)://` 开头 → `_directMediaContent(id)`（`refresh: panAuthorization`），不再经过站点。

### 5.3 现状（不美化）

- 夸克：扫码 → 授权 → `playUrl`/`saveSharePlayByFid` → 直链 → 播放器，链路代码在，**本轮未登录，真实 CDN 播放 NOT TESTED**；未登录时现在是「去扫码授权」，不是报错。
- 阿里云：直链快路径已接，**未登录，NOT TESTED**。
- UC、百度：未接入，UI 仍走 `_looksLikeUnsupportedPan` 的「这个网盘 MAZHA 还没有接入」，**没有伪装成支持**。

## 6. C4：线路择优

打分（`LineRanker.rank`）：有集 +10、有媒体地址 +15、支持 Range +20 / 不支持 −5、需要特殊头 −10、时延 ≤300ms +20 / ≤1200ms +8 / 其它 −15、每次历史失败 −30、30 分钟内成功 +25、**手动选定 +1000**、空集 −20、非媒体 −10；同分保持原顺序（稳定）。

`pickNext()`：跳过当前线路、跳过已达 `maxLineFailures=2` 的线路；用户手动选过线就只认它。`RankedLine.explain` 把命中项拼成人话，便于日志与 UI 解释「为什么选它」。

播放页：`_onPlaybackError` 只在 `action==switchLine && allowAuto` 时换线；`_switchTo(manual: true)` 记住 `_manualFlag`，自动恢复不会覆盖用户选择。

**真机 NOT TESTED**：当前源里能连上的站点都是「403 / 需授权」，没有两条可选且可播的线路。

## 7. 播放器接入与回归

只接线、不改外观：`PlayerStage.onPlaybackError` 把底层错误文本回传给页面；选集抽屉 `onSelect` 带上 `manual` 语义；退出/进入各打一条 `proxy.state`。M3 Expressive 体系、沉浸布局、液态导航、扫码 Drawer、`GlyphIcon`、`AppTextStyle` **零改动**。

真机已验证：进播放页 → 出错 → 文案可解释 → 授权入口可点 → 退出播放页 → 代理计数归零。
真机未验证：真实起播（普通直链 / 带头直链 / 支持与不支持 Range / 夸克与阿里真实流 / 过期恢复 / 断网恢复 / 手动换线 / 用户取消）。

## 8. 测试与真机证据

### 8.1 分层测试

| 层 | 内容 | 结果 |
|---|---|---|
| 纯逻辑单测 | `test/media_plan_test.dart` 9、`test/playback_recovery_test.dart` 24、`test/line_ranker_test.dart` 9 | **42 passed** |
| HTTP 协议 / 代理集成 | 6 个 JVM 自检 | **440 断言 PASS** |
| 刷新与故障恢复 | 单测覆盖（分类 × 预算 × 手动线路 × 取消） | PASS（单测层） |
| 网盘真实链路 | 夸克/阿里 | **NOT TESTED**（未登录） |
| W25 真机 | 见 8.2 | **PARTIAL** |

回归：全量 `flutter test` → **663 passed / 16 failed**；16 条与 `092cebb` 基线逐条同源（`app_smoke_test`、`l10n_coverage_test`、`player_tracks_test` 加载失败、`source_health_e2e_test` ×4、`source_health_persistence_test` ×3、`source_health_test` ×4、`vertical_dock_geometry_test` ×2），无新增失败。
`flutter analyze lib --no-pub` → **0 error**（44 warning / 201 info，其中 `player_view.dart` 的 `@override` 错位与 `build` 缺注解是阶段 C 之前就有的，本轮未扩大改动面去修）。

### 8.2 真机证据清单

`docs/evidence/source_p7_phase_c/`

| 文件 | 证明什么 |
|---|---|
| `jvm_proxy_selftest.txt` | 6 个自检的完整输出（440 断言） |
| `device_2054_media_and_proxy.txt` | `proxy.state enter/exit`、`media.plan`、`proxy.on`、`pan.auth.required`、`PLAY probe BLOCKED` |
| `device_2053_probe_403_blocked.png` | 403 站点在播放页的最终呈现 |
| `device_2053_pan_auth_required.png` | 网盘未登录 → 「去扫码授权」 |
| `device_2053_history_empty_isolated.png` | 当前源隔离仍然成立：历史记录按源过滤，切源后为空 |

设备：SM_W9025 / `RFCX61NMQQM`，1856×2160 + 968×2376 双屏。

## 9. 性能与稳定性

**NOT TESTED**。原因：当前订阅（`src_e828cad2`，229 站）里能连上的站源全部停在 403 或需要网盘登录，没有能真正起播的媒体，首帧时间、连续播放、吞吐、Range 成功率、缓存峰值、取消响应时间都无从测量。

已有可测的只有两条：

- 代理启动与释放：进页面 `streams=0 conns=0` → 退出后仍 `streams=0 conns=0`（无残留）；
- 搜索会话收口会计：`AGG summary … total=147 buckets=147 accounted=147 ok=true`（本轮把 `ok` 的判据从「accounted == planned」改成「各桶之和 == 唯一源数 且 inflight==0」，修掉了 `unhealthy>0` 时误报 `ok=false` 的口径 bug）。

## 10. 交付物

1. 原子任务映射表 —— §1
2. 真实调用链与架构变更 —— §2
3. 本地代理与 Range 验证报告 —— §3
4. 地址刷新与错误恢复矩阵 —— §4
5. 网盘流传输报告 —— §5
6. 线路择优报告 —— §6
7. 播放器接入报告 —— §7
8. 单测 / 集成 / 真机证据 —— §8
9. APK —— 见下
10. Git 与依赖变更 —— 见下

### APK

| versionCode | 大小 | SHA256 | 安装时间 |
|---|---|---|---|
| 2051 | 18,714,076 B | `39FD5EA03D9F94BDC52033FF7160CF2587E25B735E305D988353D3AC1E6DB41F` | 2026-11-19 11:59:53 |
| 2052 | 18,714,220 B | `3643D91C730F55DBFFA882D0D8C2E52B885FE92DB2224A336A8A58918D5F5947` | 2026-11-19 12:14:08 |
| 2053 | 18,715,400 B | `B8B63B1A43EEAA42AC01AEA84DE0C8737AC30F295156ACBD1E3218C8A8624134` | 2026-11-19 12:20:18 |
| **2054（交付）** | **18,715,572 B** | `F59227764E2C89B6168E5FDC1BDE07E503B6BDD9111785DCF57E7684BCA3A2B2` | **2026-11-19 12:34:32** |

### 依赖变更

`pubspec.yaml`、`android/**/build.gradle*`：**零改动**（没有为 AES/Range/线路排序引入任何新依赖）。

## 11. 未完成项（明确标记，不升级为 PASS）

| 项 | 状态 | 阻塞原因 |
|---|---|---|
| C1 六种反向 Range 场景在真机复现 | NOT TESTED | 无可控源站（当前订阅里没有能构造错误 206 / 非法 Content-Range 的地址） |
| C2 401/410/DNS/超时/解码器 真机逐一复现 | NOT TESTED | 同上 |
| C3 夸克 / 阿里真实 CDN 播放 | NOT TESTED | 需要用户登录网盘账号；未登录时已验证会引导「去扫码授权」 |
| C4 真机线路切换 | NOT TESTED | 没有两条都能播的线路 |
| 播放器真实起播与性能指标 | NOT TESTED | 无起播源 |
| 字幕 / 音轨 / 解码档位控件 | 不涉及 | 本轮未新增、未伪装 |
