# SOURCE-P2-08 播放链路可观测性最小化设计与实施规划（只读）

- 任务：MAZHA — SOURCE-P2-08 / 播放链路可观测性最小化设计与实施规划
- 性质：**只读设计**。本轮生产代码零改动、未构建 APK、未安装 APK。
- 基线：`HEAD=429b780`（P2-07 审计提交）· `7935ad3`（F1 代码）· `d639a36`（F1 文档）· `87466b4` · `02a1390`
- 设备：SM-W9025 / Android 15 / `versionName=0.1.0` / `lastUpdateTime=2026-11-11 11:09:27`
- APK：`17,069,663 B / 6CA5FEDFCB4870AEEE5C183DCE4AD3BAFEF79465647E38CEFB6B549BFE844BCB`
- 证据目录：`docs/evidence/source_p2_08/`

---

## 1. 现有播放链路图（真实入口/出口 + 现有日志）

链路（用户点击海报算起，到真实起播/失败）：

```
用户选源(结果页 chip) → 详情 detail → 选集/线路 → PlayerPage(会话)
   → playerProvider → CatVodRepository.player → 内核 playerContent（Kotlin）
   → media type 判定 / parse 嗅探 → 播放 URL
   → PlayerFacade(VideoPlayerController, formatHint) → Media3
   → 本地代理(9978)：/proxy?do=m3u8 → /proxy?do=segment → 上游分片
   → 起播 / Source error / 释放
```

| # | 阶段 | 入口（文件:行） | 出口 | 现有诊断 | release 可见性 | 缺口 |
|---|---|---|---|---|---|---|
| 1 | 选源 | `lib/ui/search/search_view.dart` chip → `PlayerQuery` | 进入详情 | `ROUTE`/`AGG` 文本 | logcat | 无 `sid`，与后续不关联 |
| 2 | 详情 | `lib/catvod/catvod_repository.dart:278` `_dispatch(siteKey,'DETAIL')` | `VodDetail` | `SOURCE_03_B site.detail site=` | **仅文件** | 无耗时/集数/线路数 |
| 3 | 取播放地址 | `catvod_repository.dart:784-834` `player()` | `PlayerContent` | `SOURCE_03_B media.resolve site= flag= parse= hdr= url.host= url.len=`（:801-805）；`header.extract keys=`（:806-809）；`media.sniff`（:820-824） | **仅文件** | **无媒体类型**、无 HTTP 状态、无 sid |
| 4 | 原生取 URL | `android/.../CatVodEngine.java:983-1014` `player()` | JSON 字符串 | `Log.i(TAG,"player[key] flag= id="+id)`（:985）、`-> 300B: <前 300 字符>`（:992） | **logcat（且泄露 URL）** | 泄露 `id`（常为整条 m3u8 URL）与响应前 300 字节 |
| 5 | 可播性探测 | `catvod_repository.dart:840-875` `_probePlayable` | 放行/阻断 | `PLAY probe host status= type=`（:864）、`BLOCKED`（:867/869）、`skip`（:873） | logcat | 只探一次、不区分类别；异常一律放行 |
| 6 | URL 回填 | `lib/providers/catvod_providers.dart:485-515` `playerProvider` | `PlayerContent` | `PLAYER flag= url.len= jx= parse=`（:495-498）、`AGG playback sid= level=`（:508-511） | logcat | 无类型/主机；`sid` 是站点不是会话 |
| 7 | 播放页会话 | `lib/ui/player/player_view.dart:170-187` | `PlayerStage` | `PLAYER page create site= flag= vod.len= ep.len= id.len=`、`dispose` | logcat | `_sessionEpoch` 只内部用，未对外输出 |
| 8 | 播放器初始化 | `lib/ui/player/controller/player_facade.dart:134-167` | `initialize()` 完成 | `SOURCE_03_B header.datasource n= keys= host= hint=`（:142-146）、`media3.prepare ok/failed`（:151-157） | **仅文件** | 无 HTTP 状态、无 list 类型、无 HLS 阶段 |
| 9 | 阶段变化 | `lib/ui/player/widgets/player_stage.dart:257-315` | 起播/结束 | `PLAYER init ok dur= size=`（:260）、`PLAYER init failed`（:280）、`PLAYER phase a -> b err=`（:304）、`media3.ready`（:306-309）、`media3.position`（:362） | logcat / 文件 | 无 `sid`；`err` 只给平台文案 |
| 10 | HLS 清单 | `android/.../proxy/HlsProxy.java:101` | 重写后的清单 | `PROXY hls status= in= out= base= manifest= segment= skipped= already= ms=` | logcat（`System.out`） | 只有 host，无 sid、无 variant/master 区分标记 |
| 11 | 分片 | `android/.../proxy/MediaStreamProxy.java:141/186/287/325` | 流式分片 | `PROXY media upstream status=…`、`status= len= framing= ct= enc_retry=`、`416`、`enc_stream=gzip` | logcat（`System.out`） | 无 sid、无 Range 命中率统计 |
| 12 | 分片完成 | `android/.../proxy/ProxyServer.java:428` | 连接关闭 | `PROXY stream done do= written= declared= violation=` | logcat（`System.out`） | 同上 |
| 13 | 释放 | `player_view.dart:181-186` `dispose()` | 会话结束 | `PLAYER page dispose` | logcat | 无「释放了几条流」的闭环 |

**结论**：链路每一段都有日志，但**分属 4 个互不关联的通道**（Dart `debugPrint` → logcat；`sourceLog` → 文件；Java `System.out` → logcat；Java `Log.i(M3CatVod)` → logcat），且**没有任何一段带会话标识**，因此无法把「这一次点击」的 13 个阶段拼成一条链。

---

## 2. Release 日志缺失原因（纠正 P2-07 的表述）

P2-07 报告把 43 站停在 E0 归因于「release 被剥离 debugPrint」。**本轮实测证明这个表述不准确**，需要按通道分别说明：

| 通道 | release 行为 | 实测证据 |
|---|---|---|
| Dart `debugPrint` | **可用**，进 logcat（tag `flutter`） | `PLAYER init ok dur=0:33:05.273`、`AGG summary sid=1 …`、`PLAYER flag=FF有广 url.len=326` 均在 release APK 的 logcat 中出现 |
| `sourceLog()`（`lib/diag/diag_log.dart:31`） | **可用，但只写文件**，不进 logcat | 设备 `/storage/emulated/0/Android/data/com.m3catvod/files/source_03_b.log`：326,267 B / **3,259 行**，最后写入 2026-11-11 11:56 |
| Java `System.out`（代理） | 可用，进 logcat | `PROXY hls status=200 in=97 out=408 …` |
| Java `Log.i("M3CatVod")` | 可用，进 logcat | `player[视界] flag=… id=<整条 URL>` |

因此 43 站 E0 的**真实原因**是四条叠加（有计数，见 §3）：

1. **上游没走到 player 阶段**：37 站 `player = NOT_APPLICABLE`（探针前置阶段就失败/超时），2 站 `FAIL`，1 站 `NOT_TESTED`（糯米实例化失败）。不是日志问题，是站源本身到不了那一步。
2. **P2-07 从未取用 `source_03_b.log`**：这份文件里本轮已有 `media.resolve=44`、`media3.prepare ok=63`、`media3.ready=91`、`media3.prepare failed=26`、`media.sniff=23`、`player.reparse=7`（见 `p08_diag_stage_counts.txt`），只是没有文档化流程去拉它。
3. **关键字段从来没被记录**：没有媒体类型（mp4/HLS/other）、没有清单层级（master/variant/segment）、没有 HTTP 状态码、没有会话标识。即使拿到日志，也无法判定「这条线路是 HLS 还是 MP4」「清单拉到了没有」。
4. **聚合白名单只覆盖 8–10 站**：`kAggregateFirstBatch` 12 键中 `新6V`/`AiDj` 质量隔离，其余 38 站只能在「换源/分站浏览」里手动点到，自动化覆盖天然稀疏。

附带发现（隐私，必须在实施时一并处理）：`CatVodEngine.java:985` 把 `id`（通常是整条播放 URL，含 `?hash=`/`?sign=`）直接写进 logcat，`:992` 还把 `playerContent` JSON 前 300 字符打出来（含 `url`）。历史证据：`docs/evidence/source_p2_08/p08_native_player_log_leak.txt`（6 条真实抓取，例如 `player[<site>] flag=<line> id=<URL:scheme=https host=… ext=m3u8 len=NN>`）。

---

## 3. 48 / 47 与 `tested=48` 的口径

| 数字 | 来源 | 含义 |
|---|---|---|
| **48** | 配置 JSON `sites` 数组长度；`CatVodRepository.setConfig` 把**完整 48 站**交给内核（`_toKernelJson(config)`），Dart 侧的「停用」只是本地覆盖 | 配置里存在的站点数 |
| **47** | `fingerprintOf(config, disabledSites: {'seed'})` → `enabled_sites=47`，与设备 `AGG config ver=fp2:caa8f739…9032d8ac…` 逐字一致 | 用户本机启用的站点数（仅 `seed` 被停用） |
| **tested=48** | `CatVodEngine.probeSites()` 遍历内核 `sites` 映射（= 配置全集），**不看启用标记** | 探针测试的站点数 |
| **6 / 0** | 同配置 `lives=6`、`parses=0` | 直播源 6 个，解析器 0 个 |
| **336 条 PROBE** | 48 站 × 最多 7 阶段（instantiate/init/home/category/search/detail/player），非每站都跑满 | 探针记录行数，不是站点数 |

计数纪律：**站点数只数站，不数阶段行**；「探针 PASS 23」是 home 阶段口径，**不得**写成「23 站可播放」。本轮 48 站阶段分布（`p08_probe_stage_matrix.csv`）：

| 阶段 | PASS | PARTIAL | BLOCKED | FAIL | NOT_APPLICABLE | NOT_TESTED |
|---|---|---|---|---|---|---|
| home | 23 | 10 | 11 | 3 | 0 | 1 |
| search | 3 | 8 | 0 | 3 | 33 | 1 |
| detail | 9 | 1 | 0 | 2 | 35 | 1 |
| player | 0 | 8 | 0 | 2 | 37 | 1 |

`PLAY_URL_RETURNED=true` 仅 4 站：`视界`、`dr_兔小贝`、`新6V`、`AiDj`。

---

## 4. 五个基线站的历史证据版本映射

| 站点 | 当前等级 | 证据来源（本轮 P2-07，APK `6CA5FEDF…`） | 历史证据（版本不同，仅作参考） |
|---|---|---|---|
| 视界 | **E4** | master 97 B → variant 27,002 B / 496 分片 → TS 851,452 B → `PLAYER init ok 1920×1080`，连续 5 min+、拖动续播 | B2-2a（`BA397143…`）同链路；B2-1（`1EC14751…`）master→variant→501；3-1/3-2（`8AEEE68D…`）仅到失败 |
| 光影 | **E3** | master 560,196 B 实为 media playlist、3,374 个跨 Host 绝对 `.ts`、分片 `206` + `video/mp2t` + `0x47` | B2-2a 曾起播（`BA397143…` 期间），本 APK 未重新起播，故不升 E4 |
| 玩偶 | **E4** | TS 分片 328 KB–2.1 MB 经代理（`ct=video/mp2t`）起播 | 2.1 阶段（`966b2a66…`）已有播放记录；另一部片 `Source error`（依赖网盘/授权） |
| 海绵 | **E4** | `url.len=0` → 网盘直链 `dl-c-zb-u.drive.quark.cn`，3840×2160 / 32:59 起播 | 2.1 段同源 |
| Dm84 | **E4** | MP4 直链 `206 video/mp4`，1920×1080 / 23:49.828 | B2-1、B2-2a、S1 三次独立复现 |

版本纪律：**E 级只在「当前 APK + 当前配置指纹」下有效**。上表「历史证据」列一律不作为当前结论，重新覆盖时每个站必须重打一次（§9）。

---

## 5. 统一播放诊断事件模型

### 5.1 存储与形态

- 文件：`/storage/emulated/0/Android/data/com.m3catvod/files/playback_diag.jsonl`（JSON Lines，一行一事件）
- 写入：复用 `diag_log.dart` 的**串行 Future 队列 + 单行原子写 + 失败静默**（`diag_log.dart:28-56`），不新起线程、不阻塞播放
- 轮转：1 MB × 2 代（`.1`），总上限 2 MB；另在内存保留最近 500 条供导出
- 保留：7 天或 2 MB，先到为准；`我的 → 播放诊断` 可手动清空

### 5.2 公共字段（每条事件都带）

| 字段 | 类型 | 说明 |
|---|---|---|
| `ts` | ISO8601 | 事件时间 |
| `sid` | 8 位 hex | 会话 id（`Random.secure()` 生成，**不含任何身份信息**），每次 `PlayerPage` 创建换新 |
| `ep` | int | 会话内的重建代数（`_sessionEpoch`），刷新/重试/重解析时 +1 |
| `evt` | string | 事件名（下表 13 个） |
| `site` | string | 站源 key（配置里的 `key`，不含 URL） |
| `flag` | string | 线路名（站源自带，如 `FF有广`） |
| `app` | string | `versionName+versionCode` |
| `cfg` | string | 配置指纹前 12 字符（`fp2:caa8f739`） |

### 5.3 事件与专属字段

| 事件 | 专属字段 | 触发点（拟） |
|---|---|---|
| `source_selected` | `vod_len`, `ep_count` | 结果页点海报（`search_view` → detail 路由） |
| `detail_started` | `id_kind`, `id_len` | `catvod_repository.dart:278` 入口 |
| `detail_completed` | `ok`, `ms`, `ep_count`, `flag_count` | detail 返回 |
| `player_started` | `ep_len` | `player_view.dart:173` |
| `player_url_returned` | `kind`(mp4/hls/dash/other), `scheme`, `host_domain`, `ext`, `qkeys`, `len` | `catvod_providers.dart:495` |
| `player_url_empty` | `parse`, `jx`, `ms` | 同上但 `url` 为空 |
| `media_type_detected` | `kind`, `by`(suffix/format_hint/probe_ct/player_parse), `ct_class` | `player_facade.dart:139`（`isHlsSourceUrl` 已有结论） |
| `hls_master_received` | `host_domain`, `bytes`, `variant_count` | `HlsProxy.java:101`（`manifest=1`） |
| `hls_variant_received` | `host_domain`, `bytes`, `segments`, `has_map`, `has_key`, `byterange` | 同上（`manifest=0`） |
| `hls_segment_received` | `host_domain`, `status`, `bytes`, `has_range`, `ct_class`, `ms` | `MediaStreamProxy.java:186` |
| `player_initialized` | `ms`, `dur_ms`, `w`, `h` | `player_stage.dart:260` |
| `playback_error` | `cls`(platform/timeout/http/decode/unknown), `code`, `msg_digest`, `stage` | `player_facade.dart:157`、`player_stage.dart:280` |
| `playback_released` | `reason`, `streams_open`, `ms` | `player_view.dart:182` + `ProxyRuntime.resourceSummary()` |

**关联限制（必须写进实现）**：代理侧（`PROXY hls/media`）**拿不到 `sid`** —— B1 URI 契约（`/proxy?do=m3u8|segment&url=&h=`）本轮冻结，不允许加 `sid` 参数；代理也不接收业务头。因此代理事件与 Dart 事件只能按 **`host_domain + 时间窗（±3 s）+ ep`** 近似归并，聚合事件里标 `corr=time`，**不得**当作精确会话链。精确关联留待后续单独评审（方案：给代理 URL 增加 `dsid` 参数并在 `ProxyServer.parseQuery` 白名单化，属 B1 契约变更）。

---

## 6. 脱敏与隐私策略

### 6.1 字段白名单（只允许写这些）

`ts, sid, ep, evt, site, flag, app, cfg` + 每事件表中列出的字段。**白名单之外的键一律不写**（实现上用 `allowedKeys` 常量集合，序列化时过滤）。

### 6.2 派生规则（不是截断，是换算）

| 原始输入 | 记录形式 | 规则 |
|---|---|---|
| `https://<sub>.<cdn-domain>/<path>/index.m3u8?sign=<sig>` | `host_domain=<cdn-domain>`, `ext=m3u8`, `qkeys=sign`, `len=NN` | 取 eTLD+1（去子域）、末段扩展名、**查询参数只留键名** |
| `quark://file/<fid>?pwd=…` | `scheme=quark`, `ext=-`, `qkeys=pwd` | 不落 `fid`、不落 `pwd` 值 |
| `Cookie: x=…; y=…` | `hdr_keys=cookie` | **只记头名**，永不记值 |
| 异常 `PlatformException(VideoError, Video player had error wx: Source error)` | `cls=platform`, `code=wx`, `msg_digest=Source error` | 只保留错误码与括号内短语，**先过 URL 正则清洗** |

### 6.3 禁止项（硬约束）

1. 不记 Cookie / Authorization / `Proxy-Authorization` / 网盘 token / 分享码 / 密钥。
2. 不记完整 URL、不记查询参数值、不记 `sign`/`hash`/`expires`。
3. 不记网盘账号、fid、pwd_id、二维码票据。
4. 异常堆栈入档前统一过 `redactText()`（去掉 `https?://\S+`、`\b[a-f0-9]{32,}\b`）。
5. 导出包只经**同一条 `redactText()`** 生成，不允许「另写一套导出逻辑」。
6. 诊断**只在本地**；不联网、不上传、不含设备唯一标识（`app`+`cfg` 已足够定位版本）。

### 6.4 启用与清理

- 默认**开启本地记录**（体积有上限、纯本地），设置里可关闭（关闭即停写，已有文件保留至清理）。
- 「清空诊断」按钮：删 `playback_diag.jsonl*`。
- 「导出诊断包」：用户主动触发 → zip{`events.jsonl`, `env.txt`} → 系统分享；包内 `env.txt` 只含 `app/cfg/device_model/android_version`。

---

## 7. 最小生产改动清单

原则：**只加事件，不改业务判定**；每处改动都不改变控制流与返回值。总计约 **+330 / −15 行**。

| 优先级 | 文件:行 | 改动 | 风险 |
|---|---|---|---|
| **P0** | `android/.../CatVodEngine.java:985` | `id=` 改为 `id_len=` + `id_kind`（`url/host/path/quark`）；不再打印原值 | 极低；纯日志 |
| **P0** | `android/.../CatVodEngine.java:992` | `-> 300B: <原文>` 改为 `-> N B parse=… url.kind=… url.len=…`（复用 §6.2 规则） | 极低；纯日志 |
| **P1** | `lib/diag/diag_log.dart`（新增 `diagEvent()`） | 白名单序列化 + `sid/ep` 注入 + `redactText()` + 轮转（1 MB×2） | 低；复用现有串行队列 |
| **P1** | `lib/catvod/catvod_repository.dart:801-809` | 追加 `player_url_returned`（`kind/ext/qkeys/host_domain`），保留原 `media.resolve` 文本 | 低；不改返回 |
| **P1** | `lib/providers/catvod_providers.dart:495-511` | 追加 `player_url_empty`（`parse/jx/ms`）与 `player_started` 计时 | 低 |
| **P1** | `lib/ui/player/player_view.dart:173-186` | 生成/注入 `sid`、`ep`；`playback_released(reason=dispose)` | 低；`sid` 只在页面态 |
| **P1** | `lib/ui/player/controller/player_facade.dart:139-159` | `media_type_detected`（by=format_hint）+ `playback_error(cls,code,digest)` | 低 |
| **P1** | `lib/ui/player/widgets/player_stage.dart:260/280` | `player_initialized`（dur/size/ms）与 `playback_error(stage=init)` | 低 |
| **P2** | `android/.../proxy/HlsProxy.java:101` | 追加 `variants=`、`master=` 布尔、`bytes=`，字段名与 Dart 对齐 | 低 |
| **P2** | `android/.../proxy/MediaStreamProxy.java:186`、`ProxyServer.java:428` | 追加 `has_range=`、`ct_class=`、`violation=` 已存在则复用 | 低 |
| **P2** | 设置页（我的→播放诊断） | 开关 + 清空 + 导出 | 中；新增 UI 但独立页 |

**明确不做**：不改 `sanitizeHeaders`/逐跳裁剪（F1 已闭环）、不改 `ProxyUrls`/URI 契约、不改双池与调度、不改健康度与白名单、不改 Media3 播放策略、不改站源配置、不引入第三方日志库、不加网络上报。

---

## 8. 自动化测试方案

| 层 | 用例 | 断言要点 |
|---|---|---|
| 单元 `test/diag_redaction_test.dart` | 14 例：m3u8 带 `?sign=`、TS 带 `?hash=`、quark 分享链接、IPv6、带端口 host、大写 scheme、无扩展名、超长 path、`%2F` 编码、空串、非 http(s)、异常文本内嵌 URL、32 位 hex、Cookie 头 | 输出**不含** `://`、`sign=`、`token=`、`cookie=` 值；`host_domain` 为 eTLD+1；`qkeys` 有序、只含键名 |
| 单元 `test/diag_event_test.dart` | 事件 schema、白名单过滤、`sid` 唯一性、`ep` 递增、轮转（写到 >1 MB 触发 `.1`）、关闭开关后零写入、写失败不影响调用方 | 字段集合等于白名单；关闭后文件长度不变 |
| 集成 `test/playback_diag_flow_test.dart` | 用 fake repository/facade 跑一次「成功」与一次「URL 为空」，断言事件序列 `player_started → player_url_returned → media_type_detected → player_initialized → playback_released`；失败路径 `→ player_url_empty` / `→ playback_error` | 顺序 + 必填字段 + 无重复 `released` |
| 反例 `test/diag_no_leak_test.dart` | 把真实 UA/Referer/Cookie 头与 3 条真实形态 URL 喂进事件构造器 | 序列化结果对 `Cookie|Authorization|sign=|hash=|pwd=` **零命中** |
| 回归 | `flutter test`（241 passed / 1 既有失败）、`flutter analyze lib`（168 issues / 0 error） | 与基线持平 |

---

## 9. 真机验收方案（48 站重新覆盖）

### 9.1 九级阶梯（每站独立计数，禁止跨级等同）

`L1 配置存在 → L2 可初始化 → L3 首页可用 → L4 搜索有结果 → L5 详情可取 → L6 player 返回 URL → L7 清单可取 → L8 分片可取 → L9 真机起播`

每站一行，字段：`site_key / L1..L9 / 失败阶段 / 失败分类 / 证据文件 / APK SHA / cfg / 时间`。
**L3 PASS 不代表能播；L6 有 URL 不代表清单可取；L9 必须有持续播放（≥60 s）与至少 3 个分片。**

### 9.2 覆盖流程

1. 冷启动 → 读 `playback_diag.jsonl` 的 `detail_*`/`player_*` 事件建立基线。
2. 用探针跑 L2–L5（现有 `probeSites` 已覆盖，字段改为从事件读取）。
3. 对 L6 命中站，用代理侧 `PROXY hls/media` 事件判定 L7/L8（`manifest=1/0`、`status=200`、`bytes>0`）。
4. 对 5 个基线站跑 L9：视界、光影、玩偶、海绵、Dm84（固定回归集，每轮必跑）。
5. 其余站按「可访问性优先」抽样到 L6，不再强求真机起播。

### 9.3 验收判据

- 48 站矩阵中 **L1=48**、**L2 ≥ 47**（糯米已知失败）、**L6 ≥ 4**、**L9 ≥ 4**；
- `playback_diag.jsonl` 拉回后扫描：**0 处** `://`、`sign=`、`cookie` 值；
- 事件链可复原：给定 `sid`，能看到该次播放的 13 类事件中至少 8 类。

---

## 10. 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| R1 写放大 | 播放时每 3–6 s 一条事件，长时间播放累积 | 串行队列 + 1 MB×2 轮转 + 只记状态变化（不记每次 position） | 关闭开关 / 还原提交 |
| R2 隐私回归 | 新字段带出 URL/凭据 | 单一入口 `diagEvent()` + 白名单 + 反例测试；代码评审必须过 §6.3 清单 | 立即还原该提交 |
| R3 关联错配 | 代理事件按时间窗归并可能串到相邻会话 | 事件标 `corr=time`；只用于统计，不做结论 | 去掉代理事件聚合 |
| R4 与既有日志重复 | `source_03_b.log` 与新文件并存，体积翻倍 | `source_03_b.log` 保持现状（P2 再说），新文件独立上限 2 MB | 删除新文件即可 |
| R5 release 差异 | 事件在 profile/release 行为不一致 | 事件走 `dart:io` 文件写（与 debugPrint 无关），不改 `kDebugMode` 分支 | 无需回滚 |
| R6 性能 | 同步 `writeAsStringSync` 阻塞 UI 隔离区 | 沿用现有队列但改为 `writeAsString`（异步）并在队列内顺序化 | 还原为同步实现 |

**回滚方案**：全部改动集中在 1 个 Dart 文件 + 6 处日志行 + 1 个设置入口，**不触碰任何业务分支**；回滚 = `git revert <commit>` 或把 `diagEvent()` 的实现改为空函数（一行开关），不影响播放。

---

## 附：本轮证据清单

| 文件 | 说明 |
|---|---|
| `p08_baseline.txt` | 基线（HEAD/祖先/APK SHA/设备） |
| `p08_device_diag_raw.log` | 设备 `source_03_b.log` 全量（3,259 行，326 KB） |
| `p08_diag_stage_counts.txt` | 该文件的阶段计数（`media.resolve=44`、`media3.ready=91`、`prepare failed=26` …） |
| `p08_probe_stage_matrix.csv` | 48 站四阶段 PASS/PARTIAL/BLOCKED/FAIL/NA/NOT_TESTED 分布 |
| `p08_code_anchors.txt` | 80 条代码锚点（文件:行 + 原行） |
| `p08_native_player_log_leak.txt` | 6 条真实抓取的 `player[…] id=<整条 URL>`（隐私问题证据） |

**本轮生产代码零改动**：`git status --porcelain` 仅含本报告与证据目录（报告提交后为空）。
