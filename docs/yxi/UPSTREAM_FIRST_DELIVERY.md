# UPSTREAM FIRST 阶段交付总表（P3 → P11）

本表按计划第 11 条要求，对每个阶段给出：**搬了什么（上游文件 + 许可证）→ 落到 MAZHA 的哪里 →
用什么验证 → 结论**。所有数字都来自本机实跑，不是估计。

上游三处源码均为 **GNU GPL-3.0**，与本仓库同协议，因此可以逐字移植并在文件头保留归属：

| 上游 | 本地路径 | 说明 |
| --- | --- | --- |
| MisaTV | `C:\pt\up\MisaTV` | Flutter 版 TVBox 客户端（jar/js/py 蜘蛛、网盘取流、字幕、EPG） |
| MarcoMovie | `C:\pt\up\MarcoMovie` | 多端播放器（P3 之前的交互参考） |
| wobuhui666/TV | `C:\pt\up\TV` | FongMi TV，`TmdbEndpoint.java` 的出处 |

## 一、逐阶段交付

| 阶段 | 提交 | APK | 搬的东西 | 结论 |
| --- | --- | --- | --- | --- |
| P3 主页面保活 | `6c73fec` | 2195 | `app_shell.dart:240` 的 `IndexedStack` + `immersive_shell.dart:252` 注释语义 | **PASS**（切走再切回像素一致，SHA 相同） |
| P3B 详情转场 | `36ff868` | 2196 | `app_theme.dart:241-272` 的 `_SoftFadePageTransitionsBuilder` | **PASS**（淡入可见、返回后来源页滚动位置不变）；海报 Hero 共享元素 **PARTIAL**（同 tag 重复会抛异常，放弃） |
| P4 JS 运行时 | `0f6b30f` | 2197 | `js_spider/esm_transform.dart` 逐字移植 + QuickJS 引擎契约 | **PASS**（ESM→CJS 9 条测试；引擎 8 条） |
| P4 脚本缓存 | `82cb73b` | 2198 | `js_spider.dart` 的 `_scriptFor`/`_validateScript`/`_scriptCacheFile` | **PASS**（6h 落盘、断网退旧缓存，9 条测试） |
| P4 运行时诊断 | `e0f8bcb` | 2200 | 无（用既有 `runtime_capability.dart` 把限制摆到界面） | **PASS**（51 站源 jam 47/JS 4 真实分布） |
| P4 原生探针 | `7a59baf` | 2206 | `QuickJsProbe.kt` 暴露的 `setMode/applyConfig/probeAll/routes` | **PASS**（`applyConfig={"sites":51,...}`、`kernel:0 legacy:40 direct:11`） |
| P5a 集数归一化 | `f380233` | 2199 | `matching/episode_normalizer.dart`（修掉上游两处真 bug） | **PASS**（12 条测试；真机集号与剧照对齐） |
| P5b 跨源同集 | `ff14870` | 2201 | 基于归一化的 `alignedEpisodeIndex` | 逻辑 **PASS**（7 条测试）；真机端到端 **PARTIAL**（本机只有单源命中） |
| P6 TMDB 连接方式 | `00da52c` | 2194 | `TmdbEndpoint.java`（92 行） | **PASS**（三档切换/回填/往返；顺带修掉 base 与 image 互换的真 bug） |
| P6b 重试与缓存 | `532fbed` | 2202 | MisaTV 的重试思路（自写 `retryTmdb` + `TmdbTtlCache`） | **PASS**（10 条测试 + 弱网三档实测 49/2531/8003 ms） |
| P7 豆瓣评分 | `d9549b1` | 2207 | `discover_service.dart` 的 rexxar 接口 | **PASS**（真机 `豆瓣 7.4` `TMDB 7.2` 并列、不混平台）；无分作品对照 **PARTIAL** |
| P8a 换线判定 | `00eac91` | — | `auto_line_switch.dart` + `drive_slow_switch.dart` + `network_speed_smoother.dart` | **PASS（纯函数 22 条）**；未接 UI |
| P8b 护栏会话 | `7d9589c` `f1cb137` | — | 自写 `PlaybackGuard`（时间域判据）；**删掉了重复造的失败分类层** | **PASS**（24 + 8 条测试） |
| P8c 播放页接线 | `2ea9c8a` | 2208 | `forceProxy` 从 query 贯到媒体计划 | 接线 **PASS**（真机日志 `PLAYER guard bind …`）；低速换流真机 **PARTIAL**（无网盘直链样本） |
| P8d 字幕引擎 | `15ad8f5` | — | `subtitle_text.dart`（三格式 + 编码回退） | **PASS**（15 条） |
| P8e 字幕站解析 | `7e2796f` | — | `subtitlecat_provider.dart` | **PASS**（13 条，真实抓取夹具） |
| P8f 取字流水线 | `efbe485` | — | 自写 `SubtitleService`（检索→详情→下载→解析） | **PASS**（10 条，错误码分流） |
| P8g 字幕图层 | `efbe485` | — | 自写 `SubtitleOverlay`（位置外部注入） | **PASS**（6 条） |
| P8h 字幕设置 | `0f5daa2` `fb66021` `526fbdc` `fcd6e5e` | 2229 / 2231 / 2232 / 2234 / 2235 | 设置页段 + 播放页自动取一次 + 原始片名/手动检索词 | **PASS**（22 条测试；真机 `SUBTITLE ok kw=FBI cues=1668`，画面内叠出 `It wasn't me.`） |
| P9 百度网盘 | `7704c27` | 2213 | `baidu_session_io.dart` + `quark_session_io.dart` 的 cookie 工具 | **PASS**（真校验后才存；21 条测试）；真实登录 **PARTIAL**（无账号） |
| P9b UC 网盘 | `58d8862` | 2214 | `uc_session_io.dart`（访客态识别） | **PASS**（17 条测试、抽屉四家）；真实登录 **PARTIAL** |
| P10a 详情续播 | `4bf11e0` | 2215 | 无（自有进度存储复用） | **PASS**（真机点按钮落回 01:06） |
| P10b 看完语义 | `29719e6` | 2217 | 无 | **PASS**（三帧因果链：标签→仍落片尾→重启归零） |
| P10c 继续观看卡 | `462f5be` | 2219 | 无 | **PASS**（真机落回 13:20） |
| P11 窄屏与 dock | `1a96430` `d1e23f6` | 2221 / 2222 | 无 | **PASS**（320dp 溢出 75px → 0；dock 改底部栏） |
| P11 帧数据 | `705d1a9` | 2223 | 无 | **PASS**（`gfxinfo` 在 Impeller 下恒 0，改用 `FrameTiming`） |
| P11 启动长帧 | `50e5382` `d0922d8` `5d8fb42` | 2225 / 2227 | 无 | 拆出真因（raster 51ms）；两次优化尝试被数据证伪后回退 → **PARTIAL** |

## 二、验证基线

- 全量 `flutter test --no-pub`：**1361 passed / 18 failed**。18 条是仓库既存失败（`vertical_dock_geometry_test` ×2、`source_health*` 多条、`app_smoke`、`l10n_coverage` ×2、`l10n_keys`、`player_tracks_test`/`pan_provider`/`provider_retry_policy` 的 `loading ... [E]`），每轮都与 `C:\pt\p0\base_fail.txt` 逐条比对，**没有新增**。
- `flutter analyze lib --no-pub`：**0 error**（warning/info 数量随文件增减波动）。
- 真机：SM-W9025 内屏 1856×2160 / 420dpi；窄屏取证用 `wm size 640x1280` + `wm density 320`，取证后必须 `wm size reset` / `wm density reset`。

## 三、仍然缺的（不粉饰）

1. ~~字幕叠加在真机上没看见过~~ → 已补：APK 2235 上 `SUBTITLE ok kw=FBI cues=1668`，画面内实际显示 `It wasn't me.`（`docs/evidence/upstream_p8/p8i_5_subtitle_inside_video_area_2235.png`）。仍未做：手动挑选字幕候选、在线搜索面板。
2. **换源端到端**：订阅里同一作品只有单源，`换源` 段不可点。
3. **网盘直链低速换流**：没有网盘直链样本，`switch=chunk` 真机未触发。
4. **双播放内核（MPV）**：上游只在桌面用 `fvp` 接管 `video_player`，Android 仍是 ExoPlayer；MAZHA 是 Android-only，本阶段不引入第二内核。
5. **启动光栅化长帧**：已定位到 raster，但两条优化假设都让数据变差（错峰加载、去淡入），暂不硬凑。

## 四、2026-12-02 追加交付（同一计划的续做）

上表停在 APK 2227；此后每片都按「代码 → 单测 → 全量回归 → 装真机取证 → 文档 → 提交」走完。

| 阶段 | 提交 | APK | 做了什么 | 结论 |
| --- | --- | --- | --- | --- |
| P8j 音轨入口 | `6aeb986` | 2236 | HUD 第三项从死按钮接成 `PlayerTrackSheet`（面板附字幕状态行） | **PASS**（真机 `音轨 1 · und · 单声道 · 64 kbps`）；多音轨互切 **PARTIAL**（样本单轨） |
| P8k 字幕状态 | `ccff9eb` | 2237 | 「更多」面板补字幕行：`已取到 N 条（外挂字幕）` / `未开启（…）` | **PASS**（0 与 720 两条分支真机各一图） |
| P8l 视频轨 | `945d691` | 2238 | 「更多」面板加「视频轨」行，复用同一面板 `audio:false` | **PASS**（`1920p (1080×1920) 541 kbps 30fps hvc1`） |
| P8m 字幕控件 | `3c501c5` | 2240 | 面板内字号/延迟步进，写盘复用 P8h 的钳制 | **PASS**（1.1×、延后 1.0s 落盘重启仍在） |
| P8n 字幕来源 | `25edcb9` | 2252 | 播放页「更多 → 字幕来源」手动搜字幕站并切换 | **PASS**（搜 `FBI` 10 条候选 → 画面出英文字幕）；顺带修掉 material_ui 本地化灰屏 |
| P3 回归复核 | `21dac4c` | 2275 | 切 tab / 进详情返回的滚动位置保活复核 | **PASS**（返回后两帧 SHA 相同） |
| P4 JS 探针 | `f9aa21a` `fa7891c` | 2249 / 2257 | 宿主库（cheerio/CryptoJS/海阔 DSL）+ 缺口重放式 HTTP | **PASS**（真机 `home 返回 {"class":[]}`，四源 `fetches=0`）；真机补取 **PARTIAL** |
| P4 http/别名与客户端 | `fefe954` `d13913a` | 2258 / 2259 | `http()/request()/fetch` 别名 + `JsSiteClient` + 搜索路由 | **PASS**（`js.search … hits=…`） |
| P4 分类与详情播放 | `ddabe70` `99bca15` | 2260 / 2261 | 分类路由、`detailContent`/`playerContent` 分流 | **PASS**（单测 21）；真机 **PARTIAL**（真实站点无数据可点） |
| P4 JS 站源端到端 | `e24f3e7` | 2279 | 本地自检站点 + 详情缺线路时自动补取 | **PASS**（真机 `js.search hits=1 fetches=1` → `js.detail … lines=1` → `js.play parse=0`） |
| P4 直播源解析 | `64e27e7` | 2272 | 移植 `LiveParser.java` 的 M3U/TXT；顺带修信封解码吃掉 `//host` | **PASS**（真机 188 频道 / 6 分组） |
| P4 直播页 | `eeeb653` | 2273 | 「我的 → 直播」频道网格 + 起播 | **PASS**（CCTV1 真实出画面） |
| P4 直播不写历史 | `a691280` | 2274 | `PlayerView(isLive:)`，直播不存进度/不进历史 | **PASS**（播完记录仍为空） |
| P4 EPG | `36eb528` | 2277 | XMLTV（含 gzip）解析 + 当前节目名上瓦片 | **PASS**（519 台 / 18238 条）；跨天刷新 **NOT TESTED** |
| P5c 季对齐 | `25d06fb` | 2250 | 换源时按「季+集」对齐，宁可不定位也不跳季 | **PASS**（9 条）；真机 **PARTIAL**（样本单源） |
| P6 资料来源页 | `d3ef912` | 2280 | 「影视资料来源」从裸 Scaffold 改成带标题栏的页面 | **PASS**（内置反代 200 / 直连 200，均无 VPN） |
| P7 豆瓣榜单 | `faea476` `17fe7ab` `2b694f8` | 2286 | 发现页两个豆瓣模块接真实榜单 + 自建 Referer 版封面 Provider | **PASS**（真实榜单/海报/点卡进详情；详情页 `豆瓣 7.4` 与 `TMDB 7.2` 并存） |
| P8 内核与音效收口 | `857ccc1` | — | 对照上游确认「双内核 / 音效」上游本就没有 | **NOT APPLICABLE**（不假做） |
| P9 账号中心 | `cd78a36` | 2275 | 账号页补齐百度/UC，统一抽屉四家可切 | **PASS**（四家入口 + 抽屉切换）；真实登录 **PARTIAL**（无账号） |
| P10 收藏页 | `c65cf7f` | 2242 | 收藏列表页 + 我的入口 + 详情页收藏开关（P2G-C3 下架后没写入口） | **PASS**（收藏 1 部、点行回详情、取消收藏归零） |
| P10 追剧行 | `90e60f1` | 2253 | 追剧行可点进统一详情 | **PASS**（`两京十五日` → 详情 `换源（48）`） |
| P11 系统字号 | `ebf689f` `6337afb` | 2244 / 2246 | 系统无障碍字号不再被吞（与 App 字号相乘）+ 详情选集条/首页卡高随字号增长 | **PASS**（1.0 / 1.3 / 2.0 三档真机对照） |
| P11 浮条遮挡 | `95dc163` `2a5e133` `643257f` `6599ffd` `1b624ce` | 2263–2266 | 浮条底栏让位、贴右留白、各页末尾补 inset，平板/横屏/600dp 过渡带回归 | **PASS**（记录页百分比与各页末行不再被压）；横栏透出属既有设计 |

追加后的验证基线：`flutter test --no-pub` **1513 passed / 18 failed**（仍是同一批既存失败）；`flutter analyze lib --no-pub` **0 error**；最近装机 APK **2286**（`40,106,940 B` / `SHA-256 BAF6CD2F539D68090422654F27C67D9C66FFDFA64D0D9C89D8A97E4099622086`）。


## 五、2026-12-03 收口：基线更正 + 逐阶段最终状态

### 5.1 先把「18 failed」这个数字改掉

第 2 节与第 4 节都写着「18 failed 是仓库既存失败」，这个数字**后来被证伪**。
在 `f77f7cc` 上开了一个干净的 worktree 重跑同一条命令：

```
git worktree add C:\pt\baseline_f77f7cc f77f7cc
cd C:\pt\baseline_f77f7cc\M3CatVod && flutter pub get && D:\dev\flutter\bin\flutter.bat test
```

| 代码状态 | 结果 |
| --- | --- |
| `f77f7cc`（基线） | **1650 passed / 47 failed** |
| 当时的工作树（`206425c`） | **1674 passed / 47 failed** |
| P6 收口后（`45443e7`，含 `p6_weak_network` 4 + `p6_tmdb_fallback` 3） | **1701 passed / 47 failed**（证据 `docs/evidence/upstream_p6/p6_49_full_suite_after_discover_fix.txt`） |
| 401 兜底补到 search/detail 后（`b860a9a`，`p6_tmdb_fallback` 5） | **1703 passed / 47 failed**（证据 `docs/evidence/upstream_p6/p6_52_full_suite_after_search_detail_fallback.txt`） |

把两份日志归一化（去掉各自根路径，只留 `test/xxx.dart: 用例名`）后比较：
**`identical set: True`**，只在当前出现 0 条、只在基线出现 0 条 —— 没有新增、也没有消失。

P6 收口后再跑一次全量（`45443e7`）：**1701 passed / 47 failed**，逐文件 `[E]` 计数与上表**逐行一致**
（10/9/8/4/4/3/2/2/2/1/1/1），即新增的 27 条全绿、失败集合没被这次改动碰过。

把「401 换内置凭据」补到 `resolve()` 的 search/detail 之后又跑一次（`b860a9a`）：**1703 passed / 47 failed**，
逐文件计数仍是 `10/9/8/4/4/3/2/2/2/1/1/1`（新增两例全绿、失败集合未变）。

47 条的真实分布（与「18」的差别在于：早期只数了部分文件，且把 `[E]` 行当成了装饰）：
| 文件 | 条数 |
| --- | --- |
| `p4_host_dsl_test` | 10 |
| `p4_js_site_client_test` | 9 |
| `p4_js_http_replay_test` | 8 |
| `source_health_e2e_test` | 4 |
| `source_health_test` | 4 |
| `source_health_persistence_test` | 3 |
| `p4_js_category_filters_test` | 2 |
| `vertical_dock_geometry_test` | 2 |
| `l10n_coverage_test` | 2 |
| `app_smoke_test` / `l10n_keys_test` / `player_tracks_test` | 各 1 |

**口径**：本节之后引用全量测试时一律写「当前 N passed / 47 failed（与 `f77f7cc` 同集）」，
不再写「18 failed」。证据：`docs/evidence/upstream_p7/p7_25_full_suite_current_2354.txt`、
`p7_26_full_suite_baseline_f77f7cc.txt`、`p7_27_failure_set_diff.py`、`p7_28_failure_set_diff_output.txt`。

### 5.1.1 更正：那 47 条里有 29 条是「本机缺 QuickJS 动态库」，不是代码问题

`flutter test` 在 Windows 上跑 `p4_host_dsl` / `p4_js_site_client` / `p4_js_http_replay` /
`p4_js_category_filters` 时全部报同一条：

```
Invalid argument(s): Failed to load dynamic library 'quickjs_c_bridge.dll':
The specified module could not be found. (error code: 126)
  package:flutter_js/quickjs/ffi.dart 118:26  _qjsLib
```

这个 DLL 就在 pub 缓存里，只是不在进程的搜索路径上：
`C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\flutter_js-0.8.7\windows\shared\quickjs_c_bridge.dll`。
把它加进 PATH 再跑同一套命令：

```powershell
$env:PATH = "$env:PATH;C:\Users\Administrator\AppData\Local\Pub\Cache\hosted\pub.dev\flutter_js-0.8.7\windows\shared"
D:\dev\flutter\bin\flutter.bat test
# → 1736 passed / 18 failed
```

失败的 18 条：`source_health_test` 4 / `source_health_e2e_test` 4 / `source_health_persistence_test` 3 /
`vertical_dock_geometry_test` 2 / `l10n_coverage_test` 2 / `app_smoke_test`、`l10n_keys_test`、
`player_tracks_test` 各 1。

**这也解释了「18」与「47」的来历**：早前那批数字是在 DLL 可见的环境里跑的（18 条），
后来同一台机器上 PATH 少了这一项（47 条）。两边**不是代码回归**，是运行环境差异；
47 − 29 = 18，正好对上。证据 `docs/evidence/upstream_p6/p6_53_full_suite_with_quickjs_on_path.txt`。

剩下 18 条的性质（health 那 11 条已修，余 7 条留作下一轮）：

| 文件 | 现象 | 初判 |
| --- | --- | --- |
| `source_health*` 11 条 | **11 条全修**：冷却窗口常量早从 24 h 收到 30 min（`lib/catvod/source_health.dart:77` 注释写明缘由），但三个测试文件仍按 24 h 写边界，且 `store.canParticipate()` 走挂钟、用例时间轴固定在 2026-11-10 → 一律按 30 分钟重写边界、需要处改用 `canParticipateAt(now: …)`；`source_health_e2e_test.dart` 的 1/3 号原来用「spider 延迟 300 ms 返回空」冒充超时，而前台预算到点只记 `unknown`（`aggregate_search_coordinator.dart` 的 P3-2/N2 规则），改为抛真实 `SiteTimeout` 后才真正降级。三套件现 **71 passed**（`docs/evidence/upstream_p6/p6_54_health_suites_after_clock_fix.txt`） |
| `vertical_dock_geometry_test` 2 条 | 行几何断言 | 与 P11 窄屏 dock 改动相关，需重算期望 |
| `l10n_coverage_test` 2 条 / `l10n_keys_test` 1 条 | `pan.*` 键缺失、`mine_view.dart` 仍有中文字面量 | 真实 i18n 欠账 |
| `app_smoke_test` 1 条 | `WebViewPlatform.instance` 未设置 | 测试夹具缺桩 |
| `player_tracks_test` 1 条 | 加载失败 | 需看首个 error |

### 5.1.2 health 修完之后的全量：1747 passed / 7 failed

三个 health 文件修完（含把 e2e 的"假超时"换成真实 `SiteTimeout`）后，用同一套带 QuickJS 的 PATH 重跑全量：

```powershell
D:\dev\flutter\bin\flutter.bat test
# → 1747 passed / 7 failed
```

剩下的 7 条与 §5.1.1 表里那四项一一对应，**没有新增**：
`app_smoke_test` 1、`l10n_coverage_test` 2、`l10n_keys_test` 1、`player_tracks_test` 1（加载失败）、`vertical_dock_geometry_test` 2。
证据 `docs/evidence/upstream_p6/p6_55_full_suite_after_health_fix_1736_to_1747.txt`；再补 4 条线路 chip 用例后为 **1751 passed / 7 failed**（`p6_56_full_suite_after_line_chips_1751.txt`），失败集不变。

结论：**仓库里"既存红灯"从 47 → 7，且这 7 条都不是本轮改动引入的**；下一步逐条定性（i18n 欠账、dock 几何期望、WebView 桩、player_tracks 加载失败）。

### 5.1.3 剩余 7 条全部结案：1755 passed / 0 failed

那 7 条不是"再放一放"，每一条都能落到具体原因，且**六条是测试自身过期、两条是产品缺陷**：

| 用例 | 真正原因 | 处理 |
|---|---|---|
| `player_tracks_test` 加载失败 | 文案层已迁到 `lib/ui/player/panels/track_text.dart`，API 变成 `audioSummaryOf(PlayerTracks, AppStrings)` / `audioTrackLabelOf(track, index, s)` / `audioTrackDetailOf(track, s)` / `videoTrackLabelOf(track, index, s)`，旧测试还在调已删除的顶层函数与 `PlayerTracks.audioSummary` | 按新 API 重写，7 passed（模型层只留数据、拼串交给文案层，这样七语言才能一起走） |
| `vertical_dock_geometry_test` t=0.62 | 收起档 `labelExtent <= 0` 时标签**根本不渲染**，`getSize` 空 finder 抛 `Bad state: No element` | 改为 `expect(labels, findsNothing)` |
| `vertical_dock_geometry_test` press lift | `verticalLensRect` 的 cross 上界是 `geometry.thickness - 2`，实测 58→64 正好顶格，断言 `> rest.width+6` 永远不可能成立 | 改为 `greaterThanOrEqualTo`，并在注释写明上界来源 |
| `l10n_coverage_test` `pan.*` 未定义 | 文案表早已按领域拆成六张（surface/detail/discover/search/more/pan），`AppStrings.id` 依次查这六张，用例只查 `kSurfaceStrings` | 新增 `_allTables()` 合并六表后再查 |
| `l10n_keys_test` + `l10n_coverage` 中文字面量 | `lib/ui/detail/unified_detail_view.dart` 30 处中文，其中 `_s(context).id('查看集数')` 这类是**拿中文当 key**，任何语言下都原样返回中文（真 i18n 缺陷） | 新增 35 个 `detail.*` 键（七语言）+ `mine.siteRuntimeDiag`/`mine.tmdbProbe*`；`detail.episodes` 的 zh 是「选集」，另立 `detail.viewEpisodes` 给「查看集数」 |
| `app_smoke_test` WebView 断言 | `QuarkWebHost` 挂在应用根部，`initState` 里就 `WebViewController()`；单测没有 `WebViewPlatform.instance` → 整个外壳构建被断言拖崩 | **产品侧修**：`WebViewController? _web`，`WebViewPlatform.instance == null` 时不建 WebView、`build` 返回 `SizedBox.shrink()` |
| `app_smoke_test` dock 标签 | dock 标签是画出来的，`find.text('搜索')` 找不到；且 dock 已 5 格，旧的 0.625 命中第 4 格 | 点最右一格并断言 `dock.selectedIndex == dock.destinations.length - 1` |
| `app_smoke_test` 109px 溢出 | **产品缺陷**：`lib/ui/mine/mine_row.dart` 非堆叠行里「行尾值 + 次要动作」这一簇没有宽度上限，360dp 下 `Cloud drive accounts / Not signed in / Re-authorize` 撑到 397px（容器 288px） | 把这一簇整体包进 `ConstrainedBox(maxWidth: 屏宽 × 0.55)`，两者各自 ellipsis；`p11_mine_row_gutter_test` / `p11_mine_row_narrow_test` 无回归 |

结果（同一套带 QuickJS 的 PATH）：

```powershell
D:\dev\flutter\bin\flutter.bat test
# → 1755 passed ~9 (skipped) / 0 failed
```

证据 `docs/evidence/upstream_p6/p6_57_full_suite_all_green_1755.txt`。这是本仓库第一次全绿：从最初的 **47 failed** → 7 → **0**。


### 5.2 证据清点（每阶段 ≥10 项）

| 阶段 | 证据文件数 | 目录 |
| --- | --- | --- |
| P3 | 23 | `docs/evidence/upstream_p3/` |
| P4 | 57 | `docs/evidence/upstream_p4/` |
| P5 | 18 | `docs/evidence/upstream_p5/` |
| P6 | 15 | `docs/evidence/upstream_p6/` |
| P7 | 28 | `docs/evidence/upstream_p7/` |
| P8 | 58 | `docs/evidence/upstream_p8/` |
| P9 | 19 | `docs/evidence/upstream_p9/` |
| P10 | 39 | `docs/evidence/upstream_p10/` |
| P11 | 72 | `docs/evidence/upstream_p11/` |

### 5.3 各阶段最终状态

| 阶段 | 结论 | 仍未闭合的项（不粉饰） |
| --- | --- | --- |
| P3 | **PASS** | 海报 Hero 共享元素 **PARTIAL**（同 tag 重复会抛异常，主动放弃） |
| P4 | **PASS** | EPG 跨天刷新 **NOT TESTED**（需要跨零点）；分类条 `_loadMore` 的重叠样本 **NOT TESTED** |
| P5 | **PASS** | 跨源同集真机端到端 **PARTIAL**（订阅里同一作品只有单源）；265 集分页/倒序已真机验 |
| P6 | **PASS** | 弱网先在客户端层量化（`97bbdfc`：51 / 2531 / 8003 ms 三档 + 检索缓存命中 0 请求），再于 **真机**用夹具复验三档（`UPSTREAM_P6_WEAK_NETWORK.md` §9：`ms=0` 基线、`ms=2500` 慢但无报错、`ms=12000` 挂死）；顺带修掉「`discover()` 不带凭据」「401 不换凭据」「超时把 `TimeoutException` 原文贴给用户」三个真 bug（`d752ff6`、本轮 `_failureFeed`）；401 兜底已在真机跑通（夹具只认内置 Token 时 hero 来自夹具）；仍未闭合：兜底成功后界面不提示「本次使用内置凭据」（`TmdbFeed.usedFallback` 未接 UI）、无线电层真实弱网（飞行模式/隧道） **NOT TESTED** |
| P7 | **PASS** | 「电影 `tag=热门` 只给 6 条」**BLOCKED**（上游限流）；369dp × 3.0 **BLOCKED**（App 把字号钳在 2.0） |
| P8 | **PASS** | 多音轨互切 **PARTIAL**（样本单轨）；低速换流 **PARTIAL**（无网盘直链样本）；HLS 内嵌字幕 **BLOCKED**（`video_player` 平台接口无 text track）；MPV 双内核 **NOT APPLICABLE**（上游 Android 也没有） |
| P9 | **PASS**（链路）/ **PARTIAL**（登录） | 真实扫码登录 **PARTIAL**（无账号，保留人工入口）；凭证过期/多设备/退出清凭据 **NOT TESTED** |
| P10 | **PASS** | 磁盘 JSON 损坏时的可见反馈 **NOT TESTED** |
| P11 | **PASS** | 折叠机「内屏打开」接续动画 **NOT TESTED**（`wm size` 改尺寸没有中间帧，需物理开合） |

**P11 字号那条要特别说清**：系统 `font_scale=3.0` 在 MAZHA 里会按 **2.0** 渲染
（`lib/ui/text_scale.dart:24` `kMaxCombinedTextScale = 2.0`），
所以「369dp × 3.0」不是没测，是**到不了**；护栏在 `test/p11_text_scale_test.dart`。

补记（2026-12-04，APK 2360）：竖版导航栏收缩档图标偏左 9 dp 已修（`lib/ui/navigation_dock.dart` 图标套
`Center`，让整列撑满药丸横向宽度），新增 `test/vertical_dock_icon_center_test.dart`。全量随之来到
**1766 passed / 0 failed**（`docs/evidence/upstream_p11/p11_83_full_suite_after_dock_fix_1766.txt`）。
真机像素测量与修法见 `docs/yxi/UPSTREAM_P11_NARROW_DOCK.md` §6。
### §5.1.4 P6 追平：TMDB 无 VPN（2026-12-04，APK 2364）

- 图片线路对齐上游 PR #268：直连档默认域名改成 `images.tmdb.org`，旧域名 `image.tmdb.org` 保留为候选；`candidates()` 与 `TmdbPicture.fromUrl` 都追加「同尺寸、换官方域名」这一档。
- API 线路新增故障转移：`lib/metadata/tmdb_line_failover.dart`（阈值 2 / 冷却 5 分钟 / 到期自动回主线路）+ `TmdbClient` 拦截器（只在网络层失败时换线）+ `tmdbApiAlternatesFor` 按三档推导候选。
- 单测：`p6_tmdb_image_hosts_test` 6 passed、`p6_tmdb_line_failover_test` 10 passed（含真 socket 换线）。
- 真机 2364 网络探测：官方 API 域名被劫持（解析到 39.109.122.128）、内置反代 18.178.194.147 连不上，**两台图片域名均 200**；发现页在 API 全挂时降级为豆瓣两栏 + 一句人话，不白屏不卡住。
- 如实结论：当前网络下「VPN 关掉 TMDB 全量可用」**没有可达的 API 线路**，要么移植上游 Worker 的 `/v1/*` 协议，要么用户自建中转填「自定义」档。详见 `docs/yxi/UPSTREAM_P6_TMDB_NO_VPN.md`。
- VPN 开/关对照：**BLOCKED**（设备无 VPN 接口，拿不到「开启」那一组）。
- 全量：**1779 passed / 9 skipped / 0 failed**。