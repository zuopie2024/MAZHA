# P2 S10：FongMi Kernel VOD 迁移与真实业务闭环

> 阶段：P2 / S10　基线：`4284578`　本阶段只做 KERNEL 轨的真实业务能力，**不启用 on、不切换任何生产站点**
> 验证对象：S6-1 已通过五出口的 Maccms 测试站 `https://caiji.dyttzyapi.com/api.php/provide/vod/`（FongMi 契约脚本 `m3fm.js`）

## 0. 一句话结论

`:kernel-vod` 已把上游 **VOD 业务层（`app.api.SiteApi` + `app.api.loader.*` + `app.bean.{Vod,Flag,Result}`）** 真正移植成独立模块，adapter 退回“只做 DTO 映射”，并在真机上用真实站点跑通 **HOME → CATEGORY → SEARCH → DETAIL → PLAY** 五出口（真实数据、真实耗时、原始 JSON 留证）；M3 生产包仍为 off、零路由日志、48 站点正常。

本阶段**没有**做的事（明确边界）：未启用 on、未切换到任何生产站点、未移植播放器/解析器/嗅探、未接入 py/node loader、未删除任何旧内核或 Legacy 代码、未改 UI/主题/播放器交互、未动 `QuarkTvAuth` 与夸克数据。

---

## 1. 基线核对（开工前）

| 项 | 实测值 |
|---|---|
| HEAD | `4284578`（docs(s9)：pin final commit hash） |
| 提交链 | `1ef8bf4`(S9) ← `f2a511e`(S8) ← `f82a009`(S7) ← `ca984a5`(S6-2) ← `9b0d3ac` |
| 工作区 | clean |
| tag | `m3catvod-pre-fongmi-587-migration` |
| 既有模块 | `:app`、`:kernel`、`:kernel-quickjs`、`:adapter` |
| `:kernel-vod` | **开工时不存在** |

结论：S8/S9 完成的只是“路由基础设施”，KERNEL 轨**从来没有 VOD 业务能力**——`FongMiKernelFacade` 自己在 adapter 里手写 jar/js 加载和 `$$$` 切分，属于“重写 L2”，上游 5.8.6→5.8.7 的 loader 改进永远继承不到。

---

## 2. 源码架构与依赖关系

### 2.1 上游真实分层（`_fongmi_src/TV-8626650e…`）

```
app/ui/**         ← FongMi 原生 UI（本项目不引入）
app/player/**     ← 播放器与解析器（不可源码构建，见 §7）
app/api/SiteApi.java            ┐
app/api/loader/{Base,Jar,Js,Spider}Loader.java  ├─ L2 业务层：站点调用与加载
app/bean/{Vod,Flag,Result,Site}.java           ┘
app/db/**、app/server/**、app/service/**        ← App 层能力（Room/本地服务/后台播放）
catvod/**         ← L1 工具层（bean/crawler/net/runtime/utils），已原样导入为 `:kernel`
```

`catvod` 模块里**没有** `api`、`bean`、`db`、`server`（实测目录不存在），所以 L2/L3 只能在 `app` 模块里找到——这就是 KERNEL 轨一直空着的根因。

### 2.2 本项目模块与依赖

```
:app (M3 Flutter 壳 + MethodChannel)
 ├─ :adapter        只做 DTO 映射 + 路由判定（RouteCore/DualTrack）
 │   ├─ :kernel-vod              ← 本阶段新增（上游 L2 的最小移植）
 │   │   ├─ :kernel              （Spider 契约、net、utils）
 │   │   └─ :kernel-quickjs      （QuickJS runtime 与 Spider 包装）
 │   ├─ :kernel
 │   └─ :kernel-quickjs
 ├─ :kernel / :kernel-quickjs   （C3/C5/C6 已接入的运行时依赖）
 └─ legacy: catvod 自有源码 + CatVodEngine + quark 链路（保持隔离，未被新内核依赖）
```

依赖方向单向：`adapter → kernel-vod → kernel/kernel-quickjs`；`app → adapter`。
**没有任何反向依赖**：`:kernel`/`:kernel-vod` 不 import `com.m3catvod.*`，也不 import legacy `CatVodEngine`。

---

## 3. 已迁移 / 未迁移能力清单

### 3.1 已迁移（`:kernel-vod`，9 个文件 / 28,899 B）

| 文件 | 大小 | 职责 | 对应上游 |
|---|---|---|---|
| `SiteDef.kt` | 1,235 B | 站点定义 key/name/api/ext/jar/type/playerType/header/searchable/filter | `bean/Site.java` 的子集 |
| `bean/VodBean.kt` | 2,665 B | 点播模型 + `setFlags()`（`$$$` 分线路） | `bean/Vod.java:299-305` |
| `bean/FlagBean.kt` | 2,122 B | 线路 + 剧集切分（`#` 分集、`$` 分名址、`%02d` 序号、去重） | `bean/Flag.java:91-99` |
| `bean/EpisodeBean.kt` | 671 B | 剧集(name,url) | `bean/Episode.java` |
| `bean/ResultBean.kt` | 3,863 B | 返回体 parse/url/header/flag/key/playUrl/vod/list/class | `bean/Result.java` |
| `bean/ClassBean.kt` | 440 B | 分类(typeId,typeName) | `bean/Class.java` 子集 |
| `loader/SiteLoader.kt` | 9,037 B | jar/js 两条加载路径、`csp_`/`.js`/`.py`/`node:` 判定、spider 缓存与释放 | `api/loader/{Base,Jar,Js,Spider}Loader` |
| `api/VodApi.kt` | 7,412 B | 五出口 + 原始返回留证（`Trace.rawSample`） | `api/SiteApi.java` 五出口 |
| `build.gradle.kts` | 1,454 B | 模块配置 | — |

刻意保留的上游“怪逻辑”（少一条就会少数据）：
1. `home` 同时调 `homeContent(true)` 与 `homeVideoContent()`，video 列表非空时**覆盖** home 的 list（上游 `SiteApi.java:88-95`）。
2. `play` 对播放结果再跑一次 `vod.setFlags()`（上游 `SiteApi.java:232`）。
3. `detail` 的 id 走 `listOf(id)` 而非字符串。
4. `detail` 返回体是 `{list:[vod]}`、**没有** `vod` 键 → 按上游 `Result.getVod()` 语义回落 `list[0]`（本阶段踩到的真缺陷，见 §4.4）。

### 3.2 未迁移（显式不实现，不伪装成功）

| 上游能力 | 状态 | 原因 |
|---|---|---|
| `Source.get().parse/fetch`、嗅探、`ParseJob` | 未迁移 | 播放器层，§7 单独记录 |
| `proxy://` 代理解析（`Proxy.getUrl`） | 未迁移 | 属播放层；`VodApi` 只回传 header/key |
| `py` / `node:` loader | 抛 `UnsupportedOperationException` | 需要 Python/Node runtime ABI，不在本阶段 |
| `VodConfig` / Room（站点持久化、最近使用） | 未迁移 | 站点来自订阅 JSON，由 Dart 侧持有 |
| `fetchPic` / `setTypes` / `Trans.convert` | 未迁移 | 图片补全、分类补全、繁简转换，属 App 层体验 |
| `push` 直链分支、`preload`、`danmaku`、`action` | 未迁移 | 非五出口最小闭环 |

---

## 4. 真实五出口调用链与证据

设备：SM-F721U / Android 13 / arm64-v8a　宿主：`com.m3catvod.kerneltest`（独立测试包，非生产）
配置：`{"key":"fmtest","name":"M3FM Maccms","type":3,"api":"assets://js/lib/m3fm.js","ext":"https://caiji.dyttzyapi.com/api.php/provide/vod/"}`
调用链：`VodProbe → FongMiKernelFacade(KernelFacade) → VodApi → SiteLoader → QuickJS Spider(m3fm.js) → HTTP → ResultBean → DTO`

日志文件：`S10_vod_probe_run3.log`（run1/run2 一并留档）

### 4.1 HOME

| 项 | 值 |
|---|---|
| 入口 | `facade.home("fmtest")` → `VodApi.home` → `spider.homeContent(true)` + `spider.homeVideoContent()` |
| 参数 | `type=3`（spider 站点） |
| 原始返回 | `rawLen=2057`，见下 |
| DTO | `list=12`、`classes=32`；首条 `{id=83775,name=欲望的陷阱2026,remarks=更新至第49集}` |
| 状态 / 耗时 | ok / **1001 ms** |
| 原始 JSON（截断） | `{"class":[{"type_id":"1","type_name":"电影片"},{"type_id":"2","type_name":"连续剧"},{"type_id":"3","type_name":"综艺片"},{"type_id":"4","type_name":"动漫片"},{"type_id":"6","type_name":"动作片"},{"type_id":"7","type_name":"喜剧片"},{"type_id":"8","type_name":"爱情片"},{"type_id":"9","type_name":"科幻片"}…` |

### 4.2 CATEGORY

| 项 | 值 |
|---|---|
| 入口 | `facade.category("fmtest", tid, "1", false, {})` → `VodApi.category` → `spider.categoryContent(tid,"1",false,{})` |
| 参数 | 探针按 `class` 顺序最多试 4 个 tid（站点侧 `tid=1` 本身为空，不能算内核失败） |
| tid=1（电影片） | `ok` / **406 ms** / `rawLen=57` / `list=0`；原始：`{"page":1,"pagecount":1,"limit":"20","total":0,"list":[]}` |
| tid=2（连续剧） | `ok` / **209 ms** / `rawLen=211` / `list=1`；原始：`{"page":1,"pagecount":1,"limit":"20","total":1,"list":[{"vod_id":"74575","vod_name":"大观园","vod_pic":"https://img.dytt-tupian.com/upload/vod/20251214-1/d7069a0644260b763140efa1dfbf7ab1.jpg","vod_remarks":"已完结"}]}` |
| DTO | `[题名=大观园, id=74575]` |
| 结论 | 分类可用；`selected tid=2`。tid=1 空是站点数据（`total=0`），已在日志里逐条记录，未当成内核 bug |

### 4.3 SEARCH

| 项 | 值 |
|---|---|
| 入口 | `facade.search("fmtest","爱情",false,"1")` → `VodApi.search` → `spider.searchContent(keyword,false)` |
| 参数 | `keyword=爱情, quick=false, page=1` |
| 原始返回 | `rawLen=3222`：`{"list":[{"vod_id":"83533","vod_name":"爱情来了2026","vod_pic":"https://img.dytt-tupian.com/upload/vod/20260726-1/406d6dbcb2a459614a75afdbca4472f2.webp","vod_remarks":"更新至第27集"},{"vod_id":"9684","vod_name":"爱情保卫战",…` |
| DTO | `list=20`；首条 `{id=83533,name=爱情来了2026}` |
| 状态 / 耗时 | ok / **425 ms** |

### 4.4 DETAIL

| 项 | 值 |
|---|---|
| 入口 | `facade.detail("fmtest","83775")` → `VodApi.detail` → `spider.detailContent(listOf("83775"))` → `ResultBean.fromJson` → `vod.setFlags()` |
| 原始返回 | `rawLen=6927`：`{"list":[{"vod_id":"83775","vod_name":"欲望的陷阱2026",…,"vod_play_from":"dytt$$$dyttm3u8","vod_play_url":"第01集$https://play.phimgood.com/share/4fd122953585783d1e67973850a79cde#第02集$https://play.phimgood.com/share/e387385ebe0dbeefed3e8e9f3968aaba#…` |
| DTO | `name=欲望的陷阱2026`、`groups=2`、`flags=[dytt:49, dyttm3u8:49]` |
| 状态 / 耗时 | ok / **223 ms** |
| 踩到的真缺陷 | 首次实现只读 `result.vod`，而 detail 返回体只有 `list` → `DETAIL FAIL null`。修法：`vod = optJSONObject("vod") ?: list.firstOrNull() ?: VodBean()`（对齐上游 `Result.getVod()`）。修复前证据在 `S10_vod_probe_run1.log`，修复后见上表 |

`flags=[dytt:49, dyttm3u8:49]` 同时证明 `FlagBean` 的 `$$$`/`#`/`$` 切分与 `%02d` 序号和上游逐字一致。

### 4.5 PLAY

| 项 | 值 |
|---|---|
| 入口 | `facade.play("fmtest","dytt","第01集",[])` → `VodApi.play` → `spider.playerContent(flag,id,vipFlags)` → `setFlags()` + flag/header/key 回填 |
| 参数 | `flag=dytt`、`id=https://play.phimgood.com/share/4fd122953585783d1e67973850a79cde`（id 就是 DETAIL 里 `第01集$` 后面的地址） |
| 原始返回 | `rawLen=110`：`{"parse":0,"flag":"dytt","url":"https://play.phimgood.com/share/4fd122953585783d1e67973850a79cde","header":{}}` |
| DTO | `parse=0`、`urlLen=64`、`host=play.phimgood.com`、`headers=0` |
| 状态 / 耗时 | ok / **2 ms** |
| 说明 | 这是**真实播放地址**，不是占位；`parse=0` 表示无需解析器。M3 的播放器能不能播这条链，属 §7 的缺口，本阶段不宣称“能播” |

### 4.6 汇总

```
TRACE HOME     ms=1001 ok=true rawLen=2057
TRACE CATEGORY ms=406  ok=true rawLen=57    (tid=1，站点侧空)
TRACE CATEGORY ms=209  ok=true rawLen=211   (tid=2，真实 1 条)
TRACE SEARCH   ms=425  ok=true rawLen=3222
TRACE DETAIL   ms=223  ok=true rawLen=6927
TRACE PLAY     ms=2    ok=true rawLen=110
LOADER jars=[] loaded=1
RESULT PASS totalMs=2275
```

---

## 5. KernelFacade / DTO 适配情况

### 5.1 接口变化（只增不改）

| 文件 | 变化 |
|---|---|
| `KernelDtos.kt` | 新增 `data class SiteClass(typeId, typeName)`（分类页 tid 只能来自内核 `class` 数组，不能猜） |
| `KernelFacade.kt` | 新增 `fun classes(key: String): List<SiteClass> = emptyList()`（带默认实现，旧实现不受影响） |

### 5.2 `FongMiKernelFacade` 重写（−238/+161 行，整文件）

| 之前（S5–S9） | 现在（S10） |
|---|---|
| adapter 自己 `DexClassLoader` / `ensureJar` / `materializeJs` / `RuntimeModule` 装配 | 全部交给 `SiteLoader` |
| adapter 自己切 `$$$`/`#`/`$` | 全部交给 `VodBean.setFlags()` / `FlagBean.parse()` |
| adapter 自己解析 `{list:[…]}`、`{vod:{…}}` | 全部交给 `ResultBean.fromJson()` |
| adapter 自己判空、拼 header | `VodApi` 按上游语义回填 |

facade 现在只剩：订阅 JSON → `SiteDef` 组装、调 `VodApi` 五出口、`ResultBean` → adapter DTO 映射、HOME 结果缓存（分类 tid 与首页同一返回体，避免重复打点）、`close()` 释放。

保留的诊断：`traces()`（含 `rawSample`）、`clearTraces()`、`jarFiles()`、`loadedCount()`、`lastError()`。

---

## 6. 真机 Release APK 验证

### 6.1 测试宿主（真实五出口）

| 项 | 值 |
|---|---|
| 包名 | `com.m3catvod.kerneltest`（独立测试包，不接入生产） |
| 构建 | `:host:assembleRelease`（R8 + debug signing） |
| 产物 | `host-release.apk` 4,880,256 B |
| 依赖 | `adapter-release.aar` 66,558 B + `kernel-vod-release.aar` 45,525 B + kernel/kernel-quickjs AAR + wrapper-java.jar |
| 运行 | `adb shell am start -n com.m3catvod.kerneltest/.VodActivity` → `RESULT PASS totalMs=2275` |

### 6.2 M3 生产包（off）

| 项 | 值 |
|---|---|
| 构建 | `flutter build apk --release --split-per-abi --target-platform android-arm64`（无 dart-define） |
| 产物 | `app-arm64-v8a-release.apk` **16,877,280 B**　SHA-256 `4432ECAD4FDC7A645F1EF124C45017B1999E19FDC9A32C35568B25305EFF0467`（14:55:31） |
| 安装 | `adb install -r` Success，覆盖安装未清数据 |
| 运行 | `config loaded, sites=48`、`home[玩偶] 55537B`、`HOME[玩偶] rawLen=55537 classLen=8` |
| 路由静默 | `M3KernelRoute|ROUTEOBS|ROUTECLOSE` 命中 **0** 行（off 语义正确） |
| 设备属性 | `primaryCpuAbi=arm64-v8a`、`versionCode=2001`、`minSdk=24`、`targetSdk=37` |
| 截图 | `S10_m3_off_home.png`（与 S8/S9 视觉一致） |

### 6.3 必须记录的事实：off 包里 R8 把 kernel-vod 裁掉了

`build/app/outputs/mapping/release/mapping.txt` 里：`com.m3catvod.adapter.*` 有映射（如 `RouteDecision -> i11:`），而 `com.fongmi.vod` **命中 0 条**；APK dex 里也查不到 `com/fongmi/vod/**`。

原因：`KernelBridge` 当前只引用 `KernelFacade` 接口与 `RouteCore`，**没有任何可达调用点实例化 `FongMiKernelFacade`**（on 未授权，故意不接），R8 于是把整条 vod 路径当死代码删掉。

结论（不美化）：**off 包里 VOD 业务代码不参与运行**；本轮五出口证据来自测试宿主的 release 构建（同一批 AAR、同一 R8 配置，探针直接引用 facade，因此未被裁）。等 `on` 授权后由 `KernelBridge` 真正实例化 `FongMiKernelFacade`，这段代码才会进生产 dex。

---

## 7. 播放器依赖缺口与许可证风险

### 7.1 播放器缺口（与 S10 前一致，未解决）

- 上游 `ExoPlayerEngine.java` import 官方不存在的 `DiscMenuController`/`IsoDiscPreparation`/`EndTrimMediaSource`/`SubtitleContent`，**不可源码构建**；`media3/mpv/ffmpeg/exoplayer` 在三个 gradle 文件里 0 命中。
- APK 内以二进制形式提供 12 个 `.so`（含 `libffmpeg.so` 24,435,768 等），`.gitignore` 含 `lib-*.aar`。
- M3 现有播放器是 Flutter `video_player`（ExoPlayer），`player_view.dart:316-318` 只 `networkUrl(url, httpHeaders)`：**没有** `Source` 抽取、没有 `proxy://` 代理、没有 `ParseJob`。
- 因此本阶段只做到“拿到真实播放地址”，**不等同于“能播”**；`tx:` 之类的自定义 scheme（S9 在剧圈 LZ 线路遇到过）M3 播放器直接失败，需播放层缺口补齐后才算闭环。

### 7.2 许可证

| 项 | 结论 |
|---|---|
| 上游 FongMi/TV | `LICENSE.md` 35,149 B = **GPL-3.0** |
| `:kernel` / `:kernel-quickjs` / `:kernel-vod` | 均为 GPL-3.0 衍生代码，整体分发必须遵循 GPL-3.0（提供对应源码） |
| 本仓库根目录 | **没有 LICENSE 文件**（实测 `Get-ChildItem LICENSE*` 为空）→ 合规缺口，建议补 GPL-3.0 全文并声明衍生关系 |
| QuickJS（`libquickjs-wrapper.so`） | MIT（上游 QuickJS），二进制随 AAR 分发，需保留版权声明 |
| jsoup 1.23.2 / OkHttp 5.5.0 / Gson 2.14.0 / kotlinx-coroutines 1.8.1 / AndroidX | MIT / Apache-2.0 / Apache-2.0 / Apache-2.0 / Apache-2.0，与 GPL-3.0 兼容 |
| legacy 自研代码与 `gao.jar`/`fallback.jar` | 属既有资产，本阶段未改动，也未让新内核依赖 |

---

## 8. 完整 Diff / 提交 / 回滚

### 8.1 变更文件

```
 M android/settings.gradle.kts                     +1   include(":kernel-vod")
 M android/adapter/build.gradle.kts                +2   implementation(project(":kernel-vod"))
 M android/adapter/.../KernelDtos.kt               +9   SiteClass
 M android/adapter/.../KernelFacade.kt             +6   classes(key)
 M android/adapter/.../FongMiKernelFacade.kt    −238/+161  改为委托 kernel-vod
 M android/kernel/PATCHES.md                      +31  kernel-vod 移植差异表
 A android/kernel-vod/**                          9 files / 28,899 B
```

（完整 patch 见 `docs/P2_S10_代码Diff.patch`，由 `git diff -w` + `git diff --no-index /dev/null` 新文件合并生成）

### 8.2 提交与回滚

| 项 | 值 |
|---|---|
| 代码提交 | **`bddea60`** feat(s10): port FongMi VOD business layer into :kernel-vod（15 files / +858 −238） |
| 回滚（代码） | `git revert <S10 提交>`，或 `git reset --hard 4284578` |
| 回滚（设备） | `adb install -r P2_backup\S9_off_arm64.apk`（16,877,280 B / `A68045AD…E1B201A`） |
| 回滚（不动生产） | 本阶段没有生产切换动作，回滚只需还原代码与 APK，站点配置无需改动 |

---

## 9. 未解决问题与下一步建议

| # | 问题 | 影响 | 建议 |
|---|---|---|---|
| 1 | off 包里 R8 裁掉 `:kernel-vod`（无可达调用点） | 生产 dex 里没有 VOD 业务代码 | on 授权后由 `KernelBridge` 实例化 `FongMiKernelFacade`，届时复核 mapping.txt 出现 `fongmi.vod` |
| 2 | 播放器层缺口（`Source`/`proxy://`/`ParseJob`/`tx:` scheme） | “拿到地址”≠“能播” | 单独立项做播放器适配（S11 候选），不得用假成功掩盖 |
| 3 | py / node loader 未移植 | 这类站点只能走 LEGACY | 先统计 48 站里有无此类站点，再决定是否移植 |
| 4 | 无 LICENSE 文件 | GPL-3.0 合规缺口 | 补 `LICENSE`（GPL-3.0 全文）+ README 声明衍生关系 |
| 5 | 只验证了 1 个 Maccms 站点（FongMi 契约） | KERNEL 轨覆盖面窄 | 下一步补 2–3 个真实 FongMi 契约站点（非 PROBE）做同口径五出口 |
| 6 | `classes()` 只回传 typeId/typeName | 分类页筛选（filter）未接 | 需要时再移植上游 `Class` 的 filter 字段 |
| 7 | 站点 `type` 一律按 3（spider） | 若订阅里混入 type=0/1 站点会走错 | Dart 侧按订阅真实字段传入，S11 一起做 |

---

## 10. 提交记录

- 代码：**`bddea60`** `feat(s10): port FongMi VOD business layer into :kernel-vod`（15 files changed，+858 −238；含本报告与 `docs/P2_S10_代码Diff.patch`）
- 文档：本文件 + `android/kernel/PATCHES.md` 的 kernel-vod 段

## 附录：证据文件

| 文件 | 内容 |
|---|---|
| `S10_vod_probe_run1.log` | 首轮：DETAIL FAIL（`{list:[vod]}` 未回落）现场 |
| `S10_vod_probe_run2.log` | 修复 vod 回落 + 多 tid 分类尝试后的全绿运行 |
| `S10_vod_probe_run3.log` | 最终取证：五出口 + `RAWJSON` 原始返回 + TRACE |
| `S10_m3_off_run.log` | M3 off 包真机日志（48 站点、零路由日志） |
| `S10_m3_off_home.png` | M3 off 包首页截图 |
| `P2_backup/S9_off_arm64.apk` | 回滚用生产包 |
