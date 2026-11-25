# MAZHA M0-3 —— 单例扫描缺陷修复与宿主 Activity 持有者复核

> 任务 m77671 后续 / M0-3。只定位，不修复泄漏、不做接管、不改 Dialog 行为、`hostInteraction` 仍为 `observe`。
> **结论速览**：单例缺陷根因已查明并修复（**release 开了 R8，`com.m3catvod.**` 不在 keep 规则内 → 类名被重写 → `Class.forName` 必然 CNFE**）；修复后 5 个宿主单例全部拿到真实实例（`objects` 1→6）。**GripEngine 确实持有当前 MainActivity**（源码写入点 + 运行期同身份日志双证）；但**没有任何证据表明它参与「请输入Token」Dialog 的创建**（该文件 0 处 Dialog/AlertDialog/setContentView）。实例字段枚举仍只到 `checked=1`，属**本轮未修完的第二处缺陷**，已定位方向。

---

## 1. 单例扫描缺陷的真实原因与修复方式

**现象（M0-2）**：6 个目标全 `singleton_absent`，其中包含 `ActivityHolderScan` 自己 —— 自相矛盾。

**真因（本轮实测）**：

```
HOST SCAN singleton class missing com.m3catvod.GripEngine ClassNotFoundException: com.m3catvod.GripEngine
```

`android/app/build.gradle.kts:44-49` 里 release 分支是 **`isMinifyEnabled = true`**，而 `android/app/proguard-rules.pro` 只 keep 了：

```
-keep class com.github.catvod.** { *; }
-keep class com.fongmi.quickjs.** { *; }
-keep class com.m3catvod.catvod.** { *; }
```

**`com.m3catvod.**`（宿主 Kotlin 层本身）没有 keep 规则** → R8 重命名了 `AppHolder`/`GripEngine`/`AppWindowGuard`/`HostSourceProbe`/`ActivityHolderScan`。证据是同一份日志里持有者身份打印为 `y00@1d31032`、`r90@e795183`、`d5@ecfcf00` —— 短名就是 R8 重写后的类名。

所以 M0-2 的 `singleton_absent` **不是「对象不存在」，也不是「反射被拒」，而是「名字在 release 包里根本不存在」**。这也解释了为什么 `com.github.catvod.Runtime`（在 keep 规则里）能被找到但 `com.m3catvod.*` 找不到。

**修复方式（观测代码，不改业务）**：在 `ActivityHolderScan` 里改用**直接引用**而不是字符串反射：

```kotlin
private fun directSingletons(): List<Pair<String, Any>> = listOf(
    "AppHolder" to AppHolder,
    "GripEngine" to GripEngine,
    "AppWindowGuard" to AppWindowGuard,
    "HostSourceProbe" to HostSourceProbe,
    "ActivityHolderScan" to this
)
```

三个约束都满足：① 拿到的必是同一实例（编译期绑定）；② 不触发 `<clinit>` 副作用（这 5 个在启动路径上早已初始化：`AppHolder.install` / `GripEngine.attach` / `AppWindowGuard.start` / `HostSourceProbe.install`）；③ 对「Java 单例」仍保留 `INSTANCE`/静态自身类型字段两条反射兜底（`com.github.catvod.Runtime` 走这条），失败分类不变。

**修复效果（APK 2078 实测）**：`instance(objects=1 …)` → `instance(objects=6 …)`，5 个单例全部 `via=direct` 拿到 `holder=…`。

## 2. 六个单例逐项结果

| 目标 | 类是否真实存在 | 获取方式 | 实例身份 | 实例字段检查 | 是否持有当前 MainActivity |
|---|---|---|---|---|---|
| `AppHolder` | 是 | 直接引用 | `y00@1d31032`（R8 短名） | 计入本轮 `checked`（见 §3 缺陷） | 未发现（其唯一用途是 `application`，源码 `AppHolder.kt:7 lateinit var application: Application`） |
| `GripEngine` | 是 | 直接引用 | `r90@e795183` | 同上 | **是**（源码 + 运行期证据，见 §3） |
| `AppWindowGuard` | 是 | 直接引用 | `d5@ecfcf00` | 同上 | 未发现（只持 `running`/`lastCount` 等计数） |
| `HostSourceProbe` | 是 | 直接引用 | `yb0@98d5339` | 同上 | 未发现（持 `selfActivity` —— 注意：这本身就是一处持有，见 §3 备注） |
| `ActivityHolderScan` | 是 | 直接引用 | `v2@79dfd7e` | 同上 | 否（无 Activity 字段） |
| `com.github.catvod.Runtime` | 是 | 反射（`statics=0`） | 未取得 | 0 | 未发现：该类只有静态 `setActivity/activity()` 方法，**无静态字段** |

## 3. GripEngine 是否持有当前 MainActivity，以及是否参与 Dialog 路径

**持有：是（双重证据）**

- 源码：`android/app/src/main/kotlin/com/m3catvod/GripEngine.kt:37 object GripEngine`、`:50 private var activity: Activity? = null`、`:98-99 fun attach(messenger, act: Activity, …) { activity = act }`；写入点是 `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt:47 GripEngine.attach(flutterEngine.dartExecutor.binaryMessenger, this, applicationContext)` —— **把 MainActivity 实例塞进 Kotlin 单例（静态作用域）**。
- 运行期（APK 2078，本轮新增的身份日志，只打身份哈希）：
  ```
  11-25 11:23:26.146 I/M3CatVod: GRIP activity write act=4efe043 cls=MainActivity thread=main t=268466065
  11-25 11:23:26.161 I/M3CatVod: GRIP activity read  act=4efe043 thread=main t=268466081
  ```
  写入与读取是同一身份；而同一进程内 `HOST SCAN start … self=MainActivity@4efe043` → **`GripEngine.activity === 当前 MainActivity`**。
- 另有一条重要观察：`11-25 11:30:56.986 GRIP activity read act=357bb8d`，与写入时的 `4efe043` **不同** —— 说明 `AppWindowGuard.recreate()` 之后新 Activity（`357bb8d`）重新 `attach` 覆盖了旧值（该 write 发生在本次 `logcat -c` 之前，故不在本段捕获内）。**旧实例在覆盖前一直由单例强引用**，这正是「静态持有 Activity → 旋转/重建时泄漏旧实例」的典型形态。

**参与 Dialog 创建：无证据（判定 NO）**

- `GripEngine.kt` 中 `Dialog`/`AlertDialog`/`setContentView`/`WindowManager.LayoutParams` 命中数 **0**（实测 `Select-String` 计数 0）。
- 该文件对 `activity` 的唯一读取点是 `:213 updateWindowMetrics()` 里的 `:214 val a = activity ?: return`，用途是算窗口宽度/折叠态（`currentWindowMetrics`、`screenWidthDp`），与创建窗口无关。
- 因此：**GripEngine 是「Activity 持有者」，但不是「Dialog 的上下文来源」**。按任务 §8 的口径，命中持有者不等于认定它是 Dialog 来源。

**备注（同等性质但未被任务点名）**：`HostSourceProbe` 自己也持有 `selfActivity`（M0 探针需要），属同一类静态持有；它在 `AppWindowGuard` 触发 recreate 后会被新实例重新 `install`。

## 4. 哪些桥接对象持有 MainActivity（源码级，未反射）

| 桥 | 构造/持有 | 何时创建 | 被谁持有 |
|---|---|---|---|
| `CatVodBridge` | `class CatVodBridge(private val activity: Activity)` | `MainActivity.kt:22 CatVodBridge(this).attach(...)` | `MethodChannel.setMethodCallHandler(this)` → **FlutterEngine** 持有 |
| `DocumentBridge` | `class DocumentBridge(private val activity: Activity)` | `MainActivity.kt:17 private val documents by lazy { DocumentBridge(this) }` | MainActivity 的 `lazy` 委托（首次用才创建） |
| `FoldProbeBridge` | `class FoldProbeBridge(private val activity: Activity)` | `MainActivity.kt:49` | `MethodChannel` handler → FlutterEngine |
| `SensorBridge` / `ShareBridge` / `KernelBridge` / `ProxyDiagBridge` / `LegacyProbeBridge` | 构造参数为 `applicationContext` 或仅 messenger | `MainActivity.kt:23/28/45/43/25` | FlutterEngine（EventChannel/MethodChannel） |

**结论**：`CatVodBridge`、`DocumentBridge`、`FoldProbeBridge` 三个对象**以字段形式保存 MainActivity**；它们不由 MainActivity 的字段持有（实测 MainActivity `declaredFields` 只有 1 个可读非静态字段），而是挂在 **FlutterEngine 的 channel handler** 上。要反射到它们必须遍历引擎对象图 —— 本轮按任务要求**未做**，属明确盲区。

## 5. 有明确写入/读取证据的字段

| 字段 | 写入 | 读取 | 证据类型 |
|---|---|---|---|
| `GripEngine.activity` | `GripEngine.kt:99 activity = act`（来自 `MainActivity.kt:47` 的 `this`） | `GripEngine.kt:214 val a = activity ?: return` | 源码 + 运行期同身份日志 |
| `HostSourceProbe.selfActivity` | `HostSourceProbe.install(this)`（`MainActivity.kt:56`） | 窗口轮询里用于身份比较 | 源码 |
| `DocumentBridge.activity` | 构造函数 `DocumentBridge(this)` | 文件选择器调用处 | 源码（未取实例） |
| `CatVodBridge.activity` | 构造函数 `CatVodBridge(this)` | `engine.init(activity, dir, activity)`、`Sniffer.sniff(activity, …)` | 源码（未取实例） |
| `FoldProbeBridge.activity` | 构造函数 | 折叠态查询 | 源码（未取实例） |

## 6. 仍然无法排除的候选

1. **jar 内部静态字段（600 个未读）**：Android 的 `sun.misc.Unsafe` 无 `staticFieldBase/staticFieldOffset`（实机 `NoSuchMethodException`），没有「读静态字段又不触发 `<clinit>`」的通路，按只读纪律只能跳过。→ 「jar 里没有」**未被证明**。
2. **FlutterEngine 持有的桥**（§4 三个）：未反射，无法断言它们不是 Dialog 的上下文来源（虽然站点侧要拿到它们需要额外的破解路径，可能性低）。
3. **未加载/未枚举的宿主类**：Android 无公开「列已加载类」API，本轮只枚举了 14 个显式类 + 1045 个 jar 类名。

## 7. 扫描覆盖率与遗漏（本轮，APK 2078）

| 指标 | 数值 |
|---|---|
| 枚举类 | 1059（宿主 14 + jar 1045，2 个 jar） |
| 静态字段 | 检查 615、可读 15、跳过 600（jar）、失败 0 |
| 实例对象 | **6**（MainActivity + 5 个直接引用单例） |
| 实例字段 | 检查 **1**、成功 1、失败 0 ← **第二处缺陷** |
| 命中 | **0**（`hits=0`，无 `HOST SCAN HIT`） |
| 失败分类 | `class_load_failed=9`、`skip_would_initialize=600`、`fields_unavailable=2`、`singleton_absent=6`（后者来自仍需反射的 `com.github.catvod.Runtime` 与已改直引前的记录） |

**第二处缺陷（本轮未修完，但方向已明确）**：`instance(checked=1)` 与 6 个对象不匹配 —— 说明这 5 个 R8 重写过的单例，`Class.getDeclaredFields()` 在这里只回吐出 1 个可读非静态字段。最可能的解释是 R8 对这 5 个类做了字段级重写/内联（`com.m3catvod.**` 无 keep 规则），使 `declaredFields` 与运行期可见状态不一致；**修法**：在 `proguard-rules.pro` 增加 `-keepclassmembers class com.m3catvod.AppHolder { *; }` 等（仅调试构建，或改为编译期直接读字段而非反射），或在 `GripEngine` 内加只读的 `activityIdentity()` 供探针调用。

**本轮不采用「猜」的方式补齐**：按任务 §2.6/§2.7，宁可如实报缺陷，也不为让扫描「成功」去改 keep 规则或改业务字段。

## 8. 下一步最小取证建议

1. **（最省事，已具备条件）**：给 `GripEngine` 加只读 `activityIdentity(): Int`（返回 `System.identityHashCode(activity)`，不改任何业务逻辑），探针直接调用 → 立刻得到「GripEngine 是否持有当前 Activity」的编译期证据，绕开 `declaredFields` 的 R8 问题。**注意这是新增只读方法，需批准。**
2. **（要批准）**：`proguard-rules.pro` 增加 `-keepclassmembers class com.m3catvod.** { <fields>; }`（只影响 release 包的反射可见性，不改行为），然后重跑本扫描 —— 可让 5 个单例逐字段给出「是否持有」。
3. **（最后手段，需单独批准）**：hook `WindowManagerGlobal.addView` 打调用栈，直接指向 Dialog 的创建者。按任务 §8，这属新实验范围，未获批前不做。

## 9. 判定表

| 项 | 判定 |
|---|---|
| 单例缺陷根因 | **已查明（R8 重写 `com.m3catvod.**` → `Class.forName` CNFE）** |
| 单例修复 | **PASS**（5 个单例 `via=direct`，`objects` 1→6） |
| GripEngine 持有当前 MainActivity | **YES（源码 + 同身份日志）** |
| GripEngine 参与 Dialog 创建 | **NO（0 处 Dialog 代码；唯一读取点用于窗口尺寸）** |
| 桥接对象持有 MainActivity | **是 3 个（CatVodBridge / DocumentBridge / FoldProbeBridge）**，由 FlutterEngine 持有；未反射验证 |
| 反射命中持有者 | **未命中（hits=0）**，因实例字段枚举缺陷 |
| 实例字段枚举 | **FAIL**（`checked=1`，第二处缺陷，原因已定向） |
| 真机复现原始 Dialog | **PASS**（11:24、11:30 两次，`count=2` 期间完成 5 次采样） |
| 是否改变业务行为 | **否**：仅新增 `GripEngine` 两处身份日志（只打 identityHash）与探针扫描；`activity` 赋值/读取逻辑、Dialog、`AppWindowGuard` 触发条件、`hostInteraction` 全部未动 |
| Android 编译 | **PASS**（Gradle `assembleRelease` 成功，APK 2077/2078） |
| Flutter 全量测试 | **未重跑**（本轮无 Dart 改动，按任务 §7 不要求；不报 PASS） |
| 工作区 | **clean** |
