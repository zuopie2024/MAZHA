# MAZHA M0-2 —— MainActivity 持有者只读扫描报告

> 任务 m77671。本轮**只读**：不改 Dialog 行为、不改 `AppWindowGuard`、不做接管、不动业务。
> **结论：`hits=0` —— 在已覆盖范围内没有找到「持有 `=== 当前 MainActivity`」的可读字段；但扫描本身有两处确定缺陷、一处硬盲区，因此本轮判 PARTIAL（未命中且有明确缺口），不能声称「不存在持有者」。**

---

## 1. 扫描方法与触发时机

实现：`android/app/src/main/kotlin/com/m3catvod/ActivityHolderScan.kt`（`object ActivityHolderScan`），由 `HostSourceProbe` 的窗口轮询驱动：

| 项 | 值 |
|---|---|
| 触发 | `WindowManagerGlobal.mViews.size >= 2`（即原始 Dialog 已出现） |
| 采样 | 每次 `<2` 归零；`>=2` 时最多 **5** 次，间隔 **300 ms**（`MAX_SCANS=5` / `SAMPLE_GAP_MS=300`） |
| 单次预算 | `TIME_BUDGET_MS=450ms`、`MAX_CLASSES=3000`、`MAX_HOLDERS=12` |
| 命中判据 | 严格身份比较 `fieldValue === selfActivity`（`===`，不做 equals、不看类型名） |
| 只读手段 | 静态字段：`sun.misc.Unsafe`（`staticFieldBase/staticFieldOffset/getObject`）；不可用时仅对 `com.m3catvod.**` 用 `Field.get(null)`，jar 类一律记 `skip_would_initialize` |
| 类加载 | `Class.forName(name, false, loader)`（**不触发 `<clinit>`**） |
| 禁止项 | 未调用任何 getter/业务方法、未遍历对象图（只取 MainActivity 自身与它的**一层** `com.m3catvod.**` 字段值 + 6 个显式单例）、未新建对象、未写任何字段 |

## 2. 静态字段扫描结果（A）

真机日志（`m0_2_holder_scan_log.txt`，APK 2076）：

```
HOST SCAN unsafe unavailable NoSuchMethodException: sun.misc.Unsafe.staticFieldBase [class java.lang.reflect.Field]
HOST SCAN start phase=sample1/count2 self=MainActivity@c77db1c loaders=3 unsafe=false
HOST SCAN jar enumerated classes=1045 jars=2
HOST SCAN done  classes=1059 jar=1045
     static(checked=615 ok=15 fail=0 skipInit=600)
     instance(objects=1 checked=1 ok=1 fail=0) hits=0
     failures=[class_load_failed=9, skip_would_initialize=600, fields_unavailable=2, singleton_absent=6]
```

| 指标 | 数值 | 说明 |
|---|---|---|
| 枚举类 | **1059**（宿主 14 + jar 1045） | jar 来自 `cacheDir/*.jar` 的 `DexFile.entries()`，共 2 个 jar |
| 静态字段检查 | **615** | 其中可达 15（宿主类）、跳过 600（jar 类） |
| 静态命中 | **0** | 无 `HOST SCAN HIT static` |
| `class_load_failed` | 9 | 多为 jar 内的可选/多版本类 |
| `fields_unavailable` | 2 | 反射被拒（记失败，不计未命中） |

**硬盲区（必须写明）**：Android 的 `sun.misc.Unsafe` **没有** `staticFieldBase`/`staticFieldOffset`（实机 `NoSuchMethodException`），因此没有「既读静态字段又不触发 `<clinit>`」的通路 → `skip_would_initialize=600`，**jar 的 600 个静态字段本轮一个都没读**。这不是「jar 里没有」，而是「按只读纪律读不了」。

## 3. 指定实例字段扫描结果（B）

| 对象来源 | 取得数 | 检查字段 | 命中 |
|---|---|---|---|
| MainActivity 自身（含其父类链，仅用于发现持有者） | 1 | 1 | 0 |
| 由 MainActivity 字段发现的 `com.m3catvod.**` 对象 | **0** | — | 0 |
| 显式单例（`AppHolder`/`GripEngine`/`AppWindowGuard`/`HostSourceProbe`/`ActivityHolderScan`/`com.github.catvod.Runtime`） | **0**（`singleton_absent=6`） | — | 0 |

**扫描缺陷（本轮查出，未修）**：6 个单例全部 `singleton_absent`，包括 `ActivityHolderScan` 自己 —— 说明 `singletonInstance()` 的 `getDeclaredField("INSTANCE")` 路径在真机上不成立（已加诊断日志，见 APK 2076，但本轮采样窗口内该日志未落到 buffer）。**这是扫描器的 bug，不是「对象不存在」**。

MainActivity 自身 `declaredFields` 只有 **1** 个可读非静态字段，且其值不在 `com.m3catvod.**` 包内 → 说明宿主桥接对象**不是**由 MainActivity 的字段直接持有。

## 4. 源码侧的真实持有关系（静态分析，非反射命中）

虽然没有反射命中，但读源码可以确定「谁把 Activity 存进了静态作用域」——这直接回答任务第二问「Activity 在哪里被写入」：

| 位点 | 内容 | 性质 |
|---|---|---|
| `android/app/src/main/kotlin/com/m3catvod/GripEngine.kt:37` | `object GripEngine : SensorEventListener {` | **Kotlin 单例（静态作用域）** |
| `android/app/src/main/kotlin/com/m3catvod/GripEngine.kt:58` | `private var activity: Activity? = null` | **静态持有的 Activity 字段** |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt:47` | `GripEngine.attach(flutterEngine.dartExecutor.binaryMessenger, this, applicationContext)` | **写入路径**（把 `this` 传进单例） |
| `android/app/src/main/kotlin/com/m3catvod/GripEngine.kt:60/64` | `GripEngine.onResume()` / `onPause()` | 读取/清理路径候选 |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt:17` | `private val documents by lazy { DocumentBridge(this) }` | 另一处持有 Activity 的实例字段（lazy，未初始化时不可见） |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt:22-49` | `CatVodBridge(this)`、`SensorBridge(this)`、`FoldProbeBridge(this)` 等被 `attach(...)` 注册进 `FlutterEngine` | **桥接对象被引擎（plugin registry）持有，Activity 藏在里面** |

**这条链解释了为什么反射扫不到**：`CatVodBridge(private val activity: Activity)` 的实例不是 MainActivity 的字段，而是被 `FlutterEngine` 的 MethodChannel handler 持有；要反射到它必须遍历引擎对象图——本轮明令禁止。

## 5. 覆盖率与盲区（不得声称全进程扫描）

| 项 | 覆盖 | 盲区 |
|---|---|---|
| 已加载宿主类 | 14 个显式类（`com.m3catvod.**`、`com.github.catvod.crawler.Spider`、`com.github.catvod.Runtime`） | 其余宿主类未枚举（Android 无公开「列已加载类」API） |
| jar 类 | 1045 个类名（`DexFile.entries()`） | 类被枚举 ≠ 已加载 ≠ 已初始化 |
| jar 静态字段 | 0 / 600（全部 skip） | **硬盲区**：无 Unsafe 静态偏移 |
| 实例对象 | 1（MainActivity） | 引擎/插件 registry 持有的桥接对象（`CatVodBridge`、`SensorBridge`、`FoldProbeBridge`、`DocumentBridge`、`ShareBridge`、`GripEngine`）未纳入 |
| 对象图深度 | 1 层（仅 MainActivity 字段值） | 任务明令禁止遍历，未做 |

## 6. 真机复现证据（SM-W9025 / Android 15）

| 时间 | 证据 |
|---|---|
| 10:54:02-04（APK 2073） | `HOST SCAN done phase=sample2..5/count2 ... hits=0`；同一时刻 `APP WINDOW GUARD count=2 \|#0 ty=1 \|#1 ty=2 act=MainActivity` → 采样确实发生在**原始 Dialog 存在期间** |
| 11:06:59-00（APK 2075） | 同上，`instance(objects=1 checked=1 ok=1)`、`singleton_absent=6` |
| 11:11:5x（APK 2076） | 设备侧 Activity 实例变为 `MainActivity@3588ae8`（上一次 recreate 后的新实例），探针正常 `HOST PROBE activity resumed` |

Dialog 行为：**扫描代码本身没有关闭、替换、延时或点击任何窗口**（`ActivityHolderScan` 只做 `Field` 读取）；期间出现的 `APP WINDOW GUARD recreate=1` 是 R0-1 既有逻辑（`STRAY_TICKS=3` × 1.2 s ≈ 3.6 s）触发的，本轮未改其触发条件。
**未验证**：本轮没有在扫描期间做 EditText 输入与三按钮点击（Dialog 存在窗口只有约 3.6 s，且本轮禁止与其交互）。

## 7. 是否确认泄漏点

**否。** 结论分三层，必须分开看：

1. **事实层（已确认，M0 结论）**：Dialog 的 `ContextThemeWrapper` 沿 `baseContext` 能追到真实 MainActivity，且与主窗口**同 token**（`token=180ad36`）—— 说明它是用 Activity 上下文创建的 `TYPE_APPLICATION` 窗口。
2. **机制层（本轮静态分析给出候选，未反射确证）**：宿主把 Activity 放进静态作用域的位点至少 4 处（`GripEngine.activity`、`DocumentBridge(this)`、`CatVodBridge(this)` 经引擎注册、`FoldProbeBridge(this)`/`SensorBridge(this)` 同理）。但**哪一处被站点侧拿到**仍未证明。
3. **证据层（未完成）**：反射扫描 `hits=0`，且 jar 静态字段 100% 未覆盖 → 无法排除「jar 内部静态字段持有 Activity」。

## 8. 下一步最小取证（按代价排序）

1. **修扫描器的单例缺陷**（约 30 行）：`singletonInstance` 改为 `Class.forName(name, true, appLoader)`（单例类此时必然已初始化，不会引入新副作用）+ 读 `INSTANCE`；重跑一次即可覆盖 `GripEngine`/`AppHolder` 等 6 个单例的全部实例字段 —— 这是本轮最可能一击命中的动作。
2. **给 `GripEngine.activity` 加一次性观测日志**：在 `attach` 写入处与 `onResume/onPause` 读取处打 `GRIP activity=@xxxxxxxx`（**只打身份哈希，不打内容**），复现一次弹窗即可判定「站点是否通过 GripEngine 拿到 Activity」。
3. **在 `CatVodBridge.attach` 处打 handler 身份**：确认 Dialog 出现时是哪个 bridge 的实例在跑（`CatVodBridge@xxx` vs `FoldProbeBridge@xxx`），把「谁持有」缩小到具体桥。
4. 只有 1–3 都排除后，才考虑 hook `WindowManagerGlobal.addView` 打调用栈（这是能直接指向创建者的最后一招，但属于 hook，需批准）。

## 9. 判定表

| 项 | 判定 |
|---|---|
| 只读纪律（未改 Dialog/Guard/业务） | **PASS**（代码路径 + diff） |
| 采样触发正确（count=2 才扫，≤5×300 ms） | **PASS**（日志 phase=sample1..5/count2） |
| 静态字段覆盖 | **PARTIAL**（宿主 15 可读；jar 600 全 skip） |
| 实例字段覆盖 | **FAIL**（单例解析 bug，objects=1） |
| 命中 Activity 持有者 | **未命中（hits=0）** |
| 真机原始 Dialog 复现 | **PASS**（10:54 / 11:06 两次） |
| Dialog 交互行为验证 | **NOT TESTED**（本轮禁止交互，且窗口仅存续 ~3.6 s） |
| 工作区 | clean |
