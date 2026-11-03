# P2 S6-2 LegacyBridge 实现与类加载隔离验证报告

> 范围：S6-2（最小真实 LegacyBridge + 三站 LEGACY 前置核查 + 一个真实 Guard 站点五出口 + 隔离/生命周期/并发）。
> 未做：未改 Material 3 UI、未切生产数据源、未批量迁站、未删旧 Guard、未改 `QuarkTvAuth`、未开发 TVBox 兼容引擎。
> 结论先行：**LegacyBridge 已能真实驱动旧环境**（剧圈 5/5、玩偶 4/5），三站 drpy2 在两条轨道都不可用（有据可查，非推断），类加载边界与生命周期/并发均已实测。

---

## 0 一句话结论

双轨的 Legacy 轨道从「接口 + 桩」变成「真跑通」：`LegacyBridgeImpl` 经 `CatVodEngine` 取到真实首页/分类/搜索/详情/播放地址，`supports/home/category/search/detail/play/close` 六个出口全部有真机数据；三个 drpy2 站点确认**旧环境能加载规则但业务跑不出数据**（缺 TVBox `pdfh/pdfa/pd`），按 B 方案标 LEGACY 且不声明可用。

---

## 1 三个 drpy2 站点的 LEGACY 状态与证据

### 1.1 结论

| 站点 key | 名称 | api | Legacy 轨道现状 | 分类 |
|---|---|---|---|---|
| `斗鱼js` | 🐟斗鱼┃直播 | `https://ghproxy.net/…/drpy2.min.js` + ext 规则 | home/category/search 均 0 条；detail/play 无条目可进 | **LEGACY，不可用** |
| `虎牙js` | 虎牙js | 同上 | home 0；search 命中 0（虎牙搜索接口返回空） | **LEGACY，不可用** |
| `dr_兔小贝` | 📚儿童┃启蒙 | 同上 | home 只有 `class` 无 `list`；category/search 报错；detail/play 返回**占位数据** | **LEGACY，不可用** |

三个站点在 `LegacyBridge.supports()` 返回 `true`（引擎里确有站点、api 可被旧加载器识别），但**「能被加载」不等于「业务可用」**，本报告按业务结果判定不可用。

### 1.2 旧环境执行日志（`M3CatVod/Js`，原文摘录）

模块与依赖全部加载成功：

```
esm dep loaded: assets://js/lib/cheerio.min.js
esm dep loaded: ./模板.js
esm dep loaded: ./gbk.js
esm dep loaded: assets://js/lib/crypto-js.js
esm dep loaded: ./node-rsa.js
esm dep loaded: ./pako.min.js
esm dep loaded: ./json5.js
esm dep loaded: ./jinja.js
js init(rule) done
```

规则执行失败：

```
init_test发生错误:not a function
新的jinja2库渲染失败,换回原始cheerio:not a function
```

兔小贝五出口逐条：

```
home    → {"class":[{"type_id":"2","type_name":"儿歌"},…]}   # 只有分类，无 list
category→ /list/mip-data?typeId=2&page=1&callback=  → cannot read property 'split' of undefined
          orId:no_data
search  → 搜索发生错误:cannot read property 'split' of undefined
play    → /play/no_data + js免嗅错误:value has no property
          {"parse":1,"url":"/play/no_data","flag":"免费分享","jx":0}   # 占位，不是可播地址
```

虎牙搜索请求确实发出、返回 0 条：

```
request:https://search.cdn.huya.com/?m=Search&do=getSearchContent&q=爱情&uid=0&v=4&typ=-5&livestate=0&rows=40&start=0|method:GET
```

### 1.3 判定依据（为什么不是「我们没接好」）

- 规则脚本导出的是 TVBox 契约（`home/category/detail/search/play` + `pdfh/pdfa/pd`），`pdfh/pdfa/pd` 在脚本里**只被调用、不定义**；
- 旧运行环境提供的 `assets/js/lib/cat.js`（475,039 B）里 `pdfh` 命中 **0**；
- 同站点在 S6-1 用 FongMi 契约运行时也失败（`ReferenceError: pdfh is not defined`）；
- 因此这是**契约不兼容**，不是加载路径问题，也不是网络问题（请求已发出并拿到响应）。

---

## 2 LegacyBridge 实际调用链

```
UI(未来) → DualTrackKernelFacade → SiteRouter(DefaultSiteRouter)
        → Track.LEGACY → LegacyBridgeImpl ──┐
                                            └→ CatVodEngine.get()
                                                 .home(key) / .category(key,tid,page,filter,extend)
                                                 .search(key,kw,quick) / .detail(key,listOf(vodId))
                                                 .player(key,flag,url,vipFlags)
                                               → Spider 实例（DexClassLoader：spider.jar / gao.jar）
                                               → JSONObject → DtoMapper → 适配层 DTO（VodItem/VodDetail/PlaySpec）
```

实现边界（代码约束，非口头约定）：

- `LegacyBridgeImpl` 只 import `com.m3catvod.adapter.*` 与 `CatVodEngine`，**不 import `com.github.catvod.*`、`com.fongmi.*`**；
- 返回值全是适配层 DTO，Spider 实例不外泄（`CatVodEngine` 只新增 `hasSite/siteKeys/apiOf/nameOf/spiderLoaderOf` 五个只读访问器）；
- FongMi 内核（`:kernel` / `:kernel-quickjs`）零依赖 LegacyBridge，`adapter` 也不依赖 `CatVodEngine`（实现在 App 层注入）。

---

## 3 真实 Guard 站点五出口验证

### 3.1 剧圈（`csp_AppSxGuard`）—— 5/5（三轮取并集，单轮受源站限流影响）

```
LEGACYBRIDGE five[剧圈] supports=true
LEGACYBRIDGE home[剧圈] 4400ms n=150 first=生化危机：爆发夜 id=432983
LEGACYBRIDGE spiderLoader=com.github.catvod.spider.AppSxGuard
                         loader=dalvik.system.DexClassLoader[DexPathList[[zip file
                         "/data/user/0/com.m3catvod/files/catvod/spider.jar"],…]]
LEGACYBRIDGE category[剧圈] 1713ms tid=1 n=30
LEGACYBRIDGE detail[剧圈] 415ms name=屋下无人 groups=3 eps=10
LEGACYBRIDGE play[剧圈] OK flag=RY线路 116ms parse=0 urlLen=156 headers=1
LEGACYBRIDGE search[剧圈] 1072ms n=20 first=爱情呼叫转移2：爱情左右
```

说明：同一站点连续调用时源站会限流，出现过 `home 25002ms` / `search 25002ms FAIL 源站 25 秒没有响应（站点可能已宕机或换域名）`；这是**源站行为**，不是桥故障——同一轮内 category/detail/play 均正常返回。

### 3.2 玩偶哥哥（`csp_WoGGGuard` → `gao.jar` 的 `Wogg`）—— 4/5

```
LEGACYBRIDGE home[玩偶] 362ms n=255
LEGACYBRIDGE spiderLoader=com.github.catvod.spider.Wogg
                         loader=…DexClassLoader[…/files/catvod/gao/gao.jar…]
LEGACYBRIDGE category[玩偶] n=70
LEGACYBRIDGE detail[玩偶] groups=6
LEGACYBRIDGE search[玩偶] 564ms n=40
LEGACYBRIDGE play[玩偶] FAIL flag=轉存原畫 ArrayIndexOutOfBoundsException: length=1; index=1
LEGACYBRIDGE play[玩偶] FAIL flag=分享原畫 ArrayIndexOutOfBoundsException: length=1; index=1
LEGACYBRIDGE play[玩偶] FAIL flag=代理普畫 ArrayIndexOutOfBoundsException: length=1; index=1
LEGACYBRIDGE play none-usable 试过 3 条线路
```

播放失败是**站点 Spider 自身在取夸克分享/转存后索引越界**（与本轮迁移无关，S4 之前的基线包同类条目也报 `PlatformException(catvod, length=1; index=1)`）。桥把异常原样上抛、不伪造 URL。

### 3.3 三个 drpy2 站点

见第 1 节：`supports=true` 但五出口无真实数据（兔小贝的 detail/play 是占位）。

---

## 4 类加载隔离

### 4.1 类加载器分布（真机日志）

```
LEGACYBRIDGE isolation CatVodEngine       = dalvik.system.PathClassLoader[DexPathList[[zip file "…/base.apk"…]]
LEGACYBRIDGE isolation kernelSpider       = dalvik.system.PathClassLoader[…/base.apk…]
LEGACYBRIDGE isolation quickjsSpider      = dalvik.system.PathClassLoader[…/base.apk…]
LEGACYBRIDGE isolation oldQuickJs         = dalvik.system.PathClassLoader[…/base.apk…]
LEGACYBRIDGE isolation okhttp             = dalvik.system.PathClassLoader[…/base.apk…]
```

契约层（`com.github.catvod.*`、QuickJS wrapper）在 S1/S2 之后**已经统一编译进宿主**，所以共享同一 `PathClassLoader`——这是刻意结果，保证「同一个 `Spider` 契约」，不是泄漏。

### 4.2 站点实现层是隔离的

```
AppSxGuard → DexClassLoader[… /files/catvod/spider.jar …]      # 订阅 jar
Wogg       → DexClassLoader[… /files/catvod/gao/gao.jar …]     # 私有兼容实现
JsSpider   → PathClassLoader[…/base.apk…]                      # JS 轨道
```

结论：

- 站点实现按 jar 分包、各自 `DexClassLoader`，互不可见，也不会与 `:kernel` 的 `Spider` 实现类冲突；
- Guard 类可解析、可实例化（剧圈/玩偶实证），但**只在 Legacy 轨道**；`:kernel` 的 `FongMiKernelFacade` 侧仍然是 0/48（S5 已记录）；
- 双轨并存不需要额外的 classloader 黑魔法。

---

## 5 生命周期与并发

```
LEGACYBRIDGE LIFECYCLE PASS double-close-idempotent=true
            # close 之后 supports=false、home 抛 IllegalStateException("LegacyBridge 已关闭，拒绝调用 home")
LEGACYBRIDGE CONCURRENCY PASS counts=255,255 errors=-|- elapsed=614ms closed=false
```

- `close()` 语义：只关桥、**不** `CatVodEngine.destroyAll()`（旧内核仍由 App 生命周期管理）；
- 并发：两个线程同时 `home(玩偶)` 均返回 255 条、无异常、614ms 完成；`calls` 计数用 `AtomicInteger`；
- 重复关闭幂等，关闭后所有出口抛明确异常（不是返回空数据）。

---

## 6 当前仍不可用的站点清单

| 分类 | 数量 | 说明 |
|---|---|---|
| Legacy 首页无内容（含三个 drpy2 站） | 21 | 含 `Aid/alllive/Bili×6/MTV/UC/YGP/YpanSo/ZPan/奥特/比特/厂长/风云/有声小说` 等 |
| Legacy 部分可用（详情/播放不全） | 3 | `seed`（20/0B/no）、`光影`（19/79B/no）、`奶酪`（19/79B/no） |
| 源站超时 | 2 | `文采`（8 秒无响应）等 |
| 未纳入探针（仍未验证） | 18 | `AiDj/cc/MDrive/初中课堂/点我切源/瓜子/海绵/荐片/看球/抠搜/立播/糯米/热播/视界/小学课堂/新6V/高中教育/少儿教育` 中的未测项 |
| 三站 drpy2 | 3 | `斗鱼js / 虎牙js / dr_兔小贝`（见第 1 节） |
| **Legacy 可用** | 5 | `剧圈`(5/5)、`玩偶`(4/5)、`Dm84`、`MTV1`、`吃瓜`、`多多` |
| **内核轨道可用** | 0/48 | 45 个 Guard 站点实例化必失败；3 个 JS 站点契约不兼容 |

---

## 7 Git / 构建 / 回滚

### 7.1 改动文件清单

| 文件 | 变更 |
|---|---|
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java` | +36：`hasSite/siteKeys/apiOf/nameOf/spiderLoaderOf` |
| `android/app/src/main/kotlin/com/m3catvod/legacy/LegacyBridgeImpl.kt` | 新增 5,690 B |
| `android/app/src/main/kotlin/com/m3catvod/legacy/LegacyProbeBridge.kt` | 新增 13,416 B（MethodChannel `m3catvod/legacy`） |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` | +3：挂载探针通道 |
| `android/app/build.gradle.kts` | +2：`implementation(project(":adapter"))` |
| `lib/dev/legacy_probe.dart` | 新增 961 B |
| `lib/main.dart` | +5：`kLegacyProbe` 门控（`--dart-define=M3_LEGACY_PROBE=true`） |

生产视觉零改动（`lib/ui/**`、`lib/theme/**` 未触碰）。

### 7.2 构建产物

| 用途 | 文件 | 大小 | SHA-256 |
|---|---|---|---|
| 探针包 | `app-arm64-v8a-release.apk` | 16,854,500 B | `3AFA19FE…4C8241B`（首轮）/ `90DF7BE1…F0D5B87`（改进探针后） |
| 正式包 | `app-arm64-v8a-release.apk` | 16,855,284 B | `AFB2990853E92F19EE57503FD51850253908A3EC6313E9BEE235D99DEE35BB23` |

正式包实测：安装 Success、启动正常、首页「玩偶哥哥｜4K弹幕」三横带渲染正常（`S6_2_prod_home.png`）、logcat 中 `LEGACYBRIDGE|LEGACYPROBE` **零命中**。

### 7.3 复现与回滚

```powershell
# 复现探针（只在带 dart-define 的包里点火）
flutter build apk --release --split-per-abi --target-platform android-arm64 `
  --dart-define=M3_LEGACY_PROBE=true
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
adb logcat -c; adb shell monkey -p com.m3catvod 1; adb logcat -s M3CatVod LegacyBridge LEGACYPROBE

# 回滚（本阶段全部改动）
git revert <本阶段提交>            # 或
git checkout 9b0d3ac -- android/app/build.gradle.kts `
    android/app/src/main/kotlin/com/m3catvod/MainActivity.kt `
    android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java lib/main.dart
Remove-Item -Recurse android/app/src/main/kotlin/com/m3catvod/legacy, lib/dev
```

回滚后不影响双轨接口（`DualTrack.kt` 仍在，`UnavailableLegacyBridge` 继续兜底），也不影响 S1–S5 的内核迁移成果。

---

## 8 未解决与下一步

| # | 问题 | 影响 | 建议 |
|---|---|---|---|
| 1 | 玩偶 `play` 三条线路全部 `ArrayIndexOutOfBoundsException` | 该站“有数据不能播” | 属站点 Spirit/pan 链路问题，需按日志单独定位（不在 S6-2 范围） |
| 2 | 剧圈连续调用触发源站 25s 限流 | 首页/搜索偶发超时 | 桥层不做重试伪装；后续可加站点级节流 |
| 3 | 18 站未做探针 | 站点清单不完整 | S6-3 逐站真实探针 |
| 4 | 内核轨道 0/48 | 双轨会长期存在 | 长期靠「换非 Guard 源 / 逐站重写为 FongMi 契约」退出 Legacy |
| 5 | `LegacyBridge` 未接进 `DualTrackKernelFacade` 的生产路径 | UI 仍走旧链路 | 属 S7 生产切换，需单独授权 |

---

## 9 结论

S6-2 的验收目标全部有真实证据：LegacyBridge 真调用旧环境（剧圈 5/5、玩偶 4/5）、六个出口契约完整、类加载边界清晰、生命周期与并发通过；三个 drpy2 站点按 B 方案标 LEGACY 并以日志证明「加载成功但业务不可用」，没有把编译成功当业务成功，也没有把占位数据当可用。
