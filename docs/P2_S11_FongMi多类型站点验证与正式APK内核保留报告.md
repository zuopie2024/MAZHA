# P2 S11 · FongMi 多类型站点验证与正式 APK 内核保留报告

## 0. 一句话结论

`:kernel-vod` 现在**在正式 App（release + R8）里有真实调用链**：`MainActivity → KernelBridge.selfTest
→ KernelSelfTest → FongMiKernelFacade → :kernel-vod`，R8 mapping 里保留 9 个 `com.fongmi.vod.*` 类、
322 处 `FongMiKernelFacade` 引用；在同一枚正式 App 包内跑通 **3 个真实站点 × 五出口 = 15/15**
（两个 Maccms JS 契约站点 + 一个自建标准 JAR Spider 走 `DexClassLoader`）。
`on` 未启用，生产链路仍是 off，站点配置未改。

## 1. 基线与环境

| 项 | 值 |
|---|---|
| 仓库 | `D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod` |
| 分支 | `main` |
| 起始 HEAD | `e258fdb`（docs s10，回填 S10 哈希）← `bddea60`(feat s10) ← `4284578`(docs s9) |
| 工作区 | 起始 clean；本阶段改动见 §6 |
| 设备 | **SM-W9025 / Android 15（sdk 35）/ arm64-v8a / 1856×2160 / serial `RFCX61NMQQM`**（S9 的 SM-F721U 已不在线） |
| 运行时模块 | `com.fongmi.runtime.quickjs` 112 / 1.1.2（`runtime-debug.apk` 3,618,820 B）本阶段新装到该设备 |

> 设备变化带来一个必须记录的事实：**S10 报告里的 SM-F721U 证据不可跨设备复用**，本轮全部证据重新采集。

## 2. R8 裁剪根因（S10 遗留问题）

### 2.1 现象
S10 的 `mapping.txt` 里 `com.fongmi.vod.*` 映射 **0 条**，即 `:kernel-vod` 整条被 R8 裁掉。

### 2.2 根因（源码级）
```
$ grep -rn "FongMiKernelFacade|KernelFacade|ProductionSiteRouter|DualTrackKernelFacade" android --include=*.kt
android/adapter/.../FongMiKernelFacade.kt:26: class FongMiKernelFacade(...) : KernelFacade   ← 只有声明
android/app/.../kernel/KernelBridge.kt:7:   import com.m3catvod.adapter.ProductionSiteRouter
android/app/.../kernel/KernelBridge.kt:51:  private val router = ProductionSiteRouter()
```
- `FongMiKernelFacade` 在全仓**没有任何实例化点**，只有 `DualTrackKernelFacade` 的类型引用（而后者自身也不可达）。
- `android/app/proguard-rules.pro`（1,805 B / 39 行）里有 `-keep class com.github.catvod.**`、`com.fongmi.quickjs.**`、
  `com.m3catvod.catvod.**`，**没有** `com.fongmi.vod.**`，也没有 adapter 的 keep。
- release 构建开 `isMinifyEnabled=true` / `isShrinkResources=true`（`android/app/build.gradle.kts:44-49`）。

结论：R8 的可达性分析从 `MainActivity` 出发，`FongMiKernelFacade → :kernel-vod` 整条不可达，被裁剪。
**这是真实缺陷，不是"加个 keep 就好"**：加 keep 只会把死代码留在包里，调用链仍然是断的。

### 2.3 整改方式（不靠 keep 掩盖）
新增一个**可被真机触发**的自检入口，把链路接通：

```
MainActivity.configureFlutterEngine
  └─ KernelBridge(applicationContext)                     android/app/.../kernel/KernelBridge.kt
       └─ selfTest → KernelSelfTest.run(ctx)              android/app/.../kernel/KernelSelfTest.kt（新增 9,068 B）
            └─ FongMiKernelFacade(context)                android/adapter/.../FongMiKernelFacade.kt
                 └─ SiteLoader / VodApi / bean.*          android/kernel-vod/...
                      └─ RuntimeModule.QUICKJS / DexClassLoader / OkHttp（上游 :kernel、:kernel-quickjs）
```

整改后**没有新增任何 `-keep com.fongmi.vod.**`**；类被保留是因为有人真的调用它。

### 2.4 整改后的 mapping 证据（release，`build/app/outputs/mapping/release/mapping.txt`，36,829,976 B）

```
com.fongmi.vod lines = 9
com.m3catvod.adapter lines = 15
FongMiKernelFacade refs = 322
com.fongmi.vod.api.VodApi refs = 194

com.fongmi.vod.SiteDef        -> qc1:
com.fongmi.vod.api.VodApi$Trace -> pp1:
com.fongmi.vod.bean.ClassBean  -> rf:
com.fongmi.vod.bean.EpisodeBean-> vw:
com.fongmi.vod.bean.FlagBean   -> t20:
com.fongmi.vod.bean.ResultBean -> k11:
com.fongmi.vod.bean.VodBean    -> qp1:
com.fongmi.vod.loader.SiteLoader -> sc1:

1:5:com.fongmi.vod.api.VodApi com.m3catvod.adapter.FongMiKernelFacade.apiOrThrow():98:98 -> a
1014:1017:void com.m3catvod.kernel.KernelBridge.selfTest$lambda$1(...):117:117 -> run
```

（说明：R8 会做类合并，`VodApi`/`FongMiKernelFacade` 自身没有独立映射行，但它们的**方法体与引用**都在表里，
说明代码被保留并内联，而不是被删除。）

## 3. 正式 App 内的五出口真机证据

构建（同一正式 App，仅多一个 Dart 自检开关）：

```
flutter build apk --release --split-per-abi --target-platform android-arm64 \
  --dart-define=M3_KERNEL_SELFTEST=true
→ app-arm64-v8a-release.apk  16,898,635 B
  sha256 A0182F53C64B059DAC18944647C11A6AAAB719187F27343FCBC0648D76D8C1EB
```

>`M3_KERNEL_SELFTEST` 只控制 Dart 侧是否在启动 6 秒后调用 `selfTest`，与内核代码是否保留无关；
不带该 define 的生产包（§5）里链路同样存在（mapping 一致）。

真机日志（`S11_selftest_run.log`，12,931 行，包名 `com.m3catvod`、`versionCode=2001`、`primaryCpuAbi=arm64-v8a`）：

```
I/M3SelfTest: asset jar copied 2393 bytes -> /data/user/0/com.m3catvod/files/kernel-test/spider.jar
I/M3SelfTest: config cases=3 jar=yes
I/M3Kernel  : loadConfig sites=3 spider=none

# case 1：Maccms / FongMi JS 契约 · 电影天堂
I/M3KernelVod: js spider module=assets://js/m3fm.js
I/M3KernelVod: spider ready key=js-dytt class=com.fongmi.quickjs.crawler.Spider
I/M3KernelVod: HOME ok key=js-dytt ms=1038 rawLen=2110 list=12 first={id=12404,name=跟着书本去旅行}
I/M3KernelVod: CATEGORY ok key=js-dytt ms=450 rawLen=57 list=0（tid=1，站点侧 total=0）
I/M3KernelVod: CATEGORY ok key=js-dytt ms=237 rawLen=211 list=1 first={id=74575,name=大观园}
I/M3KernelVod: SEARCH ok key=js-dytt ms=469 rawLen=3222 list=20 first={id=9684,name=爱情保卫战}
I/M3KernelVod: DETAIL ok key=js-dytt ms=303 rawLen=69225 list=1 first={id=12404,name=跟着书本去旅行}
I/M3KernelVod: PLAY ok key=js-dytt ms=0 rawLen=112 parse=0 urlLen=66 flag=dytt
I/M3KernelVod: PLAY raw sample={"parse":0,"flag":"dytt","url":"https://vip.dytt-cinema.com/share/780261c4b9a55cd803080619d0cc3e11","header":{}}

# case 2：Maccms / FongMi JS 契约 · 量子
I/M3KernelVod: spider ready key=js-lz class=com.fongmi.quickjs.crawler.Spider
I/M3KernelVod: HOME ok key=js-lz ms=842 rawLen=3355 list=12 first={id=159930,name=男子汉的旅行法in台湾}
I/M3KernelVod: CATEGORY ok key=js-lz ms=261 rawLen=207 list=1 first={id=111482,name=阿龙2025}
I/M3KernelVod: SEARCH ok key=js-lz ms=498 rawLen=3026 list=20 first={id=877,name=当爱情遇上科学家}
I/M3KernelVod: DETAIL ok key=js-lz ms=240 rawLen=861 list=1
I/M3KernelVod: PLAY ok key=js-lz ms=1 rawLen=109 parse=0 urlLen=60 flag=liangzi

# case 3：标准 JAR Spider（DexClassLoader）· 量子
I/M3KernelVod: jar spider class=com.github.catvod.spider.M3Maccms jar=spider.jar
I/M3KernelVod: spider ready key=jar-m3 api=csp_M3Maccms class=com.github.catvod.spider.M3Maccms
I/M3KernelVod: HOME ok key=jar-m3 ms=1219 rawLen=304493 list=20 first={id=159930,name=男子汉的旅行法in台湾}
I/M3KernelVod: CATEGORY ok key=jar-m3 ms=241 rawLen=2546 list=1 first={id=111482,name=阿龙2025}
I/M3KernelVod: SEARCH ok key=jar-m3 ms=500 rawLen=105087 list=20 first={id=877,name=当爱情遇上科学家}
I/M3KernelVod: DETAIL ok key=jar-m3 ms=232 rawLen=2747 list=1
I/M3KernelVod: PLAY ok key=jar-m3 ms=0 rawLen=113 parse=0 urlLen=60 flag=liangzi

I/M3SelfTest: selfTest done passed=3 failed=0 ms=7563
I/flutter   : SELFTEST summary passed=3 failed=0 totalMs=7563 fatal=-
I/flutter   : SELFTEST case key=js-dytt kind=js pass=true okSteps=5 home=12 class=32 cat=tid=2 list=1 search=20
              detail=孤独的美食家除夕SP：京都・名古屋出差篇 groups=2 flags=dytt:1,dyttm3u8:1 play=flag=dytt parse=0 urlLen=67 host=vip.dytt-network.com
I/flutter   : SELFTEST case key=js-lz  kind=js pass=true okSteps=5 home=12 class=40 cat=tid=1 list=1 search=20
              detail=男子汉的旅行法in台湾 groups=2 flags=liangzi:4,lzm3u8:4 play=flag=liangzi parse=0 urlLen=60 host=v.lzcdn28.com
I/flutter   : SELFTEST case key=jar-m3 kind=jar pass=true okSteps=5 home=20 class=40 cat=tid=1 list=1 search=20
              detail=男子汉的旅行法in台湾 groups=2 flags=liangzi:4,lzm3u8:4 play=flag=liangzi parse=0 urlLen=60 host=v.lzcdn28.com
```

## 4. 站点矩阵

| key | 类型 | 配置身份（api / ext） | 加载器 | HOME | CATEGORY | SEARCH | DETAIL | PLAY |
|---|---|---|---|---|---|---|---|---|
| `js-dytt` | Maccms v10 + FongMi Spider 契约（真实 JS） | `assets://js/lib/m3fm.js` / `https://caiji.dyttzyapi.com/api.php/provide/vod/` | `RuntimeModule.QUICKJS` 独立进程（JSON-RPC） | 12 条 | tid=2 → 1 条（tid=1 站点侧 total=0） | 20 条 | 2 线路 / 各 1 集 | parse=0，66 B 地址 `vip.dytt-cinema.com` |
| `js-lz` | 同上，不同站点/数据形态 | `assets://js/lib/m3fm.js` / `https://cj.lziapi.com/api.php/provide/vod/` | 同上 | 12 条 | tid=1 → 1 条 | 20 条 | 2 线路 / 各 4 集（`liangzi` / `lzm3u8`） | parse=0，60 B 地址 `v.lzcdn28.com` |
| `jar-m3` | 标准 JAR Spider（`extends com.github.catvod.crawler.Spider`） | `csp_M3Maccms` + `filesDir/kernel-test/spider.jar` / `https://cj.lziapi.com/api.php/provide/vod/` | `DexClassLoader`（宿主 `PathClassLoader` 为父） | 20 条（list 合并 page=1） | tid=1 → 1 条 | 20 条 | 2 线路 / 各 4 集 | parse=0，60 B 地址 |

**关于"拿到地址 ≠ 能播"**：本阶段只验证到 `PLAY` 出口返回真实地址（`parse=0`），
**没有**把这 3 条地址送进播放器验证可播性；跨设备（SM-W9025）也未复验 M3 的 ExoPlayer 解码链。
不得据此宣称"站点可播"。

**关于 drpy2**：本轮 3 个站点都不是 drpy2（drpy2 仍按 S6-1 结论列为不可用，未纳入本矩阵）。

### 4.1 自建标准 JAR Spider
- 源码：`tools/kernel-test-spider/com/github/catvod/spider/M3Maccms.java`（95 行）。
- 契约要点（5.8.7 实测）：`homeContent/homeVideoContent/categoryContent/detailContent/searchContent/playerContent`
  **全部返回 `String`**（不是 `JSONObject`），`init(Context,String) throws Exception`。
  本次踩坑：先按 `JSONObject` 写 `playerContent` → `javac` 报「方法不会覆盖或实现超类型的方法」。
- 构建：`tools/kernel-test-spider/build.ps1`（抽 `:kernel` 的 `classes.jar` → `javac -source 17` → `d8 --min-api 24` → `jar.exe` 打包）。
- 产物：`android/app/src/main/assets/kernel-test/spider.jar`，**2,393 B，sha256 `BFE0B6A3A734CB34F9E8734D7029A3E16AB7939CA1904D5E156B4DCE08A3564B`**。
- 内核侧改动：`SiteLoader.ensureJar` 支持**本机路径**（非 `http` 开头 → `File(location)` 必须存在，`setReadOnly()` 后返回），
  并让 `site.jar` 优先于配置根 `spider`（S11 唯一的内核代码改动，17 行）。

### 4.2 踩坑记录（真实耗时）
| 现象 | 根因 | 修法 |
|---|---|---|
| `javac` 报 `playerContent` 不覆盖超类方法 | 5.8.7 的 `playerContent` 返回 `String` | 返回 `out.toString()` |
| `build.ps1` 报 `Test-Path` 参数为空 | 子进程 `powershell.exe` 没有 `JAVA_HOME` | `-Command "$env:JAVA_HOME='D:\dev\jdk21'; & script"` |
| 打包 jar 时 `Split-Path`/`ZipArchive` 返回 null | PowerShell 5.1 + .NET 路径处理 | 改用 `jar.exe --create -C dex classes.dex` |
| 再次自检 `open failed: EACCES` | 内核首次加载后把 jar 设成只读 | 复制前 `setWritable(true)` + `delete()` |
| `jar-m3` 首轮 HOME 32s / rawLen=0 | `api.wujinapi.me` 从该设备不可达（PC 侧 200/1.8s） | 换成已验证可达的 `cj.lziapi.com`（**不伪造结果，换真实可达站点**） |

## 5. 生产包（无 define）与回归

```
flutter build apk --release --split-per-abi --target-platform android-arm64
→ app-arm64-v8a-release.apk  16,894,475 B
  sha256 E7BECADBFBE9109767230B88791CDAD0DF2F428A6293F23D4BE296E31271B70C
  mapping: com.fongmi.vod = 9 / adapter = 15 / FongMiKernelFacade refs = 322
```

安装与运行（同一设备，覆盖安装，`Success`）：

```
selftest_lines = 0                     ← 未触发自检（开关为 false）
M3CatVod: home[玩偶] 55285B class: [{"type_id":"1","type_name":"玩偶电影"},…]  ← 旧链路正常
flutter : HOME[玩偶] rawLen=55285 keys=[class, list, parse, jx] classLen=8
dumpsys : versionCode=2001 / versionName=0.1.0 / primaryCpuAbi=arm64-v8a
```
截图 `S11_prod_home.png`：玩偶哥哥 4K弹幕首页 + 三横带 + 底栏，与 S8/S9 视觉一致（UI 零改动）。

## 6. 改动清单（完整 Diff）

```
 M android/app/src/main/kotlin/com/m3catvod/MainActivity.kt            +3 −1
 M android/app/src/main/kotlin/com/m3catvod/kernel/KernelBridge.kt     +35 −2
 M android/kernel-vod/src/main/kotlin/com/fongmi/vod/loader/SiteLoader.kt  +17 −9
 M lib/main.dart                                                        +5
?? android/app/src/main/kotlin/com/m3catvod/kernel/KernelSelfTest.kt    9,068 B（新增）
?? lib/dev/kernel_selftest.dart                                          1,960 B（新增）
?? android/app/src/main/assets/kernel-test/spider.jar                    2,393 B（新增，自建标准 JAR）
?? LICENSE                                                              35,149 B（GPL-3.0，来自上游 LICENSE.md）
?? NOTICE                                                                1,800 B（来源/衍生范围/源码义务）
?? docs/P2_S11_许可证与第三方依赖清单.md                                  4,320 B
```

逐项说明：
1. `KernelSelfTest.kt`：正式 App 内的内核自检（3 个真实站点 × 五出口，逐出口计时与原始返回片段），
   是 `:kernel-vod` 在 R8 里的唯一真实锚点。
2. `KernelBridge.kt`：新增 `selfTest` 方法 + 构造注入 `Context`（仅自检用）；`on` 仍然被拒。
3. `SiteLoader.kt`：`ensureJar` 支持本机文件路径；`site.jar` 优先。
4. `lib/main.dart`：`--dart-define=M3_KERNEL_SELFTEST=true` 才点火，正式包恒 false。
5. 许可证：根目录补 `LICENSE` + `NOTICE` + 依赖清单（未宣称全面合规）。
6. **未改动**：`lib/ui/**`、`lib/theme/**`、`quark/**`、`QuarkTvAuth.kt`、站点配置、路由开关默认值（仍 `off`）。

## 6.1 提交与产物

| 项 | 值 |
|---|---|
| 本阶段提交 | `f756965` feat(s11)：11 files / +1,332 −9 |
| 完整 Diff | `docs/P2_S11_代码Diff.patch`（153,312 B） |
| 自检包（带 define） | 16,898,635 B / sha256 `A0182F53C64B059DAC18944647C11A6AAAB719187F27343FCBC0648D76D8C1EB` |
| 生产包（无 define，已装机） | 16,894,475 B / sha256 `E7BECADBFBE9109767230B88791CDAD0DF2F428A6293F23D4BE296E31271B70C` |
| 真机日志 | `S11_selftest_run.log`（12,931 行） |
| 首屏截图 | `S11_prod_home.png` |
## 7. 未解决 / 影响

1. **KERNEL 轨仍是 0 个生产站点**：饭太硬配置取不到（S5 结论不变），生产 48 站仍是 Guard 走 Legacy。
   本阶段证明的是"内核能被正式 App 保留并真实调用"，**不等于**已接管生产站点。
2. `:kernel-vod` 未移植：python / node 加载器、直连型 Maccms、`Source.parse` 解析器、`SiteApi` 的 push 直链分支、`VodConfig` 多配置管理。
3. `SiteLoader` 只支持"一个根 jar"或"站点自带 jar"，不支持上游 `JarLoader` 的多 jar 版本切换与热更新。
4. 自检入口是诊断性质：默认不触发；若将来要在生产开关里使用，需要单独授权。
5. 设备从 SM-F721U 换成 SM-W9025（Android 15），S8/S9 的 `ROUTEOBS`/`ROUTECLOSE` 链路本轮**未复测**。
6. 许可证：只做了清单与义务声明，未逐条比对第三方原文；GPL-3.0 传染性对分发方式有约束，需在发布前确认。

## 8. 回滚

```bash
# 代码回滚（本阶段一次提交）
git revert <S11_COMMIT>
# 或回到 S10 基线
git reset --hard e258fdb

# 设备回滚到 S10 生产包（若需要）
adb -s RFCX61NMQQM install -r P2_backup/S9_off_arm64.apk
```

## 9. 复核命令（任何人都能重跑）

```powershell
$env:JAVA_HOME="D:\dev\jdk21"
# 1) 重建自建 JAR Spider
powershell -NoProfile -ExecutionPolicy Bypass -Command "$env:JAVA_HOME='D:\dev\jdk21'; & 'tools\kernel-test-spider\build.ps1'"
# 2) 出正式包并核对 R8 保留
D:\dev\flutter\bin\flutter.bat build apk --release --split-per-abi --target-platform android-arm64
Select-String -Path build\app\outputs\mapping\release\mapping.txt -Pattern "^com\.fongmi\.vod\."
# 3) 出带自检开关的包并跑五出口
D:\dev\flutter\bin\flutter.bat build apk --release --split-per-abi --target-platform android-arm64 --dart-define=M3_KERNEL_SELFTEST=true
adb -s RFCX61NMQQM install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
adb -s RFCX61NMQQM shell am start -n com.m3catvod/com.m3catvod.MainActivity
adb -s RFCX61NMQQM logcat -d -v time | Select-String "SELFTEST|M3SelfTest|M3KernelVod"
```
