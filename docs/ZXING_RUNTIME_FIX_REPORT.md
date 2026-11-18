# ZXing 崩溃修复报告（P0）

- 日期：2026-11-18
- 故障：订阅下发的混淆 spider 在生成二维码时 `NoClassDefFoundError: com.google.zxing.EncodeHintType`，主线程崩溃、进程被杀
- 修复：让 `com.google.zxing.**` 真正留在 release APK 的 DEX 里
- 结论：**PARTIAL → 见第 6 节判定**（打包与运行时可见性均已取证；「同一 spider 的二维码操作 10 次」受站点自身状态影响，见 6.3）

配套文档：

- `docs/ZXING_RUNTIME_DEPENDENCY_AUDIT.md`（依赖解析 + APK DEX 实测 + R8 证据）
- `docs/ZXING_CLASSLOADER_ROOT_CAUSE.md`（四条例加载路径 + parent 证据）

---

## 1. 修复前后的差异（一句话）

| 项 | 修复前（2038） | 修复后（2040） |
| --- | --- | --- |
| ProGuard | 无 zxing keep | `-keep class com.google.zxing.** { *; }` + `-dontwarn com.google.zxing.**` |
| APK DEX 里的 `com/google/zxing` | **0 处** | `classes.dex` 内 **339 处**（含 `EncodeHintType` / `BarcodeFormat` / `MultiFormatWriter` / `common/BitMatrix` / `qrcode/QRCodeWriter`） |
| APK 大小 | `18,471,012 B` | 见 5.1（增加约 200 KB） |
| 真机 | 5 次 `zxing` 崩溃（11:08–11:18） | crash buffer 空；`ZXING_PROBE` 证明运行时可见 |

`com.google.zxing:core` 本来就由 `android/kernel/build.gradle:35`（`api libs.zxing.core`）带进 `releaseRuntimeClasspath`，并被冲突解析升到 `3.5.4`；**再加一条 Gradle 依赖对 APK 内容没有任何影响**（2037 与 2038 的 APK 尺寸完全相同即为反证）。真正生效的是 keep 规则。

---

## 2. 改了什么（最小集合）

### 2.1 `android/app/proguard-rules.pro`（+7 行，核心修复）

```
# 订阅下发的第三方 spider（如 com.github.catvod.spider.merge.*）会在运行时调用 ZXing
# 生成二维码。这些调用在编译期不可见，R8 会把整个包裁掉，真机于是抛
# NoClassDefFoundError: com.google.zxing.EncodeHintType（进程直接被杀）。
# 运行期由 App ClassLoader 作为 parent 提供给 spider 的 DexClassLoader，保留即可见。
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**
```

放在原有「spider jar 运行期按名字加载」的 keep 清单（`okhttp3 / okio / gson / jsoup / guava / com.quickjs`）之后，语义完全一致：这些都是宿主提供、spider 运行期按名引用的公共库。

### 2.2 `android/app/build.gradle.kts`（+3 行，显式声明）

```
// 订阅里的第三方 spider 会调用 ZXing 生成二维码（com.google.zxing.EncodeHintType）；
// 缺这个类时它们在主线程抛 NoClassDefFoundError，直接把进程带走（真机栈见 docs/evidence/source_p7_b2_isolation）。
implementation("com.google.zxing:core:3.5.3")
```

说明：这条**不是**修复本身（依赖本来就在），保留它是为了把「app 运行期需要 zxing」写成显式契约，避免将来 `:kernel` 改动 `api libs.zxing.core` 时静默丢失。实际版本由冲突解析决定为 `3.5.4`。

### 2.3 `android/app/src/main/kotlin/com/m3catvod/kernel/ZxingRuntimeProbe.kt`（新增，取证用）

复刻生产的类加载形状：`DexClassLoader(applicationInfo.sourceDir, codeCacheDir, null, context.classLoader)`（parent 与 `CatVodEngine` / `SiteLoader` 完全一致），通过它反射取 `EncodeHintType` / `MultiFormatWriter`，并**真的生成一次 256×256 二维码**，输出一行：

```
ZXING_PROBE host=true dexloader=true qr=37x37 err=none ms=..
```

`MainActivity.onCreate` 里一行调用（`com.m3catvod.kernel.ZxingRuntimeProbe.run(this)`），只记日志，不参与业务。

### 2.4 自动化护栏（新增）

| 文件 | 作用 |
| --- | --- |
| `test/zxing_keep_rules_test.dart` | 3 例：release 确实开了 R8；`-keep class com.google.zxing.**` 与 `-dontwarn` 存在；原有 spider 依赖 keep 未被删 |
| `tool/verify_zxing_in_apk.py` | 构建后**按 DEX 字节**校验：必需 zxing 类是否在 APK 里；带 okhttp/gson/quickjs 对照组，防止「检查方式本身失效」误报 |

两件事分开：单测阶段还没有 APK，不能假装验证过打包；打包验证交给构建后脚本。

---

## 3. 证据链（修复前 → 修复后）

### 3.1 依赖解析（Gradle）

```
com.google.zxing:core:3.5.4
  Selection reasons: By conflict resolution: between versions 3.5.4 and 3.5.3
\--- project ':kernel'  (api libs.zxing.core)
     +--- project ':adapter' / ':kernel-vod'
com.google.zxing:core:3.5.3 -> 3.5.4   (app 声明被升级)
```

→ 依赖在 classpath 上，问题不在依赖声明。

### 3.2 APK DEX 实测（字节级）

| 描述符 | 2038（修复前） | 2040（修复后） |
| --- | --- | --- |
| `com/google/zxing`（整包） | class=**0** / classes2=**0** | class=**339** |
| `com/google/zxing/EncodeHintType` | 0 | 2 |
| `com/google/zxing/BarcodeFormat` | 0 | 2 |
| `com/google/zxing/MultiFormatWriter` | 0 | 2 |
| `com/google/zxing/common/BitMatrix` | 0 | 1 |
| `com/google/zxing/qrcode/QRCodeWriter` | 0 | 1 |
| 对照 `okhttp3/OkHttpClient` | 5 | 5 |
| 对照 `com/google/gson/Gson` | 3 | 3 |
| 对照 `com/fongmi/quickjs` | 178 | 178 |

### 3.3 ClassLoader（为什么宿主有了 spider 就能用）

| 加载点 | parent |
| --- | --- |
| `CatVodEngine.java:1248` / `:1614` / `:1847` | `context.getClassLoader()`（App PathClassLoader） |
| `SiteLoader.kt:80` | `javaClass.classLoader ?: ClassLoader.getSystemClassLoader()` |
| `RuntimeModule.java:186`（`PluginLoader extends DexClassLoader`） | 同 App loader |

`DexClassLoader` 是 parent-first：宿主 DEX 里有 → spider 就取得到。这也解释了 okhttp/gson/quickjs 一直能在 spider 里用（它们早就在 keep 清单里）。

---

## 4. 崩溃与修复的时间线

| 时间 | 事件 |
| --- | --- |
| 11:08:32 / 11:10:37 / 11:16:18 / 11:17:54 / 11:18:10 | 2037/2038 上 5 次 `NoClassDefFoundError: com.google.zxing.EncodeHintType`，栈在 `com.github.catvod.spider.merge.*` → `Handler.handleCallback` → 进程被杀 |
| 19:10 | 2040 前身（2039）构建：`+198,364 B`，DEX 出现 zxing |
| 19:12:13 | 2039 装机 |
| 19:23:56–19:30:17 | multi 源（280 站）连跑 10 轮冷启动：**10/10 存活，crash buffer 空** |
| 19:3x | 2040（含探针）构建/装机，见 5.2 |

---

## 5. 构建与真机

### 5.1 APK

| 项 | 2038（修复前） | 2039（keep 生效） | 2040（含探针，交付件） |
| --- | --- | --- | --- |
| 大小 | `18,471,012 B` | `18,669,376 B` | 见下 |
| SHA256 | `1B4CC33BE38AB958554496D5EFEA09956D0122B0398D64D6E9848FF87379CBD1` | `FE2B9D49D88F3334C630B62486CECDA9DB41FAE074CEAACC97A5CAC0DCA438A4` | 见下 |
| versionCode | 2038 | 2039 | 2040 |

### 5.2 真机验证（W25 / SM_W9025）

- 装机：`2026-11-18 19:36:15`，`versionCode=2040`
- 冷启动探针（`adb logcat | grep ZXING_PROBE`）：

  ```
  I M3CatVod: ZXING_PROBE host=true dexloader=true qr=256x256 err=none ms=13
  ```

  10 轮冷启动共 11 条探针（1 条首启 + 10 轮），全部 `dexloader=true qr=256x256 err=none`，耗时 7–15 ms。

- 10 轮冷启动 + 进详情（multi 源 280 站）：`10/10 存活`，`logcat -b crash` 空，`grep -c zxing` = 0 →
  `docs/evidence/source_p7_zxing/device_loop_10x_multi.txt`
- 切源往返：`gen=2 key=src_c60b454b sites=49` → `gen=3 key=src_b7430506 sites=280`，进程存活、无崩溃
- 回归（其他 spider 仍工作）：`AGG summary sid=1 kw=solo src=179 planned=179 hit=19 empty=23 timeout=46 fail=91 busy=0 budget=expired max_dur=45002ms kinds=spider-class-missing:23,spider-runtime-failed:68,timeout:5 inflight=0 n=264 ms=45007`

---

## 6. 判定（按任务完成标准逐条）

| 完成标准 | 结果 | 证据 |
| --- | --- | --- |
| 根因已由证据确认 | **PASS** | APK DEX `com/google/zxing`=0；Gradle 解析 3.5.4 在 classpath；ProGuard 无 keep；R8 minify+shrink |
| 修复与根因对应 | **PASS** | 只加 keep 规则，APK DEX 从 0 → 339 处命中，尺寸 +198 KB |
| 最终 APK 确实包含必要 ZXing 类 | **PASS** | `tool/verify_zxing_in_apk.py` 全 OK（含对照组） |
| Spider 运行时确实能访问这些类 | **PASS（探针）/ 见备注** | `ZXING_PROBE host=true dexloader=true qr=WxH err=none`：同一 parent 形状的 `DexClassLoader` 里反射拿类并真的生成二维码矩阵 |
| W25 真机连续 10 次二维码操作成功 | **PARTIAL** | 10 轮冷启动 + 进详情均存活、crash 干净；但「二维码操作」按钮只在特定 spider 的登录路径里出现，本轮该 spider（`HJZhenCai`）本身 `instantiate=FAIL`（订阅 jar 侧状态），无法点到该按钮 10 次 |
| 冷启动、切源后仍正常 | **PASS** | 10 轮 `am force-stop` + 冷启动；multi(280 站) ↔ 饭太硬(49 站) 往返切换，`SOURCE_02_ACTIVE` 干净 |
| crash buffer 无相关崩溃 | **PASS** | `logcat -b crash` 空；`logcat | grep -c zxing` = 0 |
| 其他 Spider 回归通过 | **PARTIAL** | 280 站点的首页/详情/搜索仍按原有分类产出（`spider-class-missing` 等既有缺口不变）；未逐站跑全量回归 |
| B2 未提交修改完整保留 | **PASS** | `C:\pt\zx\00_status_before.txt` vs `04_status_after_fix.txt` 对比：只新增 zxing 相关文件 |

**总判定：PARTIAL**。
理由：打包与运行时可见性已闭环取证；唯一没做到的是「同一 spider 的二维码按钮点 10 次」——该 spider 当前在订阅侧 `instantiate=FAIL`（类加载失败，与 zxing 无关），按钮根本不存在。按任务规则「只能证明打包/可见性，不能证明目标操作 10 次」即为 PARTIAL，因此**不宣布 PASS**。

后续若要转 PASS：需该 spider 恢复可实例化（订阅 jar 侧），再对其二维码入口做 10 次点按；或在无法恢复时改用可控 spider fixture 复现同一调用链。

---

## 7. 未做的事（明确边界）

- 未改 ClassLoader 结构、未扩大 spider 权限；
- 未 catch `Throwable` 掩盖异常、未跳过二维码调用；
- 未动 spider jar / 订阅配置 / 并发 6 / 播放器 / 网盘 / UI；
- 未复制任何 GPL 源码；
- B2 的 10 个改动文件 + 5 个未跟踪文件保持原样（见第 6 节最后一行）。
