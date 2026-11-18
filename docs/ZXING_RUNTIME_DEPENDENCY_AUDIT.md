# ZXing 运行时依赖审计（P0 崩溃专项）

- 日期：2026-11-18
- 触发问题：`java.lang.NoClassDefFoundError: Failed resolution of: Lcom/google/zxing/EncodeHintType;`
- 崩溃现象：订阅下发的混淆 spider（`com.github.catvod.spider.merge.*`）在主线程生成二维码时抛错，`AndroidRuntime` 直接杀进程。

本文件只回答一件事：**ZXing 到底有没有进 release APK，为什么没有。**
结论以 APK 字节内容为准，不以 Gradle 声明为准。

---

## 1. 审计对象与原始留痕

| 项 | 值 |
| --- | --- |
| 工作区 HEAD | `082cc7f72916828bf1fc7f1c161fa2e95ec017f1` |
| 被检 APK | `build/app/outputs/apk/release/app-release.apk`（versionCode 2038） |
| APK 大小 | `18,471,012 B` |
| APK SHA256 | `1B4CC33BE38AB958554496D5EFEA09956D0122B0398D64D6E9848FF87379CBD1` |
| 装机时间 | `2026-11-18 11:16:02` |
| 留痕 | `C:\pt\zx\00_status_before.txt`、`01_diffstat_before.txt`、`02_diff_before.patch`（34,937 B）、`03_gradle_diff.txt` |
| DEX 解包 | `C:\pt\zx\apk2038\classes.dex`（6,967,436 B）、`classes2.dex`（289,456 B） |

审计期间未执行 `git reset / checkout / restore / clean`；B2 的 10 个已改文件与 5 个未跟踪文件原样保留（见第 5 节对照）。

---

## 2. A. Gradle 依赖解析

命令（`android/` 目录）：

```
gradlew.bat :app:dependencyInsight --dependency com.google.zxing --configuration releaseRuntimeClasspath
```

输出（节选，完整留痕 `C:\pt\zx\10_dependency_insight.txt`）：

```
com.google.zxing:core:3.5.4
  Variant runtime:
    | org.gradle.libraryelements | jar          |              |
    | org.gradle.usage           | java-runtime | java-runtime |
    | BuildTypeAttr              |              | release      |
  Selection reasons:
      - By conflict resolution: between versions 3.5.4 and 3.5.3

com.google.zxing:core:3.5.4
\--- project ':kernel'
     +--- releaseRuntimeClasspath
     +--- project ':adapter'
     \--- project ':kernel-vod'
          \--- project ':adapter' (*)

com.google.zxing:core:3.5.3 -> 3.5.4
\--- releaseRuntimeClasspath
```

结论：

1. `com.google.zxing:core` **确实在 `releaseRuntimeClasspath` 上**，最终版本 `3.5.4`。
2. 它本来就由 `android/kernel/build.gradle:35`（`api libs.zxing.core`）引入，并经 `:adapter`、`:kernel-vod` 传递；`app` 里新增的 `3.5.3` 被**冲突解析升级**为 `3.5.4`。
3. 因此「再加一条 Gradle 依赖」对 APK 内容**零影响** —— 这解释了 2037 与 2038 的 APK 大小完全相同（`18,471,012 B`）。

> 依赖已解析 ≠ 类在 APK 里。必须看 DEX。

---

## 3. B. APK 实际内容（决定性证据）

解包 2038 APK，得到 2 个 DEX，直接在字节层统计类描述符出现次数（Latin1 解码 + 精确字符串匹配）：

| 描述符 | classes.dex | classes2.dex |
| --- | --- | --- |
| `com/google/zxing`（整包任意类） | **0** | **0** |
| `com/google/zxing/EncodeHintType` | 0 | 0 |
| `com/google/zxing/BarcodeFormat` | 0 | 0 |
| `com/google/zxing/MultiFormatWriter` | 0 | 0 |
| `com/google/zxing/common/BitMatrix` | 0 | 0 |
| `com/google/zxing/qrcode/QRCodeWriter` | 0 | 0 |
| `okhttp3/OkHttpClient`（对照，已 keep） | 5 | 0 |
| `com/google/gson/Gson`（对照，已 keep） | 3 | 0 |
| `com/fongmi/quickjs`（对照，已 keep） | 178 | 0 |
| `com/github/catvod/spider`（对照，已 keep） | 16 | 0 |

结论：**整个 `com.google.zxing` 包在 release APK 里一个类都没有**，而同样由依赖引入、但有 keep 规则的 okhttp/gson/quickjs/catvod 都在。

这不是「版本不对」，也不是「依赖没解析」——是**类被裁掉了**。

---

## 4. R8 / minify 配置与 mapping

`android/app/build.gradle.kts`（审计时，未改动）：

```
38: buildTypes {
40:     isMinifyEnabled = false        // debug
43:     release {
44:         isMinifyEnabled = true
45:         isShrinkResources = true
46:         signingConfig = signingConfigs.getByName("debug")
47:         proguardFiles(
```

`build/app/outputs/mapping/release/mapping.txt` 存在，`37,715,377 B`（R8 确实跑了）。

ProGuard 规则（改动前）：

| 文件 | 大小 | 是否 keep zxing |
| --- | --- | --- |
| `android/app/proguard-rules.pro` | 1,805 B | **否** |
| `android/kernel/consumer-rules.pro` | 238 B | **否** |
| `android/kernel-quickjs/consumer-rules.pro` | 40 B | **否** |

改动前的 `android/app/proguard-rules.pro` 关键内容是「运行期按名字加载」的保留策略：

```
-keep class com.github.catvod.** { *; }
-keep class com.fongmi.quickjs.** { *; }
-keep class com.m3catvod.catvod.** { *; }
-keep class okhttp3.** { *; }
-keep class okio.** { *; }
-keep class com.google.gson.** { *; }
-keep class org.jsoup.** { *; }
-keep class com.google.common.** { *; }
-keep class com.quickjs.** { *; }
```

这个清单的注释本身写明了动机：

> 订阅下发的 spider jar 是「运行时按名字加载」的，它引用的 okhttp/okio/gson/jsoup 等库类名必须保持原样，否则 R8 改名后会出现 `Failed resolution of: Lokhttp3/OkHttpClient$Builder;`

**zxing 缺失的正是这一条同源策略**：spider jar 在运行期按名字引用 `com.google.zxing.*`，但编译期宿主代码里没有任何一处 import（全仓 `android/**/*.java` + `*.kt` grep `com\.google\.zxing` = 0 命中；`kernel` 只是用 `api` 把它暴露到 classpath），R8 因此认为「无人使用」，在 `isShrinkResources` + `isMinifyEnabled` 下把整包裁掉。

---

## 5. 根因分类

按任务要求的分类逐项判定：

| 候选根因 | 判定 | 证据 |
| --- | --- | --- |
| 依赖没有进入 release APK | **是（主因）** | DEX 中 `com/google/zxing` 0 命中；Gradle `dependencyInsight` 显示 3.5.4 在 `releaseRuntimeClasspath` |
| R8 删除或处理了必要类 | **是（主因，与上条同因）** | `isMinifyEnabled = true` + `isShrinkResources = true`；`mapping.txt` 37.7 MB 说明 R8 生效；ProGuard 无 zxing keep |
| ZXing 已进 APK 但 Spider ClassLoader 不可见 | 否 | 见 `ZXING_CLASSLOADER_ROOT_CAUSE.md`：三条加载路径的 parent 都是 App ClassLoader（parent-first），宿主 DEX 里的类对 spider 可见 |
| ZXing 间接依赖缺失 | 否（当前无证据） | zxing `core` 无运行期必需传递依赖；崩溃点是 zxing 自身类，不是其依赖 |
| 类加载/初始化时序 | 否（当前无证据） | 崩溃为 `ClassNotFoundException` 而非 `ExceptionInInitializerError` |
| 其他 | 备注 | 2038 里 `3.5.3 -> 3.5.4` 的版本升级本身与崩溃无关（两版本都缺席） |

---

## 6. 止血点与最小修复方向

修复必须落在「让类真的进 APK」这一层，而不是再加依赖：

- 在 `android/app/proguard-rules.pro` 补 `-keep class com.google.zxing.** { *; }` 与 `-dontwarn com.google.zxing.**`；
- 保留原有「订阅 spider 运行期按名加载」的整包 keep 策略不变；
- 不动 spider jar、不动订阅配置、不动 ClassLoader 结构、不 catch `Throwable` 掩盖问题。

实际修复与验证见 `ZXING_RUNTIME_FIX_REPORT.md`。
