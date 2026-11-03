# P2 S9：RouteContext 全链路修复与四轨业务验证报告

> 阶段：P2 / S9　基线提交：`f2a511e`（S8 收尾）　完成日期：2026-11-03
> 设备：SM-F721U / Android 13 (sdk33) / arm64-v8a / 1080×2640
> 纪律：本阶段**没有启用 `on`**、**没有切换生产站点**、没有改 UI 视觉/主题/播放器布局与手势、没有改 `QuarkTvAuth`。

---

## 0. 一句话结论

S9 把 S8 遗留的两件事真正修掉了：**播放链路不再把站点身份写成 `quark`**（改为从详情页生成 `RouteContext` 并一路带到播放页与历史），**CLOSE 会话生命周期真的会触发**（换站 / 退后台 / 进程退出，且支持前台恢复重开）。
四轨验证结果如实记录：LEGACY 有真实数据、DIRECT 与 QUARK 本轮**未拿到端到端成功证据**（源站 403 / 分享为空）、KERNEL 仍无合法可核实配置——这些都写在第 6 节，没有拿"接口存在""编译通过"冒充业务通过。

---

## 1. 基线与提交

| 项 | 值 |
|---|---|
| 起始 HEAD | `f2a511e` feat(s8): unified SiteRoute wiring + probe shadow verification |
| 阶段前置链 | `f2a511e` ← `ca984a5`(S6-2) ← `9b0d3ac`(S7) ← `735cb3e`(S5) |
| 起始工作区 | clean |
| 本阶段提交 | `2c0db8f` feat(s9): route context across detail/play/history + real CLOSE lifecycle（独立提交，只含 S9 改动） |
| 生产代码以外的改动 | 无（`lib/theme/**`、`lib/ui/**` 的视觉/交互未改） |

---

## 2. 修改文件与完整 Diff

`git diff -w --stat`（8 改 1 新，共 +326 / −27；不含新增文件）：

```
 android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt |  41 +++-
 lib/catvod/catvod_repository.dart                               | 148 +++++++++++++++--
 lib/catvod/kernel_route.dart                                    |  13 +-
 lib/providers/catvod_providers.dart                             |  24 +++-
 lib/providers/history_providers.dart                            |  14 ++
 lib/ui/detail/detail_view.dart                                  |  39 +++++-
 lib/ui/detail/pan_play.dart                                     |  46 ++++++-
 lib/ui/player/player_view.dart                                  |  28 ++++
```

新增文件：`lib/catvod/route_context.dart`（`RouteContext`，站点/轨道/指纹/线路/剧集/解析器）。

**完整 Diff**：`docs/P2_S9_代码Diff.patch`（26,612 B，`git diff -w` 原样输出，可直接 `git apply` 复核）。

各文件改了什么：

| 文件 | 改动 | 说明 |
|---|---|---|
| `lib/catvod/route_context.dart`（新） | `class RouteContext{siteKey,track,fingerprint,flag,episodeUrl,vodId,vodName,vodPic,resolver}` + `fromRoute/copyWith/toJson/fromJson/tag` | 唯一上下文载体；`fromRoute(null)` 落 `track='UNKNOWN'`，**不猜轨道** |
| `lib/catvod/catvod_repository.dart` | `_routes`/`_sessionOpen`/`_closing`/`_reopening`/`_applying`；`routeOf`、`closeSession`、`openSession`、`_doClose`、`_ensureSession`、`_dispatch` 改造 | 会话生命周期 + 首次路由表时序 + 并发单飞 |
| `lib/catvod/kernel_route.dart` | `close()` → `Future<int> close({String reason=''})`，返回 epoch | 让 Dart 侧能记录 CLOSE 的会话代数 |
| `lib/providers/catvod_providers.dart` | `AppLifecycleListener(onDetach/onHide/onShow/onResume)`；新增 `siteRouteOfProvider` | 生命周期真触发点 |
| `lib/providers/history_providers.dart` | `WatchRecord` 增 `routeTrack`/`routeFingerprint`（可选，默认 `''`） | 旧记录不清空、不重置 |
| `lib/ui/detail/detail_view.dart` | `_routeFor(context, group, episode)`；`openEpisode`/`openPanEpisode` 传 `route` | 详情 → 播放的上下文起点 |
| `lib/ui/detail/pan_play.dart` | `openOwnQuarkFile(..., required RouteContext route)`；新增 `openQuarkStandalone` | 去掉硬编码 `siteKey:'quark'`；纯网盘入口单独声明 |
| `lib/ui/player/player_view.dart` | `route` 参数、`_context` getter、`LINE_SWITCH`/`PLAY` 日志、历史写 `routeTrack/routeFingerprint` | 只加数据与日志，布局/手势零改动 |
| `android/.../kernel/KernelBridge.kt` | `closed`/`epoch`、`guarded()`、`close(reason)`、`setMode` 重开、`observe` 关闭拒绝 | 原生侧会话语义 |

---

## 3. PLAY 上下文全链路

### 3.1 数据流（代码位置）

```
detail_view.dart  _DetailBody._routeFor()            // 站点 → 路由身份（读 siteRouteOfProvider）
      ↓ RouteContext(siteKey, track, fingerprint, flag, episodeUrl, vodId/vodName/vodPic)
detail_view.dart  openEpisode() / openPanEpisode()   // 打 ROUTECTX stage=DETAIL
      ↓ PlayerView(route: route)
player_view.dart  _context = route.copyWith(flag:_flag, episodeUrl:_episodeId)
      ├─ 首帧：ROUTECTX stage=PLAY  … url.len=… parse=…
      ├─ 切线路/选集：ROUTECTX stage=LINE_SWITCH …（站点与指纹不变，只换 flag/episode）
      └─ 历史：WatchRecord(routeTrack, routeFingerprint)
pan_play.dart     openOwnQuarkFile(route: …) → copyWith(flag:'own', episodeUrl:'quarkown://<fid>', resolver:'QUARK')
```

关键点：

- **站点身份只有一个来源**：`SiteRouteStore`/`RouteCore` 算出的 `SiteRouteInfo`，经 `siteRouteOfProvider` 读；没有就用 `UNKNOWN`，绝不从 flag 文本、URL 前缀或页面名推断。
- **`quark` 不再是站点**：夸克是 `resolver='QUARK'`，站点仍是真实站点（例如 `玩偶`），历史归属因此正确。
- **旧历史兼容**：`WatchRecord` key 仍是 `'siteKey|vodId|flag|episodeUrl'`，两个新字段缺省 `''`；旧 JSON 读回不报错、不清空。

### 3.2 真机证据（probe 包，`S9_probe_final.log` 同批运行）

```
ROUTECTX stage=DETAIL site=奶酪 track=LEGACY fp=6cad89a61c1efdc0 flag=dyttm3u8 resolver=NONE
ROUTECTX stage=PLAY   site=奶酪 track=LEGACY fp=6cad89a61c1efdc0 flag=dyttm3u8 resolver=NONE url.len=110 parse=0
ROUTECTX stage=DETAIL site=剧圈 track=LEGACY fp=082838bfd645813b flag=RY线路 resolver=NONE
ROUTECTX stage=PLAY   site=剧圈 track=LEGACY fp=082838bfd645813b flag=RY线路 resolver=NONE url.len=156 parse=0
ROUTECTX stage=LINE_SWITCH site=剧圈 track=LEGACY fp=082838bfd645813b flag=LZ线路 resolver=NONE
```

- 换站后站点身份跟着变（奶酪 → 剧圈），指纹不同，`track` 都是 LEGACY（都在已验证表内/外如实反映）。
- **T10 核心**：切线路后 `site`/`track`/`fp` 三项完全不变，只有 `flag` 从 `RY线路` 变 `LZ线路` —— 上下文没有被线路切换冲掉。

### 3.3 播放器真实表现（不美化）

- 剧圈 `RY线路`/`LZ线路` 拿到的地址是 `tx:` 协议（腾讯 vid），ExoPlayer 直接报：

```
ExoPlayerImplInternal: Caused by: java.lang.IllegalArgumentException: invalid port: -1
PLAYER init failed: PlatformException(VideoError, Video player had error tx: Source error, null, null)
```

  → 这是**站点给的数据本身不可播**（S7 审计里"拿到 URL ≠ 能播"的现场证据），路由层没有伪造成功。剧圈在 `VerifiedSites` 里记的 `PLAY` 只代表"地址可取"，报告不改这个口径，另行登记为限制。

- 玩偶的 `轉存原畫#01` 分享在本轮返回：

```
PANPLAY save share.len=12 needLogin=null ok=false msg=分享里没有视频文件
PANPLAY failed: 分享里没有视频文件
ROUTECTX stage=DETAIL site=玩偶 track=LEGACY fp=f8722405297324bd flag=轉存原畫#01 resolver=NONE
```

  → 站点侧分享为空，**QUARK 的端到端播放本轮没拿到证据**（见 §6.3）。

---

## 4. CLOSE 生命周期

### 4.1 语义与触发点

| 事件 | 是否关闭会话 | 代码位置 | 理由 |
|---|---|---|---|
| 页面退出（返回详情/首页） | 否 | —— | 页面退出 ≠ 会话结束，否则每次返回都断观测 |
| 换站 | 是（`switch:<旧站>`） | `catvod_repository.dart` `_dispatch` | 旧站上下文结束，先 CLOSE 再开新会话 |
| App 退后台（HOME/切走） | 是（`hide`） | `AppLifecycleListener.onHide` | 真会话边界 |
| App 进程退出/被系统回收 | 是（`detach` / `app_exit`） | `onDetach`、`ref.onDispose` | 收尾 |
| App 回前台 | 重开（`show`/`resume`） | `onShow`/`onResume` → `openSession` | 与 close 对称，否则关了不重开 |
| 重复 close | 幂等跳过 | `closeSession` 早返回 + `_doClose` 收 `session_closed` | 并发多次调用不重复计数 |

原生侧：`KernelBridge.close(reason)` 清 `lastObserved`、`closed=true`、`epoch+1`，并**保留站点表/路由表**（配置派生，跨会话有效）；关闭后再 `observe/setConfig/probeAll` 会返回 `session_closed` 错误码，`setMode(off|probe)` 才重开。

### 4.2 真机证据（`S9_probe_final.log`，13:26 一轮完整生命周期）

```
ROUTEOBS key=玩偶 stage=HOME     track=LEGACY … fp=f8722405297324bd     ← 首个 HOME 就有轨道（时序已修）
ROUTE open reason=resume ok=true
ROUTEOBS key=玩偶 stage=CLOSE    track=LEGACY …                          ← 换站触发
ROUTECLOSE reason=switch:玩偶 epoch=1 routes=48
ROUTE close reason=switch:玩偶 key=玩偶 epoch=1
ROUTEREOPEN mode=probe epoch=1 routes=48
ROUTE reopen want=probe got=probe ok=true
ROUTEOBS key=点我切源 stage=HOME track=LEGACY verified=- fp=6d3e66df1935233c
ROUTEOBS key=点我切源 stage=CLOSE track=LEGACY verified=- …
ROUTECLOSE reason=hide epoch=2 routes=48                                 ← 退后台触发
ROUTE close reason=hide key=点我切源 epoch=2
ROUTEREOPEN mode=probe epoch=2 routes=48                                 ← 回前台重开
ROUTE open reason=show ok=true
ROUTE open reason=resume ok=true
```

对比修复前的原始缺陷（同一设备，13:07 那轮）：

```
ROUTECLOSE reason=switch:剧圈 epoch=3 routes=48
ROUTECLOSE reason=switch:剧圈 epoch=4 routes=48      ← 同一次换站关了三次
ROUTECLOSE reason=switch:剧圈 epoch=5 routes=48
ROUTE reopen want=probe got=probe ok=true    （同一毫秒 6 条）  ← 重开也并发
ROUTE close failed reason=switch:MDrive: PlatformException(session_closed …)  ← 关已关的会话报错
ROUTEOBS key=剧圈 stage=HOME route=missing    ← close 清表导致换站后观测丢失
```

### 4.3 本轮修掉的 5 个真 bug

1. **CLOSE 从未触发**（S8 遗留）：新增 `AppLifecycleListener` 与 `_dispatch` 的换站分支，`stage=CLOSE`/`hide` 均实测出现。
2. **close 并发重复**：`_closing` 单飞，第二个调用并入同一 future（`ROUTE close joined`），真机从"3 次"降到"1 次"。
3. **reopen 并发重复**：`_reopening` 单飞，同毫秒多条 `ROUTE reopen` 消失。
4. **关已关的会话报错**：`_doClose` 捕获 `PlatformException(code=session_closed)` 视为幂等成功，不再打 `close failed`。
5. **首个 HOME 观测丢失**：`applyConfig` 的路由计算原本 `unawaited`，首页请求先到 → `route=missing`；改为 `_applying` 让第一个业务入口等这一次算完，真机首帧即带 `track=LEGACY … fp=…`。

另外原生侧 `close()` 原本会清空 `sites/routes`，导致换站后新站观测成 `missing`；改为只清去重表、保留路由表（路由是配置派生 + 带指纹，跨会话有效）。

---

## 5. T7 / T8 / T10 结果

| 用例 | 结果 | 证据 |
|---|---|---|
| **T7** 连续切换站点（玩偶→点我切源→玩偶→剧圈→奶酪→立播） | **PASS** | 每次换站：`stage=CLOSE`（旧站）→ 单条 `ROUTECLOSE epoch=n` → `ROUTEREOPEN` → 新站 `stage=HOME` 带正确指纹；各站首页真实返数据（玩偶 55,576 B / 点我切源 10,652 B / 奶酪 100,706 B / 剧圈 27,840 B） |
| **T8** 并发搜索 / 取消搜索 / 超时 | **部分（记录限制）** | 搜索页实测产生 `ROUTEOBS key=玩偶 stage=SEARCH`（聚合搜索走统一入口），但本机 `adb input text` 无法输入中文关键词，无法自动化"边搜边取消/超时"的量化场景；改为**代码路径核对**：`aggregateSearchProvider` 单站 12s 超时、`sites.take(24)` 未改，`_dispatch` 只加观测不改变取消语义。**未声称通过** |
| **T10** 播放线路切换 + 上下文保持 | **PASS** | `ROUTECTX stage=LINE_SWITCH site=剧圈 track=LEGACY fp=082838bfd645813b flag=LZ线路`，站点/轨道/指纹与切换前一致，仅 flag 变化 |

---

## 6. 四轨验证结果

### 6.1 LEGACY（真实数据，今日复测）

| 站点 | 轨道 | 今日实测 |
|---|---|---|
| 玩偶 `csp_WoGGGuard`（gao.jar） | LEGACY（已验证 HOME/CATEGORY/SEARCH/DETAIL） | 首页 55,576 B；详情 6 线路；`play` 仍失败：`轉存原畫#01` 分享为空（`分享里没有视频文件`），与前几轮 `ArrayIndexOutOfBoundsException: length=1; index=1` 同源——**站点侧数据问题，如实记录，不伪造成功** |
| 剧圈 `csp_AppSxGuard` | LEGACY（5 出口） | 首页 27,840 B；详情（屋下无人）3 线路；`PLAY` 拿到 `tx:` 地址但 ExoPlayer 报 `invalid port: -1`（不可播） |
| 点我切源 `csp_DouDouGuard` | LEGACY（未验证） | 首页 10,652 B，`verified=-`（如实标未验证） |
| 奶酪 `csp_T4Guard` | LEGACY（未验证） | 首页 100,706 B，`PLAY` 得 `tx:` 源同样不可播 |
| 斗鱼js / 虎牙js / dr_兔小贝 | LEGACY（不可用） | 保持 S6-1 结论：`pdfh is not defined`，**未标记可用** |

### 6.2 DIRECT（未验证，源站 403）

```
ROUTEOBS key=立播 stage=HOME track=DIRECT verified=- fp=7f50fc85a3dcf658
MACCMS fallback failed: DioException [bad response]: … status code of 403 …
home[立播] 7790B class: "class":[]  |  list@ <no list key>
HOME[立播] rawLen=7790 keys=[filters, class] classLen=0
```

- 路由判定正确（`track=DIRECT`，来自"Guard + ext 可解析 MacCMS 根"），但 **MacCMS 根返回 403**，首页 0 分类 0 条目 → **DIRECT 五出口本轮无法验证**。
- 11 个 DIRECT 候选站（立播/新6V/MTV/明星/ZPan/易搜/Bili/哔哔演唱会/少儿教育/小学课堂/初中课堂/高中教育）全部沿用"ext 可解析根"作为候选依据，**没有一个被标成已验证**。

### 6.3 QUARK

- 代码层面：`quarkweb/quark_pan/quark_tv_api/QuarkTvAuth` **零改动**；登录态仍走原生 TV 授权与 `__puus` WebView 兜底；播放入口现在携带 `resolver='QUARK'` 与真实站点，历史归属不再写成 `quark`。
- 真机层面：本轮点了玩偶的 `轉存原畫#01`，源站分享为空（`分享里没有视频文件`），因此**没拿到 QUARK 端到端播放证据**；S8 阶段同一路径曾成功（`PANPLAY save ok=true` → `transtek fid=… len=518` → `PLAYER flag=own`）。**本轮记为未复现，而不是通过**。

### 6.4 KERNEL

- `RouteCore` 的 `kernelVerified` 仍为空集：饭太硬配置（`http://www.饭太硬.cc/tv`）在本机与手机均被 360 WAF 拦（12,486 B 诱饵 HTML / sha256 `646f2eb5…`），**拿不到可核实的配置与站点数据**，按授权不做五出口、不以猜测替代。48 站中 `kernel=0`。

---

## 7. 真机 Release APK 与回归

| 包 | 大小 | SHA-256 | 说明 |
|---|---|---|---|
| probe（`--dart-define=M3_KERNEL_ROUTES=probe`） | 16,877,280 B | `F6D8E25A0A16CFF00AEE5D12DBF8A14B95968A889859D94B5DC1737D01FBAFC7` | 本轮所有路由证据来自它；归档 `P2_backup/S9_probe_arm64.apk` |
| off（生产默认，无 dart-define） | 16,877,280 B | `A68045AD5F141F08C14E63E3A213D32A0667B328E6F80EB365E3B4866E1B201A` | 已装回设备；归档 `P2_backup/S9_off_arm64.apk` |

off 包回归（`S9_off_run.log`）：

```
route_log_lines = 0                     ← 路由日志零命中（off 完全静默）
config loaded, sites=48
home[玩偶] 55576B … classLen=8          ← 旧链路照旧
primaryCpuAbi=arm64-v8a / versionName=0.1.0
```

截图：`S9_t7_home.png`（换站后奶酪首页）、`S9_jq_home.png`（剧圈首页）、`S9_player.png`（播放页）、`S9_episodes2.png`（选集/线路面板）、`S9_off_home.png`（off 包首页）。

---

## 8. 未解决问题与影响

| # | 问题 | 影响 | 建议 |
|---|---|---|---|
| 1 | QUARK 端到端播放本轮未复现（源站分享为空） | 无法宣称夸克播放回归通过 | 换一个非空分享的条目复测，或等站点侧数据恢复 |
| 2 | 剧圈/奶酪 `PLAY` 返回 `tx:` 协议地址，ExoPlayer 不可播 | `VerifiedSites` 的 `PLAY` 目前只代表"地址可取" | 后续把"可取地址"与"可播"分成两个能力位；播放器接 `tx:` 需要专有解析（不在 S9 范围） |
| 3 | DIRECT 11 站 MacCMS 根 403 | DIRECT 轨道无业务证据 | 换网络/换 UA 复测根可达性；不可达则降级为 LEGACY 候选 |
| 4 | KERNEL 0 站（饭太硬被 WAF 拦） | 四轨里 KERNEL 仍空跑 | 需要用户提供可核实配置，或等源站恢复 |
| 5 | T8 并发/取消/超时未量化 | 搜索并发下的观测完整性未证 | 引入可自动化的 ASCII 关键词或多语言输入方案后补测 |
| 6 | 页面退出不关会话（设计如此） | 长时间停留时 `CLOSE` 只在换站/后台触发 | 若将来要按页面粒度收敛，需要新增"页面级会话"概念，另立阶段 |

---

## 9. 回滚

```bash
# 回滚本阶段全部代码（保留报告与补丁）
git revert <S9 commit>
# 或直接回到 S8 收尾
git reset --hard f2a511e

# 设备侧恢复生产包
adb install -r "D:\Programs\DeepSeek Harness\ANDMD3\P2_backup\S9_off_arm64.apk"
# 需要完全回到 S8 产物时
adb install -r "D:\Programs\DeepSeek Harness\ANDMD3\P2_backup\S8_off_arm64.apk"
```

`M3_KERNEL_ROUTES` 默认 `off`；即使本阶段代码全部保留，线上行为与 S8 off 包一致（真机已验证 `route_log_lines=0`）。

---

## 10. 本阶段明确没做的事

- 没有启用 `on`（原生 `setMode("on")` 仍返回 `on_not_authorized`）。
- 没有切换任何生产站点、没有批量迁移 48 站、没有删除旧业务实现。
- 没有改 `lib/theme/**`、`lib/ui/**` 的视觉/主题/播放器布局与手势（`detail_view`/`player_view` 只加数据传递与日志）。
- 没有改 `QuarkTvAuth`、夸克登录态、订阅数据。
- 没有把 drpy2 三站标记为可用。
- 没有拿猜测的配置替代饭太硬，也没有伪造站点返回值。
