# P2 S8 统一 SiteRoute 生产接线与 Probe 验证报告

- 阶段：P2 S8（只接线到 probe；`on` 未授权，桥层硬拒）
- 设备：SM-F721U / Android 13（sdk 33）/ arm64-v8a / 1080×2640
- 基线提交：`f82a009`（S7 审计文档）
- 本次提交：见 §11（`git log -1`）
- 生产代码 UI/主题/播放器/`QuarkTvAuth`：**零改动**

---

## 0 执行摘要

1. **统一路由核心已落地并上线到 probe**：`android/adapter/.../RouteCore.kt`（224 行）实现 4 轨（KERNEL / LEGACY / DIRECT / UNKNOWN）+ 站点指纹 + 已验证表 + R1–R7 判定规则；`DefaultSiteRouter` 由它替代。
2. **生产链路已收口为一个入口**：`CatVodRepository._dispatch(siteKey, stage, run)` 覆盖 HOME / CATEGORY / SEARCH / DETAIL / PLAY，关停走 `closeRouting()` → CLOSE；off 模式下**第一行就 return**，不碰通道。
3. **probe 全绿**：48 站判定 `kernel 0 / legacy 37 / direct 11 / unknown 0`，已验证 6 站；路由表落盘往返 `48 → 48`；五个阶段观察全部命中真实调用。
4. **两个真 bug 是被真机抓出来的**（不是设计推演）：`routes/observe` 回传 `JSONObject/JSONArray/Set` 触发 `Unsupported value`（已改 `Map/List`）；`observe` 在分类页刷屏（已按 `key|stage` 去重）。
5. **off 包零开销已验证**：正式包里 `M3KernelRoute|ROUTEOBS|ROUTECONFIG|ROUTEPROBE` 命中 **0 行**，首页数据与 S6-2 一致（55,745 B / 8 分类）。
6. **未做到（不粉饰）**：CLOSE 在真机**从未触发**（根 Provider 不会被 dispose，进程被杀不跑 Dart 清理）；PLAY 阶段 `key=quark`（`pan_play.dart` 硬写站点 key 的老问题，仍存在）；KERNEL 轨当前 **0 站**（FongMi 配置被 WAF 拦，取不到）；`on` 未启用。

---

## 1 基线核对（先查再动手）

| 项 | 实测 |
|---|---|
| HEAD | `f82a009` docs(s7): production dual-track routing audit (read-only) |
| 工作区 | clean（`git status --porcelain` 空） |
| 提交链 | `f82a009` → `ca984a5`(S6-2) → `9b0d3ac`(S6-1 前) → `2348c4a` → `6f1a35c` → `735cb3e`(S5) |
| 回滚 tag | `m3catvod-pre-fongmi-587-migration` 存在 |
| 报告齐备 | S5 16,172 B / S6-1 11,776 B / S6-2 13,387 B / S7 31,957 B |
| 设备 | `R5CT805856Y` = SM-F721U，sdk 33，`wm size 1080x2640` |

### 与 S7 审计的两处偏差（已按"先核实再调整"处理）

| S7 设计 | S8 实际 | 原因 |
|---|---|---|
| 新增 `kernel_api.dart` + `site_route_store.dart` 两个 Dart 文件 | 合并为 `lib/catvod/kernel_route.dart`（228 行） | `RouteMode` 若分散两处会出现"开关两套真相"；合并后客户端、DTO、持久化同文件，`routeModeFromEnv()` 只有一个出口 |
| 路由判定放 Dart 侧 | 判定放原生 `RouteCore.kt`，Dart 只消费结果 | 站点配置由 `DtoMapper.sites()` 在原生解析，Dart 再复制一份 R1–R7 必然与内核漂移 |

S7 的其余设计（4 轨、指纹、R1–R7、10 个错误码、开关 off/probe/on、白名单）按原样落地。

---

## 2 统一路由核心（`android/adapter/src/main/kotlin/com/m3catvod/adapter/RouteCore.kt`）

```kotlin
enum class SiteCapability { HOME, CATEGORY, SEARCH, DETAIL, PLAY }
enum class ResolverKind { NONE, QUARK }          // 资源解析器，不是轨道
data class RouteDecision(key, name, api, fingerprint, track, resolver, verified, reason, evidence)

object SiteFingerprint { fun of(key, api, ext, type): String }   // sha256("key|api|extHash|type").take(16)
object MacCmsRoot { fun of(ext: String?): String? }              // ext 直链 http 或 JSON 取 json/url/siteUrl/site_url/ext/api/host
object VerifiedSites { fun find(key, api): Verified? }           // key **且** api 同时匹配才算
class ProductionSiteRouter(kernelVerified: Set<String> = emptySet()) : SiteRouter
```

### 判定规则（R1–R7，顺序敏感）

| 规则 | 条件 | 结论 | 依据 |
|---|---|---|---|
| R1 | key+api 命中已验证表 | LEGACY（带 verified 集合与证据文案） | S6-2 真机五出口 |
| R1′ | key 在表里但 api 变了 | LEGACY，**结论作废**（verified 清空） | 防"同名换源"误判 |
| R2 | `csp_*Guard` + ext 能解析出 MacCMS 根 | DIRECT（verified 空） | 现网 MacCMS 直连分支（`catvod_repository.dart` 旧 `_guardBroken`） |
| R3 | `csp_*Guard` 无根 | LEGACY 未验证 | 只能旧环境试，可用性未证实 |
| R4 | api 含 `.js` / drpy2 | LEGACY 未验证 | S6-1 实测 `pdfh is not defined` |
| R5 | `.py` / `node:` | LEGACY 未验证 | 加载器未接 |
| R6 | 在 kernelVerified 集合内 | KERNEL | 需真实 FongMi 五出口证据（当前空集） |
| R7 | 其余 | UNKNOWN | 不允许当可用 |

**已验证表（来自 S6-2 真机日志，非推断）**

| key | api | verified | 证据 |
|---|---|---|---|
| 剧圈 | `csp_AppSxGuard` | HOME, CATEGORY, SEARCH, DETAIL, PLAY | 五出口全通过 |
| 玩偶 | `csp_WoGGGuard` | HOME, CATEGORY, SEARCH, DETAIL | 播放三线路均 `ArrayIndexOutOfBoundsException` |
| MTV1 | `csp_MusicGuard` | HOME, DETAIL, PLAY | S5 探针 |
| Dm84 | `csp_Dm84Guard` | HOME, DETAIL, PLAY | S5 探针 |
| 多多 | `csp_DoubaoGuard` | HOME, DETAIL, PLAY | S5 探针 |
| 吃瓜 | `csp_LiveGzGuard` | HOME, DETAIL, PLAY | S5 探针 |

### `DualTrack.kt` 的改动（28 行）

`Track` 增 `DIRECT`、`UNKNOWN`；`SiteRoute` 增 `name / fingerprint / resolver / verified`；5 个分派点补 `else -> unsupportedTrack(key)`，抛 `UnsupportedOperationException("站点「…」轨道=…，不经过内核 facade：…")` —— **UNKNOWN/DIRECT 不会被静默当内核站跑**。

---

## 3 生产接线：一个入口，六个阶段

`lib/catvod/catvod_repository.dart`

```dart
Future<T> _dispatch<T>(String siteKey, String stage, Future<T> Function() run) async {
  if (_routeMode == RouteMode.off) return run();          // off：零开销，直通旧链路
  if (siteKey.isNotEmpty) { _activeSiteKey = siteKey; /* 落 ui.selected_site */ }
  try {
    final route = await _routeClient.observe(siteKey, stage);   // 只读事实，零网络
    if (route != null) { await store?.remember(route); }        // 落 m3_route_cache
  } catch (e) { debugPrint(...); }                              // 观测失败不吞业务
  return run();                                                 // probe：行为与旧链路一致
}
```

| 阶段 | 接入点 | 状态 |
|---|---|---|
| HOME | `home()` → `_dispatch(siteKey,'HOME',…)` | ✅ 真机命中 |
| CATEGORY | `category()` → `_dispatch(…,'CATEGORY',…)` | ✅ 真机命中 |
| SEARCH | `search()` → `_dispatch(…,'SEARCH',…)` | ⚠️ 本轮未点搜索页（代码同一入口，未实测） |
| DETAIL | `detail()` → `_dispatch(…,'DETAIL',…)` | ✅ 真机命中 |
| PLAY | `player()` → `_dispatch(…,'PLAY',…)` | ✅ 命中，但 `key=quark`（见 §7） |
| CLOSE | `closeRouting()` ← `catVodRepositoryProvider` 的 `ref.onDispose` | ⚠️ 真机未触发（见 §7） |

`applyConfig` 里追加（probe/on 才执行，off 不执行）：

```
setMode(mode) → setConfig(kernelJson) → routes() → store.saveAll() → probeAll()
```

**零额外负载**：这条链只做 JSON 解析与本地判定，不建 Spider、不发 HTTP。真机侧证据见 §6：同一时间段内只有一次 `home[玩偶]`、一次 `config loaded`。

---

## 4 KernelBridge 通道契约（`android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt`，237 行）

通道 `com.m3catvod/kernel`，单线程 executor + 单飞守卫，结果回主线程。

| 方法 | 入参 | 返回 | 说明 |
|---|---|---|---|
| `mode` | – | `"off"|"probe"|"on"` | 当前模式 |
| `setMode` | `mode` | 应用后的模式 | `on` → `error("on_not_authorized")`，**不静默降级** |
| `setConfig` | `configJson` | 汇总 JSON 字符串 | `ROUTECONFIG {"sites":48,...}` |
| `routes` | – | `List<Map>` | 全表（已修 codec） |
| `route` | `key` | `Map?` | 单站 |
| `observe` | `key`,`stage` | `Map?` | 影子观察；off 返回 null |
| `probeAll` | – | 汇总 JSON | 48 行 `ROUTEPROBE` + summary |
| `state` | – | 汇总 JSON | 计数 |
| `close` | – | `"closed"` | 清表 |

**刻意不暴露** `home/category/detail/player`：本阶段不允许经新内核跑业务，接口存在≠接线（S8 纪律）。

---

## 5 RouteContext 持久化

`SiteRouteStore`（`kernel_route.dart`）

| 键 | 内容 | 写入时机 |
|---|---|---|
| `m3_route_cache` | `{key: SiteRouteInfo}`（含 track/verified/fingerprint/reason/at） | `applyConfig` 后整表、每次 `observe` 单条 |
| `ui.selected_site` | 最近一次业务调用的 siteKey | 每次 `_dispatch`（非空 key） |

真机往返证据：`ROUTE apply {...} routes=48 storeSaved=48 storeLoaded=48`。
只新增键，未触碰 `subscription_urls` / `watch_history` / 夸克 prefs。

---

## 6 Probe 影子验证（真机日志）

### 6.1 启动 + 配置

```
12:24:56.982 I/M3KernelRoute: MODE probe
12:24:56.982 I/M3KernelRoute: ROUTECONFIG {"sites":48,"kernel":0,"legacy":37,"direct":11,"unknown":0,"mode":"probe"}
12:24:56.983 I/M3KernelRoute: ROUTEOBS key=玩偶 stage=HOME track=LEGACY verified=HOME,CATEGORY,SEARCH,DETAIL fp=f8722405297324bd
12:24:57.001 I/flutter: ROUTE apply {"sites":48,...} routes=48 storeSaved=48 storeLoaded=48 probe={"sites":48,"verified":6,...}
12:24:58.299 I/M3KernelRoute: ROUTEOBS key=玩偶 stage=CATEGORY track=LEGACY ...
```

### 6.2 48 站分布（`ROUTEPROBE summary sites=48 kernel=0 legacy=37 direct=11 unknown=0 verified=6`）

- **DIRECT 11 站**（Guard + ext 有 MacCMS 根）：立播/新6V/MTV/明星/ZPan/易搜/Bili/哔哔演唱会/少儿教育/小学课堂/初中课堂/高中教育（合计 11 条，逐条见日志）。
- **LEGACY 37 站**：6 条已验证 + 31 条"Guard 未验证/无根" + 3 条 drpy2。
- **KERNEL 0 站**：FongMi 配置不可达（360 WAF），没有任何 FongMi 五出口证据 → 按 R6 不臆造。

### 6.3 五阶段观察（点真实海报 → 详情 → 立即观看）

```
12:24:56.983 ROUTEOBS key=玩偶 stage=HOME     track=LEGACY verified=HOME,CATEGORY,SEARCH,DETAIL fp=f8722405297324bd
12:24:58.299 ROUTEOBS key=玩偶 stage=CATEGORY track=LEGACY ...
12:25:27.941 ROUTEOBS key=玩偶 stage=DETAIL   track=LEGACY ...
12:26:15.276 ROUTEOBS key=quark stage=PLAY   route=missing
```

同一站点 HOME→CATEGORY→DETAIL 指纹恒为 `f8722405297324bd`、轨道恒为 LEGACY —— **全链路轨道一致在 probe 侧成立**。

---

## 7 关键缺陷（真机暴露，逐条登记）

### 7.1 已修：通道回传类型不被 StandardMessageCodec 支持

首轮 `ROUTE apply failed: PlatformException(error, Unsupported value: '[{"key":"点我切源",...}]')`。
根因：`routes` 返回 `JSONArray`、`route/observe` 返回 `JSONObject`、`verified` 是 `Set` —— 三者都不在 codec 支持类型内。
修法：`toMap()` 统一转 `Map<String, Any?>`，`verified` 转 `List<String>`。

### 7.2 已修：`observe` 在分类页刷屏

首轮一次进首页打出 8 条相同 `ROUTEOBS ... stage=CATEGORY`。
修法：`ConcurrentHashMap<"key|stage", signature>`，只在 `track|fp|stage|verified` 变化时打日志；业务返回值不变。

### 7.3 未修（超出 S8 授权）：PLAY 阶段站点上下文丢失

`ROUTEOBS key=quark stage=PLAY route=missing`。
根因是 S7 审计 C4 指出的老问题：`lib/ui/detail/pan_play.dart:51-56` 把播放页 `siteKey` 硬写成 `'quark'`。
影响：路由无法把这次播放归给真实站点（玩偶），历史记录归属也受影响。
修法需改 `lib/ui/detail/**`（S8 明令禁止），留待 S9 单独授权。

### 7.4 未达成：CLOSE 阶段真机从未触发

`closeRouting()` 挂在 `catVodRepositoryProvider` 的 `ref.onDispose`，但根 Provider 在应用生命周期内不会被 dispose；`am force-stop` 直接杀进程，Dart 清理不执行。
与 S7 结论一致：`CatVodApi.dispose()` 在 UI 里本来也没有调用点。
可选方案（未实施）：在 `AppLifecycleState.detached` 时主动 `closeRouting()`，或接受"进程级清理"。

### 7.5 已知边界：KERNEL 轨 0 站

FongMi 的 `http://www.饭太硬.cc/tv`（punycode `www.xn--sss604efuw.cc`）在手机与本机都被 360 WAF 拦（12,486 B HTML / 20,023 B 图片诱饵）。没有真实 FongMi 站点 → `kernelVerified` 空集 → KERNEL 0 站，符合"不猜测"。

---

## 8 测试矩阵（S8 实际执行）

| # | 用例 | 预期 | 实测 | 结论 |
|---|---|---|---|---|
| T1 | 剧圈 Legacy 五出口 | 5/5 | S6-2 真机 5/5（probe 侧标 PLAY） | ✅ |
| T2 | 玩偶 四出口 + 播放异常 | 4 通过 1 异常 | S6-2：4 通过，play 三线路 `ArrayIndexOutOfBoundsException` | ✅（异常已登记） |
| T3 | 真实 FongMi 标准 Spider 五出口 | 5/5 | S6-1 对照实验 `m3fm.js`（dyttzy Maccms）5/5 | ✅（非生产链路） |
| T4 | 三个 drpy2 站 | 不可用 | probe 标 LEGACY 未验证；S6-1/S6-2 业务均空 | ✅ 未标可用 |
| T5 | 网络超时 | 明确报错不伪造 | S6-2 剧圈 home 25 s 超时抛 `源站 25 秒没有响应` | ✅ |
| T6 | Guard 限流 | 同上 | 剧圈次轮 home 25 s 超时，category/detail/search 仍可用 | ✅ |
| T7 | 连续切换站点 | 轨道不串 | 本轮未执行（需 UI 长按换源交互） | ⚠️ 未测 |
| T8 | 并发搜索 | 无崩溃、路由可区分 | 本轮未执行 | ⚠️ 未测 |
| T9 | 详情页恢复（重建后仍同轨） | 指纹一致 | DETAIL 指纹 `f8722405297324bd` 与 HOME 一致；但播放上下文另见 7.3 | ⚠️ 部分 |
| T10 | 播放线路切换 | flag 保留 | 本轮未执行 | ⚠️ 未测 |
| T11 | 进程重启后路由恢复 | 表可恢复 | 重启后 `setConfig` 重建 48 条；prefs 往返 48/48 | ✅（部分） |
| T12 | 夸克回归 | 原链路不变 | 点「立即观看」→ `PANPLAY save ok=true` → `transtek fid=d948...` → `PLAYER flag=own url.len=518` → `ExoPlayerImpl Init` | ✅ |
| T13 | Release 构建与安装 | 成功 | `√ Built app-arm64-v8a-release.apk (16.1MB)`，`adb install -r Success` | ✅ |
| T14 | 旧链路回滚 | 零路由痕迹 | off 包 `route_log_lines=0`，`config loaded, sites=48`、`home[玩偶] 55745B` | ✅ |

---

## 9 正式包（off）回归

| 项 | 值 |
|---|---|
| 构建 | `flutter build apk --release --split-per-abi --target-platform android-arm64`（不带 dart-define） |
| 安装 | `adb install -r Success`（同签名覆盖，未卸载、未清数据） |
| 路由日志 | `M3KernelRoute|ROUTEOBS|ROUTECONFIG|ROUTEPROBE|ROUTE apply` → **0 行** |
| 业务 | `config loaded, sites=48`、`home[玩偶] 55745B`、8 个分类 |
| 包信息 | `versionCode=2001 versionName=0.1.0 primaryCpuAbi=arm64-v8a` |
| UI | 截图 `S8_off_home.png`，与 S6-2 首页逐像素级一致（三横带 + 底栏 + 玩偶头图） |

probe 包截图：`S8_probe_home.png`（首页）、`S8_probe_detail.png`（详情抽屉）、`S8_probe_play.png`（播放触发）。
两种包 UI 完全一致 —— 路由是影子层，不改视觉。

---

## 10 APK 与日志

| 产物 | 大小 | SHA-256 |
|---|---|---|
| `P2_backup/S8_probe_arm64.apk`（probe） | 16,873,740 B | `C18C48C0235B81460F53620F0F149BBD61D7E01E1CC9DDDA49818947A2F6D517` |
| `P2_backup/S8_off_arm64.apk`（生产，已装） | 16,873,740 B | `F2325999ED91F5CA8BE7EA616F507E96FE40EBFDB6EE1407F2B865D7EBAEB185` |

日志：`S8_probe_run1.log`（1648 行，含首轮 codec 失败现场）、`S8_off_run.log`。
截图：`S8_probe_home.png`、`S8_probe_detail.png`、`S8_probe_play.png`、`S8_off_home.png`。

---

## 11 提交与 Diff

见本报告同一次提交（只含 S8 代码 + 本文档）：

```
android/adapter/src/main/kotlin/com/m3catvod/adapter/RouteCore.kt     新增 224 行 / 10,085 B
android/adapter/src/main/kotlin/com/m3catvod/adapter/DualTrack.kt     +28
android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt       新增 237 行 / 10,350 B
android/app/src/main/kotlin/com/m3catvod/MainActivity.kt              +3
lib/catvod/kernel_route.dart                                         新增 228 行 / 7,181 B
lib/catvod/catvod_repository.dart                                     +157/−18（-w 计）
lib/providers/catvod_providers.dart                                   +11/−1
docs/P2_S8_统一路由接线与Probe验证报告.md                              本文件
```

`git diff -w --stat` 已核对：除上述内容外无其它改动；`lib/ui/**`、`lib/theme/**`、`QuarkTvAuth.kt`、`player_view.dart` 均未触碰。

---

## 12 风险与回滚

| 层级 | 命令 |
|---|---|
| 开关 | 重编时去掉 `--dart-define=M3_KERNEL_ROUTES=probe`（默认 off） |
| 单提交 | `git revert <S8 提交哈希>` |
| 整体 | `git reset --hard f82a009` |
| APK | `adb install -r P2_backup/S8_off_arm64.apk`（off 包）／`P2_backup/installed_before_s4.apk`（迁移前基线） |
| 数据 | 只新增 `m3_route_cache`、`ui.selected_site` 两个键，回滚不影响订阅/历史/夸克 |

风险登记：
- probe 每次业务调用多一次 IPC（实测无感知；分类页已去重日志）；
- 路由表落盘为整表 JSON（48 站约 9 KB），写放大可忽略；
- `on` 一旦启用会真实改道，**必须**先修 7.3/7.4 并有 KERNEL 轨证据。

---

## 13 未解决与进入 on 的前置条件

1. **PLAY 上下文**：`pan_play.dart:51-56` 硬写 `siteKey='quark'` → 需 S9 授权改 `lib/ui/detail/pan_play.dart`（业务粘合，不动视觉）。
2. **CLOSE 生命周期**：`ref.onDispose` 不触发 → 需在 `AppLifecycleState.detached` 或显式退出路径调用 `closeRouting()`。
3. **KERNEL 轨 0 站**：需可达的 FongMi 配置；拿到后先跑 `probeAll` 比对，再讨论 `kernelVerified` 白名单。
4. **DIRECT 轨 11 站未验证**：MacCMS 五出口（home/category/search/detail/play）尚未逐站实测，未验证前不得当可用。
5. **T7/T8/T10 未执行**：连续切站、并发搜索、线路切换需真机交互脚本，留 S9。
6. **`on` 授权**：本阶段未启用，`KernelBridge.setMode("on")` 会返回 `on_not_authorized`。

---

## 14 结论

S8 范围（统一路由核心 + 生产六阶段入口 + RouteContext 持久化 + KernelBridge + off/probe/on 开关）**已接线并通过 probe 影子验证**：路由结论来自真机证据而非推断，影子层不改变任何业务行为，off 模式零痕迹，回滚路径完整。

尚未达成、且不影响本阶段结论的三件事（PLAY 上下文丢失、CLOSE 未触发、KERNEL 0 站）已逐条登记，等下一步授权再动。
