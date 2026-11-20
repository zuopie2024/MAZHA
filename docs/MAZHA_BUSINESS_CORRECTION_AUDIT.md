# MAZHA 业务方向纠偏审计（只读）

- 基线：`HEAD = bfb130a`（阶段 E 已提交的自动重试修复），工作区 clean
- 本轮性质：**只读审计**。未改任何业务代码、未改 UI、未改依赖、未重建播放器
- 复用前提：`docs/MAZHA_THREE_REFERENCE_COMPLETE_INVENTORY.md`（138 条总账）、`docs/MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md`（差距矩阵，提交 `0ba6a26`）、MarcoMovie 八份研究报告 — **本轮不重研、不重写**
- 证据根目录：设备日志 `C:\pt\p0\sub\logcat.txt`；订阅解析 `C:\pt\p0\sub\box_m.json`、`sites.tsv`、`probe.json`；真机截图 `docs/evidence/source_p7_phase_e/`

## §0 结论速览

1. **玩偶十步链路**：第 1–4 步（订阅 → 站点 → 搜索/详情 → 线路与选集）**已通**；第 5–6 步（网盘类型识别 → 自动二维码授权）**断开**；第 7–9 步（二维码、凭据保存、恢复原请求）**代码通 + 真机部分取证**；第 10 步（取播放地址 → 播放器首帧）**未验证**（缺账号）。
2. 断点集中在四处，且都属于**建模缺失**，不是「缺一个接口」：
   - **B1 线路命名伪造**：`lib/catvod/catvod_models.dart:14-25` 把站源 flag 改名（轉存原畫→夸父原、分享原畫→夸父智、代理普畫→嘟嘟无限），把「取流方式」当成「线路/网盘名」。
   - **B2 网盘类型无模型**：站点 `ext.Cloud-drive` 从未被读取；`lib/catvod/catvod_repository.dart:906-911` 只按 URL scheme 认 `quark://` / `quarkown://`，其它一律走 `_looksLikeUnsupportedPan`（`:1339-1359`）判「未接入」。
   - **B3 授权是手动按钮、且只覆盖夸克**：`lib/ui/player/player_view.dart:535-539` 出 CTA「去扫码授权」→ `_authorizeQuark`（`:170-184`）；识别到需要授权不会自动进入二维码流程。
   - **B4 `proxy://` 无分派**：播放器 dex（`fty.jar` 内 `classes.dex`）存在 `proxy://` scheme，MAZHA 全仓无此 scheme 处理。
3. **订阅现实**：`m.json` 共 **234 个站点**，其中 219 个是 jar/CatVod 型（`csp_*`）、15 个是 http CMS；带 `Cloud-drive`（网盘型）的只有 **11 个**。启动探针实测 108 站：`detail` PASS **3** 站、`player` PASS **0** 站。
4. 因此「没有可播放源」这一结论只对**已验证范围**成立：没有任何站点在探针里拿到 `player` 成功证据；玩偶是唯一走通到「拿到播放地址（`quark://`）」的站，卡在授权与账号。此前把整体判为「外部条件阻塞」的说法**过于笼统**，正确表述是「11 个网盘站缺账号 + 223 个非网盘站的播放能力未逐一取证」。

## §1 表 A：玩偶及网盘授权链路（十步逐列）

站源条目（`m.json` 原文，注释已剥离后解析）：

```json
{"key":"玩偶","name":"👽玩偶哥哥┃4K弹幕","type":3,"api":"csp_WoGG",
 "ext":{"Cloud-drive":"tvfan/Cloud-drive.txt","from":"4k|auto",
        "siteUrl":"https://www.wogg.net/","danMu":"弹"}}
```

| # | 链路步骤 | 站源/代码实际位置 | 实测数据 | 状态 | 断点 |
|---|---|---|---|---|---|
| 1 | 用户选择玩偶订阅源 | `lib/providers/catvod_providers.dart` `activeSourceProvider`；内核 `CatVodEngine` | 首页标题「玩偶哥哥｜4K弹幕」，235 站点计数（含嵌套节点），解析 2948 ms | PASS | — |
| 2 | 进入站点、搜索或详情 | `lib/ui/detail/unified_detail_view.dart:35` `UnifiedDetailView` | 「四渡」详情渲染：2026/中国大陆/122 分钟/剧情简介/演员/线路区 | PASS | — |
| 3 | 站源返回线路与选集 | 站源 `vod_play_from` / `vod_play_url` | 15 组 flag：`轉存原畫#01..05`、`分享原畫#01..05`、`代理普畫#01..05`；每组 1 集 | PASS | — |
| 4 | MAZHA 解析线路 | `lib/catvod/catvod_models.dart:77-122` 拆 `$`/`#`/槽位；`:155-166` `EpisodeGroup{flag,label}` | 详情页显示 raw `flag`（`unified_detail_view.dart:720-730`），播放页显示 `label`（`player_view.dart:371`） | 部分 | **B1** |
| 5 | 识别实际网盘类型与授权需求 | 无网盘模型；`catvod_repository.dart:906-911` 仅 scheme 分派；`_looksLikeUnsupportedPan`:1339-1359 | 站源声明的 `Cloud-drive` 无任何消费方；跨仓 grep 仅见内核正则 `CatVodEngine.java:1014` 与日志打码 | 缺 | **B2** |
| 6 | 自动调用对应网盘二维码授权 | `player_view.dart:535-539` 错误页 CTA → `_authorizeQuark`:170-184 | 需用户**手动**点「去扫码授权」；真机日志：`QUARK play begin` 1 次 → 38 ms 落到错误页 | 缺 | **B3** |
| 7 | 二维码来源与展示 | 原生 `MethodChannel('m3catvod/quark')` `startAuth`；`lib/data/pan_qr_wiring.dart` | `I/QuarkTvAuth: startAuth ok qr.len=4860 qt.len=32`；抽屉渲染真实二维码；轮询 `errno 11003 用户未确认授权` | PASS | — |
| 8 | 凭据安全保存 | 原生侧 token；Dart 只持 `native:quark-tv` marker | 备份包 `excluded` 含 `quark_cookie`（不导出） | PASS | — |
| 9 | 恢复原请求 | `player_view.dart:180-183` | `ok == true` → `ref.invalidate(playerProvider(query))`，用同一 `{siteKey,flag,id}` 重取 | 代码通／真机未验证 | — |
| 10 | 取播放地址 → 播放器起播 | `catvod_repository.dart:1125-1240` `_playQuark` → `MediaPlanBuilder` → 代理/直连 → ExoPlayer | 无夸克账号 → `QuarkAuthRequired`（`:1321`），未到取直链 | 未验证 | 账号 |

补充事实（线路语义）：

- 线路名里的「轉存 / 分享 / 代理」是**取流方式**，`#01` 是**槽位**，不是画质也不是网盘名。MAZHA 目前把三者压进一个 `flag` 字符串，没有 `mode` / `slot` / `pan` 三轴建模。
- 站源实际返回的播放 id 形如 `quark://<pwdId>/<fid>`（真机日志 `pwdId=5581ca8266e0 fid=9b87…`，id 长度 53），与「分享 / 转存 / 代理」三种取流方式共用一个 scheme，取流差异在 spider 内部完成 —— 因此**不能用线路名推断网盘**。
- `fty.jar`（`classes.dex`）字符串扫描：`quark://` 出现 0 次（运行时由 spider 拼接），但 `proxy://` 存在，`aliyundrive` / `drive.uc.cn` / `xunlei` 各出现 2 次。即站源生态里存在 `proxy://` 与阿里/UC/迅雷网盘分支，MAZHA 均无分派。

## §2 表 B：现有订阅的真实播放能力

### B-1 订阅画像（文件事实，非推断）

| 维度 | 数值 | 来源 |
|---|---|---|
| 站点总数 | 234 | `m.json` → `sites` |
| 类型 `type=3`（jar/CatVod） | 219 | 同上 |
| 类型 `type=1`（http CMS） | 15 | 同上 |
| `api` 为 `csp_*`（jar） | 165 | 同上 |
| `api` 为 `http(s)` | 15 | 同上 |
| 带 `ext.Cloud-drive`（网盘型） | 11 | 同上 |

11 个网盘型站点：`玩偶(csp_WoGG)`、`米搜(csp_MIPanSo)`、`抠搜(csp_KkSs)`、`Lib(csp_Libvio)`、`米搜┃搜索`、`夸搜(csp_PanSearch)`、`YiSo(csp_YiSo)`、`PanSou(csp_PanSou)`、`UpYun(csp_UpYun)`、`PanSearch`、`push_agent(csp_Push)` —— 全部指向同一份 `tvfan/Cloud-drive.txt`。

### B-2 启动探针实测（APK 2064，logcat `PROBE {...}`）

原始日志 751 条、覆盖 **108 站**（探针未覆盖全部 234 站，覆盖率为限）。

| stage | PASS | PARTIAL | FAIL | NOT_APPLICABLE | NOT_TESTED |
|---|---|---|---|---|---|
| instantiate | 45 | — | 63 | — | — |
| init | 45 | — | — | — | 63 |
| home | 28 | 5 | 10 | — | 63 |
| category | 3 | — | 12 | 29 | 63 |
| search | — | 33 | — | 11 | 63 |
| detail | **3** | 1 | — | 40 | 63 |
| player | **0** | 3 | — | 41 | 63 |

`detail` PASS 的三站：`csp_310直播`（⚽310 看球）、`csp_Ysj`（异界动漫）、`dr_兔小贝`（儿童启蒙）。三者都不是影视点播站，`player` 阶段均非 PASS。

### B-3 手工验证过的站（本轮真机）

| 站点 | 详情 | 选集 | 线路数 | 取得播放地址 | 起播 |
|---|---|---|---|---|---|
| 玩偶（`csp_WoGG`） | PASS（四渡） | PASS（共 1 集） | 15 | PASS（`quark://`，日志可查） | **BLOCKED**（无夸克账号） |

### B-4 判定口径

- 没有 `player` PASS 或真机首帧证据的站点，一律不计为「可播放」。
- 「站点存在」「能搜索」「有详情」不等于「有可播放线路」。
- 因此本轮结论：**可播放站点数 = 0（已取证范围）**，玩偶为唯一接近链路完整的站点，卡在账号与授权自动化。

## §3 表 C：MarcoMovie 138 条迁移落地表

数据直接取自 `docs/MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md`（提交 `0ba6a26`），状态口径不变。

### C-1 十三域汇总

| 域 | 条数 | 已完整实现 | 部分实现 | 只有UI | 只有底层 | 尚未实现 | 存在缺陷 | 平台不适用 | 待验证 |
|---|---|---|---|---|---|---|---|---|---|
| 2.1 首页导航 | 8 | 1 | 4 | 0 | 0 | 2 | 0 | 1 | 0 |
| 2.2 分类筛选 | 6 | 1 | 2 | 0 | 1 | 1 | 0 | 0 | 1 |
| 2.3 搜索 | 8 | 2 | 3 | 0 | 0 | 2 | 0 | 1 | 0 |
| 2.4 详情线路选集 | 9 | 1 | 1 | 0 | 0 | 6 | 0 | 0 | 1 |
| 2.5 播放器核心 | 18 | 0 | 0 | 3 | 0 | 12 | 0 | 0 | 3 |
| 2.6 播放周边 | 13 | 2 | 2 | 0 | 0 | 6 | 0 | 1 | 2 |
| 2.7 直播 | 11 | 0 | 0 | 0 | 1 | 10 | 0 | 0 | 0 |
| 2.8 订阅与导入 | 13 | 5 | 1 | 0 | 0 | 6 | 0 | 0 | 1 |
| 2.9 站源运行时 | 12 | 2 | 3 | 0 | 0 | 6 | 0 | 1 | 0 |
| 2.10 网盘与账号 | 8 | 1 | 2 | 0 | 1 | 1 | 0 | 0 | 3 |
| 2.11 数据 | 11 | 0 | 8 | 0 | 1 | 1 | 0 | 0 | 1 |
| 2.12 设置与工具 | 13 | 1 | 3 | 0 | 2 | 6 | 1 | 0 | 0 |
| 2.13 自动化与辅助 | 8 | 1 | 2 | 0 | 0 | 4 | 0 | 1 | 0 |
| **合计** | **138** | **17** | **31** | **3** | **6** | **63** | **1** | **5** | **12** |

### C-2 优先四类（播放器 / 订阅 / 账号网盘 / 数据）逐项落地表

（明细见下节表格，字段：编号｜能力｜当前状态｜MAZHA 实现位置｜本轮判定说明）

#### 2.4 详情 / 线路 / 选集

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.4-1` | 详情页 + 多线路（flag） | 已完整实现 | `lib/ui/detail/unified_detail_view.dart:35` `UnifiedDetailView`；模型 `lib/catvod/catvod_models.dart:155` `EpisodeGroup`、`:148` `Episode` | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.4-2` | 选集网格 + 倒序 | 部分实现 | 详情侧：`lib/ui/detail/unified_detail_view.dart`（分区渲染 `detail_section_order.dart:15 ResourceCenterState`）；播放内：`lib/ui/player/widgets/player_episode_gri… | 有生产链路但缺必要环节 |
| `2.4-3` | 换源保持同名剧集（seamless） | 待验证 | `lib/ui/player/player_view.dart` `_switchToRanked(RankedLine)` + `_lineCandidates()`（按集名同序号匹配，匹配不到取第 1 集）；`lib/catvod/line_ranker.dart:89` `LineRan… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.4-4` | 详情空 → 同名搜索兜底 | 尚未实现 | 无 | 无实现 |
| `2.4-5` | 播放中返回显示迷你详情 | 尚未实现 | 无 | 无实现 |
| `2.4-6` | 原源缺失自动全网搜索 | 尚未实现 | 部分：聚合搜索存在（`aggregate_search_coordinator.dart:348`），但详情源失效**不会**自动触发 | 无实现 |
| `2.4-7` | 详情页选集下载入口 | 尚未实现 | 无（`lib/**` 无下载模块） | 无实现 |
| `2.4-8` | 剧中剧链接协议 `[a=cr:{…}/]` | 尚未实现 | 无 | 无实现 |
| `2.4-9` | 磁力播放页（jlibtorrent） | 尚未实现 | 无 | 无实现 |

#### 2.5 播放器核心

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.5-1` | 双播放引擎可切换 ↔播放器 | 尚未实现 | 单引擎：`lib/ui/player/controller/player_facade.dart:74` `PlayerFacade` / `:103` `VideoPlayerFacade`（`video_player` 插件，Android 侧即 ExoPlayer） | 无实现 |
| `2.5-2` | 定制 media3 + 自定义 RenderersFactory | 尚未实现 | 无（用官方 `video_player`，未 fork media3） | 无实现 |
| `2.5-3` | 硬解 / 软解 / 解码模式 ↔播放器 | 只有UI | 只有界面：`lib/ui/player/panels/player_option_sheets.dart:280-300` `_CapabilityRow`（三态：未接入 / 未知 / 可用）；文案 `lib/l10n/player_option_strings.dart` | 只有界面，无底层能力 |
| `2.5-4` | 原生解码器包（ffmpeg / av1 / vp9） | 尚未实现 | 无 | 无实现 |
| `2.5-5` | 4K HDR 隧道模式 ↔播放器 | 只有UI | 只有界面：`player_option_sheets.dart:280-300` `_CapabilityRow`（HDR 未接入，文案 `player.p40`） | 只有界面，无底层能力 |
| `2.5-6` | 倍速（含长按临时倍速）↔播放器 | 待验证 | `lib/ui/player/player_view.dart` 倍速档（0.5–3.0）+ 长按临时 2×（`lib/ui/player/widgets/player_stage.dart:593-613`）；接口 `player_facade.dart` `setPlaybackSpeed` | 实现与调用链齐，缺真机/真实服务证据 |
| `2.5-7` | 音轨切换 ↔播放器 | 待验证 | `lib/ui/player/controller/player_tracks.dart:6` `PlayerTrackOption`、`:41` `PlayerTracks`；面板 `lib/ui/player/panels/player_track_panel.dart:9` `Playe… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.5-8` | 字幕（内嵌 / 外挂 / 样式 / 字体 / 在线搜索）↔播放器 | 只有UI | 只有界面：`player_option_sheets.dart:280-300` `_CapabilityRow`（字幕「未接入」）；注释 `player_facade.dart:73` 明示不伪造 | 只有界面，无底层能力 |
| `2.5-9` | 次字幕 + 主/次字幕独立毫秒偏移 | 尚未实现 | 无 | 无实现 |
| `2.5-10` | 字幕全文 / 转写 | 尚未实现 | 无 | 无实现 |
| `2.5-11` | 画面比例 / 缩放 ↔播放器 | 待验证 | `lib/ui/player/controller/player_facade.dart:18` `PlayerAspectMode`（四档）；布局 `lib/ui/player/layouts/player_portrait_layout.dart:148-149`（`(width/aspe… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.5-12` | 画质特效 / 音效（EQ、预设） | 尚未实现 | 无（`video_player` 无滤镜/EQ 接口） | 无实现 |
| `2.5-13` | 运动补偿 / 插帧 | 尚未实现 | 无 | 无实现 |
| `2.5-14` | 蓝光原盘菜单（ISO / BD-J / 章节 / 版本） | 尚未实现 | 无 | 无实现 |
| `2.5-15` | 弹幕显示（含设置项 30+） ↔播放器 | 尚未实现 | 无（`lib/**` 无弹幕渲染；`lib/dev/player_proto/proto_sheets.dart:278` 只有一句「本阶段只做禁用态与说明」的原型文案） | 无实现 |
| `2.5-16` | DRM（ClearKey 本地 + 远程 license） | 尚未实现 | 无 | 无实现 |
| `2.5-17` | 网页内播放回退 + Cloudflare 验证 ↔播放器 | 尚未实现 | 无（`lib/ui/pan/quark_web_host.dart:12` 只服务网盘登录 WebView，不用于播放回退） | 无实现 |
| `2.5-18` | TVBus P2P 直播源 | 尚未实现 | 无 | 无实现 |

#### 2.6 播放周边

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.6-1` | 播放记录 / 续播 ↔播放器 | 待验证 | `lib/providers/history_providers.dart:10` `WatchRecord`、`:136` `WatchHistoryNotifier`；卡片 `lib/ui/history/history_card.dart:20` | 实现与调用链齐，缺真机/真实服务证据 |
| `2.6-2` | 记录随源地址迁移（换地址整体搬） | 部分实现 | `lib/data/watch_migration.dart:109` `WatchMigration.plan/apply`；`lib/data/subscription_ids.dart:107` `SubscriptionIdStore`；UI `lib/ui/data/data_hub… | 有生产链路但缺必要环节 |
| `2.6-3` | 自动下一集 ↔播放器 | 待验证 | `lib/ui/player/controller/playback_sequencer.dart:21` `PlaybackSequencer`、`:4` `PlayerEndBehavior`；接在 `player_state_mapper.dart:12` | 实现与调用链齐，缺真机/真实服务证据 |
| `2.6-4` | 预加载 / 无缝换集（含解码器预热） | 尚未实现 | 无（`lib/**` 无 preload；`video_player` 单实例） | 无实现 |
| `2.6-5` | 播放错误重试 / 自动换源 / 换解析器 ↔播放器 | 部分实现 | `lib/catvod/playback_recovery.dart:275` `RecoveryPlanner`（十类分类 + 预算）、`:243` `RecoveryBudget`；`lib/catvod/line_ranker.dart:89` `LineRanker`；UI `play… | 有生产链路但缺必要环节 |
| `2.6-6` | 画中画 / 后台播放（0/1/2 三态） ↔播放器 | 尚未实现 | 无（无 `PlaybackService`、无 PiP 声明） | 无实现 |
| `2.6-7` | 投屏接收（DLNA DMR） | 尚未实现 | 无 | 无实现 |
| `2.6-8` | 投屏发送 + 扫码网页直投（`/cast/<token>`） | 尚未实现 | 无 | 无实现 |
| `2.6-9` | 锁屏 / 返回拦截（播放页）↔播放器 | 已完整实现 | 锁定：`lib/ui/player/player_view.dart`（`_locked`，锁定态不排隐藏定时器）；返回拦截 `lib/ui/pop_scope.dart:7` `CommonPopScope` | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.6-10` | 片头片尾跳过（记忆 + 上限） | 尚未实现 | 无（`android/catvod/.../bean/SkipSegment.java` 只是内核 bean，Dart 侧无消费） | 无实现 |
| `2.6-11` | 播放状态快照跨引擎迁移（mpv↔EXO） | 平台不适用 | 无对应物：MAZHA 单引擎（`player_facade.dart:103` `VideoPlayerFacade`），跨引擎迁移前提不存在 | 平台不适用 |
| `2.6-12` | 触控手势（seek / 亮度 / 音量） ↔播放器 | 已完整实现 | `lib/ui/player/widgets/player_gesture_layer.dart:7` `PlayerGestureLayer`；seek `player_stage.dart:947-971`（`delta*400` ms/px）、亮度/音量 `:972-985`；亮度遮罩 … | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.6-13` | 离线下载（Range 续传 + HLS 分片合成 + AES-128） | 尚未实现 | 无下载模块；Range 能力在代理侧（`android/catvod/src/main/java/com/m3catvod/proxy/MediaStreamProxy.java:28`，JVM 自检 87 断言） | 无实现 |

#### 2.8 订阅与站源导入

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.8-1` | 订阅加载（Base64 / 加密 JSON / 2423 解密） | 已完整实现 | `lib/config/subscription_crawl.dart:152` `SubscriptionCrawler`、`:21` `SubscriptionFormat`；信封 `lib/config/subscription_envelope.dart:13` `Subscripti… | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.8-2` | 图片马（image envelope：`**` 标记 + 尾部 base64） | 尚未实现 | 无 | 无实现 |
| `2.8-3` | HTML 错误页识别（明确报错"返回网页不是配置"） | 尚未实现 | 无（错误统一落到「解析失败」文案） | 无实现 |
| `2.8-4` | BOM 剥离 / 控制字符转义 / normalize | 部分实现 | 部分：`lib/config/subscription_crawl.dart` 在解码链路里处理 BOM 与非法字节（见 `catvod_repository.dart:441` 注释「先按 UTF-8 解码会把图片那段非法字节替换掉」） | 有生产链路但缺必要环节 |
| `2.8-5` | 多仓 `urls` 目录递归 | 已完整实现 | `lib/config/subscription_crawl.dart:74` `SubscriptionCrawlResult`、`:42` `SubscriptionNode`（节点树，含 `skippedChildren`） | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.8-6` | 站源去重 | 已完整实现 | `lib/providers/catvod_providers.dart` `_withSingleFileSites`（同 key 单文件优先）；搜索侧去重 `lib/catvod/aggregate_search_coordinator.dart`（`seenKeys`/`dups=`） | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.8-7` | 订阅身份指纹（origin + spider + 声明 md5） | 已完整实现 | `lib/config/config_fingerprint.dart:47` `ConfigFingerprint`；订阅身份 `lib/data/subscription_ids.dart:24` `SubscriptionRecord`（`id` = `sub_<uuid4>`，URL … | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.8-8` | 单文件站源（导入 / 读取 / 移除） | 已完整实现 | `lib/providers/single_file_sources.dart:151` `SingleFileSourcesNotifier`、`:15` `SingleFileSource`、`:64` `SingleFileImportStatus`；UI `lib/ui/subscri… | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.8-9` | 订阅地址变更迁移（收藏/历史跟着搬） | 待验证 | `lib/providers/subscription_providers.dart:305` `SubscriptionNotifier.replaceUrl`、`:8` `SubscriptionReplaceStatus`；`lib/providers/catvod_providers.… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.8-10` | 局域网配置投送（手机推配置给电视） | 尚未实现 | 无 | 无实现 |
| `2.8-11` | 自建地址识别（防自引用递归） | 尚未实现 | 无 | 无实现 |
| `2.8-12` | 剪贴板导入 / 文本导入 | 尚未实现 | 无（订阅页只接受 URL 输入；整包导入有粘贴框，但那是备份包不是订阅） | 无实现 |
| `2.8-13` | 远程刷新触发（`/action?do=refresh`） | 尚未实现 | 无 | 无实现 |

#### 2.9 站源运行时

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.9-1` | JAR / DEX 站源（`csp_*`） | 部分实现 | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java`（jar 加载 + `loadGuardLibs`）、`JsSpider.java:41`；能力矩阵 `lib/catvod/runtime_capabili… | 有生产链路但缺必要环节 |
| `2.9-2` | JS / QuickJS 站源（`.js`） | 部分实现 | `android/catvod/src/main/java/com/m3catvod/catvod/JsSpider.java:41`；`android/adapter/src/main/kotlin/com/m3catvod/adapter/QuickJsProbe.kt:13`；能力 `r… | 有生产链路但缺必要环节 |
| `2.9-3` | Python 站源（`.py`） | 尚未实现 | `lib/catvod/runtime_capability.dart` `SourceRuntime.pythonMissing`（识别 + 明确报「不支持 Python 站源运行」） | 无实现 |
| `2.9-4` | Node 站源（`node:` 前缀） | 尚未实现 | 无（`node:` 前缀未识别） | 无实现 |
| `2.9-5` | 运行时插件化（同签名 APK + sha256 + ABI + DEX 头校验） | 尚未实现 | 无 | 无实现 |
| `2.9-6` | 站源沙箱（sandbox profile 包裹外部进程） | 尚未实现 | 无（QuickJS 在主进程 isolate 内跑，jar 在同进程 DexClassLoader） | 无实现 |
| `2.9-7` | Apple 侧 JVM + Android API 影子层（223 java） | 平台不适用 | 无 | 平台不适用 |
| `2.9-8` | 插件 Dialog 样式补偿层（反射改写第三方窗口） | 尚未实现 | 无 | 无实现 |
| `2.9-9` | 数据型插件适配器矩阵（`csp_*` → `*-v1`） | 部分实现 | `android/adapter/src/main/kotlin/com/m3catvod/adapter/DualTrack.kt:48` `DefaultSiteRouter`、`:86` `LegacyBridge`、`:128` `DualTrackKernelFacade`；`Sit… | 有生产链路但缺必要环节 |
| `2.9-10` | 站源代理 / 反代（`proxy://`） | 已完整实现 | `android/catvod/src/main/java/com/m3catvod/proxy/ProxyRuntime.java`、`MediaStreamProxy.java:28`、`ProxyUrls.java`（`encode/build/mediaUrl`）；Dart `lib/… | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.9-11` | JS crypto 桥（AES / MD5 / SHA） | 尚未实现 | 无（QuickJS 侧未注入 crypto 宿主对象；订阅解密在 Dart 侧 `lib/config/aes_cbc.dart:9`） | 无实现 |
| `2.9-12` | Spider SPI 统一接口（home/category/detail/search/player/live/proxy/action/danmaku） | 已完整实现 | `android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt:32`、`CatVodBridge.kt:19`、`android/catvod/.../CatVodEngine.java`；Dart `lib/catvod/c… | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |

#### 2.10 网盘与账号

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.10-1` | 网盘 provider 覆盖（≥4 家） | 部分实现 | 夸克 `lib/catvod/quark_pan.dart:33` `QuarkPan`、`quark_tv_api.dart:5` `QuarkTvApi`；阿里 `lib/catvod/aliyun_pan.dart:111` `AliyunPan`、`aliyun_auth.dart:4… | 有生产链路但缺必要环节 |
| `2.10-2` | 二维码登录统一抽象（start → poll → complete） | 只有底层 | `lib/data/pan_qr_provider.dart:87` `PanQrProvider`、`:135` `QuarkQrProvider`、`:225` `AliyunQrProvider`、`:298` `PanQrRegistry`；能力语义 `:20` `PanQrCapab… | 只有底层，无生产入口 |
| `2.10-3` | 凭据安全存储 | 已完整实现 | `lib/catvod/secure_store.dart:15` `SecureKeyValueStore`、`:34` `KeystoreSecureStore`；夸克 `quark_pan.dart:430` `QuarkCredential`（`quark_cookie`）；阿里 `a… | 代码+生产入口齐，仍按「真机/真实服务」复核后才算 PASS |
| `2.10-4` | 云盘文件浏览（folder/video/audio/subtitle…） | 部分实现 | 夸克 `lib/ui/pan/quark_drive_view.dart:17` `QuarkDriveView`；阿里 `lib/ui/pan/aliyun_view.dart:27` `AliyunView`；接口 `quark_pan.dart`（list/`_sort`）、`aliyu… | 有生产链路但缺必要环节 |
| `2.10-5` | 云盘流播放（包装成本地 HTTP / 传输跟踪 + 按需 remux） | 待验证 | 夸克 `lib/catvod/catvod_repository.dart` `_playQuark`/`_playQuarkOwn`（`quark://` / `quarkown://`）；阿里直链快路径 `_directMediaContent` + `_finalizePlayback`… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.10-6` | 本地重封装（mkv → mp4 / HLS） | 尚未实现 | 无 | 无实现 |
| `2.10-7` | 直链 / Range / 反代取流 | 待验证 | `lib/catvod/media_plan.dart:46` `MediaTransportPlan`（`needsProxy`/`proxyReason`）、`:136` `MediaPlanBuilder.detectKind`；代理 `ProxyRuntime`/`MediaStrea… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.10-8` | 账号 Cookie / Authorization 透传与复用 | 待验证 | 夸克原生 `android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt:37`（`m3catvod/quark` 通道）+ `CookieBridge.kt:10`；阿里 `aliyun_token_store.dart` → 请求头 | 实现与调用链齐，缺真机/真实服务证据 |

#### 2.11 数据

| 编号 | 能力 | 当前状态 | MAZHA 实现位置 | 判定说明 |
|---|---|---|---|---|
| `2.11-1` | 播放历史（写入 / 读取 / 过期 / 清理） | 部分实现 | `lib/providers/history_providers.dart:136` `WatchHistoryNotifier`（record/remove/clear/load）；`lib/ui/history/history_view.dart:13` | 有生产链路但缺必要环节 |
| `2.11-2` | 收藏（多类型条目） | 只有底层 | `lib/data/favorites.dart:127` `FavoritesStore`（`toggle/remove/rebindOrigin/replaceAll`）、`:17` `Favorite`；身份 `lib/data/data_identity.dart:41` + `fav… | 只有底层，无生产入口 |
| `2.11-3` | 备份（gzip `.tv` / 保留 7 份轮转） | 部分实现 | `lib/data/backup_package.dart:103` `BackupPackage`（`formatName='mazha.backup'`、`formatVersion=1`、`checksum`、`excluded`）；`lib/data/backup_service.da… | 有生产链路但缺必要环节 |
| `2.11-4` | 备份 schema 兼容（v0/v1 + JSON 注释剥离） | 部分实现 | `lib/data/backup_package.dart:100` `ImportIssue`（notJson/wrongFormat/unsupportedVersion/checksumMismatch）、`:103` `decode` | 有生产链路但缺必要环节 |
| `2.11-5` | 局域网同步（mode 0/1/2 + force 覆盖） | 尚未实现 | 无 | 无实现 |
| `2.11-6` | WebDAV 云同步（含订阅同步） | 待验证 | `lib/data/webdav_client.dart:127` `WebdavClient`（stat/download/upload/PROPFIND/MKCOL）、`:46` `WebdavCredentialStore`；`lib/data/sync_engine.dart:196`… | 实现与调用链齐，缺真机/真实服务证据 |
| `2.11-7` | 键级云同步（注册 + 3s 去抖 + 账号 adopt） | 部分实现 | `lib/data/sync_engine.dart:135` `SyncDebouncer`（window=3s、`schedule/flush/dispose`） | 有生产链路但缺必要环节 |
| `2.11-8` | 删除 / 墓碑传播 | 部分实现 | `lib/data/tombstones.dart:122` `TombstoneStore`（`record/mergeRemote/markSynced/confirm/purgeConfirmed/applyToIds`）、`:16` `Tombstone`、`:115` `Tombst… | 有生产链路但缺必要环节 |
| `2.11-9` | 本地 DB 结构（Room 7 表 / version 36） | 部分实现 | 无 Room：全部走 `SharedPreferences` 的 JSON（`watch_history`/`favorites.v1`/`tombstones.v1`/`subscription_ids.v1`…） | 有生产链路但缺必要环节 |
| `2.11-10` | 配置原子写（单线程 writer + PointerSnapshot） | 部分实现 | `lib/data/backup_service.dart:55` `BackupService.importPackage`（先写 `<key>.importing`，全部成功再换正式键，异常删临时键回滚） | 有生产链路但缺必要环节 |
| `2.11-11` | 数据导入 / 导出入口集（12 个 link 动作，含清空与恢复） | 部分实现 | `lib/ui/data/data_hub_view.dart:29`（导出 / 导入 / 迁移预览 / 应用 / 收藏身份迁移 / WebDAV 保存·测试·同步） | 有生产链路但缺必要环节 |

域级判定（生产入口口径，非「有接口」口径）：

- **2.4 详情线路选集（9 条）**：详情与选集是真页面真数据；缺的是线路语义建模（B1）与网盘/授权字段，故 6 条「尚未实现」集中在多线路语义、版本/排序、线路分组展示规则上。
- **2.5 播放器核心（18 条）**：12 条尚未实现（字幕、音轨、解码、HDR、投屏、画中画、弹幕等），3 条只有 UI（设置项存在但无底层），3 条待验证（倍速/比例/音轨效果类）。**这是与 MarcoMovie 差距最大的域**。
- **2.6 播放周边（13 条）**：续播、自动下一集、失败恢复计划器有生产调用链；缺的是「失败后自动换源/同名搜索」「线路择优需要两条真实线」等 6 条。
- **2.8 订阅与导入（13 条）**：5 条已完整（导入、解析、子仓合并、去重、指纹与身份），6 条尚未实现集中在「站点启用/停用管理、分类映射、单文件源运行时」。
- **2.9 站源运行时（12 条）**：jar/QuickJS/路由三块有实现；缺 Legacy 适配细节与 Python 站点。
- **2.10 网盘与账号（8 条）**：夸克扫码/凭据/恢复请求代码通，阿里为 web 辅助；**网盘类型识别与多网盘授权是 3 条待验证的根因**（B2/B3）。
- **2.11 数据（11 条）**：8 条部分实现（收藏/历史/备份/同步/墓碑），生产调用链大多存在；缺 WebDAV 双端并发与跨设备清理的实机证据。

## §4 最短真实业务闭环的根因分析

目标闭环：`选订阅 → 进站点 → 详情 → 线路/选集 → 识别网盘授权 → 二维码授权 → 恢复请求 → 取播放地址 → 起播`

### 4.1 四个根因（每个都有代码位置）

| 编号 | 根因 | 位置 | 影响范围 | 后果 |
|---|---|---|---|---|
| R1 | 线路 = 一个字符串，`mode`（转存/分享/代理/直链）、`slot`（#01）、`pan`（网盘）三轴混在一起，且 UI 层还二次改名 | `catvod_models.dart:14-25`、`:77-122`、`:155-166`；`unified_detail_view.dart:720-730`；`player_view.dart:371` | 所有云盘型站点（11 个），以及任何带槽位 flag 的站点 | 用户看到的线路名与站源不一致；「代理普畫 → 嘟嘟无限」直接误导网盘判断 |
| R2 | 网盘类型没有模型，`ext.Cloud-drive` 不参与决策 | `catvod_repository.dart:906-911`、`:1339-1359`；`CatVodEngine.java:767-773` | 11 个网盘站 | 除夸克外只能回「未接入」，无法选择正确的授权流程 |
| R3 | 授权是错误页上的手动按钮，且只有夸克一条通道 | `player_view.dart:535-539`、`:170-184`；`pan_qr_wiring.dart` | 全部网盘线路 | 用户必须失败一次、退出播放、再手动点；不符合「进入即联动授权」 |
| R4 | `proxy://` 等 spider scheme 无分派 | `catvod_repository.dart:906-911`（仅 quark/quarkown）；全仓无 `proxy://` | 返 `proxy://` 的站点 | 会被当成普通 URL 交给播放器，错误信息无法归因 |

### 4.2 最小修复方案（不改 UI 体系，不动播放器外观）

1. **线路模型三轴化（R1）**：`EpisodeGroup` 增加 `sourceFlag`（原值，永久保留）、`mode`、`slot`、`pan`；`label` 只做展示派生，删除伪造网盘名的映射表（`夸父原/夸父智/嘟嘟无限`），未知就显示原 flag。详情页与播放页统一取同一 `label` 来源。
2. **网盘识别（R2）**：`panForPanUrl(String id)` 以「URL scheme 优先 + 站点 `ext.Cloud-drive` 兜底」返回枚举 `{quark, quarkTv, aliyun, uc, xunlei, pikpak, dudu, yuxi, unknown}`；`unknown` 明确报「未知网盘」而不是猜。
3. **授权自动化（R3）**：`RecoveryPlanner` 对 `authRequired` 且「已知网盘 + 有可用 provider」时，直接进入二维码流程（可配置「自动/手动」），成功后沿用现有 `invalidate` 恢复原请求；未知网盘给出「该线路使用 X 网盘，暂未接入」的明确文案。
4. **scheme 分派兜底（R4）**：`proxy://` → 交给本地代理拉流（`MediaPlanBuilder` 已有代理能力），未知 scheme → `SourcePlayException('不支持的播放协议')` 并带上 scheme 名。

### 4.3 验收标准（不改口径）

- 用**真实夸克账号**，在玩偶站点选一条 `轉存原畫#01` 线路，从详情页点选集到播放器出首帧；日志需同时出现：`QUARK auth auto open`、`startAuth ok`、`poll confirmed`、`exchange ok`、`QUARK play url kind=…`、`PLAYER first frame`。
- 同一集换 `代理普畫#02` 复现一次，证明「取流方式不同、网盘相同」不会导致授权重复或线路误判。
- 若账号仍不可得：以「授权自动打开 → 用户扫码 → 恢复请求」这一段作为可验收的最大边界，明确标注起播为 BLOCKED，不得记 PASS。

## §5 实施顺序（按证据，不按理论）

| 优先级 | 任务 | 依赖 | 可交付证据 |
|---|---|---|---|
| P0 | 线路三轴建模 + 去掉伪造别名（R1） | 无 | 单测（flag→mode/slot/pan 映射）+ 详情/播放页同名截图 |
| P0 | 网盘识别函数与「未知网盘」文案（R2） | R1 | 单测 + 玩偶线路网盘徽标截图 |
| P1 | 授权自动化（R3） | R2 | 真机：进详情→点集→自动出二维码（无账号也可验证到二维码） |
| P1 | `proxy://` 与未知 scheme 兜底（R4） | R2 | 单测 + 日志分类 |
| P2 | 11 个网盘站逐站取证（详情/线路/网盘/授权需求） | 账号 | 每站一行证据表 |
| P2 | 非网盘站播放能力抽样（http CMS 15 个） | 无 | 抽样请求/响应 |

## §6 证据清单

- 订阅：`C:\pt\p0\sub\box_m.json`（57,874 B）、`sites.tsv`（234 行）、`probe.json`（108 站）、`logcat.txt`（14,705 行）
- 站源包：`C:\pt\p0\sub\fty.jar`（685,819 B，`classes.dex` 1,643,820 B）
- 真机截图：`docs/evidence/source_p7_phase_e/e1_detail_episodes_2064.png`、`e1_source_switcher_235.png`、`e1_source_search_empty.png`、`e3_quark_auth_error_page_2064.png`
- 真机日志：`docs/evidence/source_p7_phase_e/e3_single_resolve_2064.txt`

## §7 边界声明

- 本轮未修任何缺陷（R1–R4 只给根因与最小方案），未新增抽象层，未接 UI。
- 138 条状态未改动；本文件不改写总账，只做落地判定。
- 阶段 E 未宣布完成。
