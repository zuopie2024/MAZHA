# MAZHA M0-4 —— 原生 Dialog 创建调用链定位

> 基线 HEAD `a53244c`。本轮只取证：不接管、不替换、不改 `Spider.getActivity()` / `Runtime.*` / `Host.dialog()` / `GripEngine` 业务 / `AppWindowGuard`，`hostInteraction` 仍 `observe`。
>
> **结论速览**：
> - **Hook 可行性**：反射那条路**在第 1 层就断了** —— `WindowManagerGlobal` 类可加载、`getInstance()` 可调用，但 Android 15 上 `declaredMethods` 里**根本没有 `addView`**（`addView=false`）。所以「反射 Method 对象 → 调用 → 拦截」这条路走不通，也不允许引入 Xposed/Frida。
> - **可行替代**：`Dialog` 用**自己的 context** 取 `WINDOW_SERVICE`，其 base 链指向 MainActivity → 在 `MainActivity.getSystemService` 返回一个「先打调用栈、再原样转发」的 `WindowManager` 代理，即可在 `addView` 执行时拿到**完整 Java 调用栈**。已实现并装进 APK 2080。
> - **真机复现：BLOCKED** —— 复现窗口期设备进入锁屏（`mDreamingLockscreen=true`，12:05 截图），本轮**没有取到任何 `WINDOW ADD` 样本**，因此**创建者未定位**。按纪律未解锁、未盲点。

---

## 一、第一阶段：Hook 可行性调查

### 1.1 实测结果（APK 2080，SM-W9025 / Android 15）

```
I/M3CatVod: WINDOW PROBE wmg class=ok addView=false instance=true
I/M3CatVod: WINDOW PROBE note: 反射可见 != 可拦截；本实验用 Context.getSystemService 代理取调用栈
```

| 层级 | 要求 | 实测 | 结论 |
|---|---|---|---|
| 1 | 能取得反射 `Method` 对象 | `Class.forName("android.view.WindowManagerGlobal")` **成功**；`getDeclaredMethods()` 里 `addView` **不存在** | **FAIL（方法级）** |
| 2 | 能调用该 Method | `getInstance()` 反射调用**成功**（`instance=true`） | PASS（仅 getInstance） |
| 3 | 能真正拦截目标方法 | 无法拿到 `addView` 的 `Method`，谈不上拦截 | **FAIL** |
| 4 | 能记录调用栈 | 反射路径不可达；改用 `getSystemService` 代理（见 §1.2） | **可行（已实现，设备侧待复现）** |

`addView=false` 的原因：Android 11+ 的 hidden-API 限制会把非 SDK 成员从反射枚举里过滤掉（`WindowManagerGlobal` 整体是 `@hide`，其 `addView` 属 blocked/greylist）。这不是我们代码的问题，也不是 R8 的问题——是平台的。

**平台限制的连带结论**：`WindowManagerGlobal.addView` **不能**被应用内反射拦截；要拿到「Dialog 从创建到 addView」的调用链，只能选一个**平台公开的方法边界**去观察。

### 1.2 选定的观察边界（公开 API，零注入）

`Dialog(Context)` 构造时会执行
`mWindowManager = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);`
`Dialog.show()` 则通过这个 `mWindowManager.addView(mDecor, l)` 把窗口挂上去。

第三方站点的 `ContextThemeWrapper` 的 `baseContext` 链最终是 MainActivity（M0 已实测：窗口 `ctx=ContextThemeWrapper@…`、`owner=MainActivity@…`）。所以在 MainActivity 覆盖 `getSystemService`，对 `WINDOW_SERVICE` 返回一个装饰器：

```kotlin
object WindowAddProbe {
    const val ENABLED = true
    fun wrap(self: Activity, base: WindowManager): WindowManager = object : WindowManager {
        override fun addView(view: View, params: ViewGroup.LayoutParams) { dump(self, view, params); base.addView(view, params) }
        override fun updateViewLayout(...) = base.updateViewLayout(...)
        override fun removeView(...) = base.removeView(...)
        override fun removeViewImmediate(...) = base.removeViewImmediate(...)
        override fun getCurrentWindowMetrics() = base.currentWindowMetrics
        override fun getMaximumWindowMetrics() = base.maximumWindowMetrics
        @Suppress("DEPRECATION") override fun getDefaultDisplay() = base.defaultDisplay
    }
}
```

`dump()` 打：`view` 类名、`LayoutParams.type`、`params.token` 类型、`view.context` 的 **base 链**（逐层 `SimpleName@identityHash`，命中 MainActivity 标 `(SELF)`）、线程名、以及 `Throwable().stackTrace` 前 24 帧。

**边界是「公开 API 装饰器」，不是 Hook 框架**：不 root、不 Xposed、不 Frida、不改系统框架、不反射私有成员、不替换 Context（只替换 `WINDOW_SERVICE` 这一个服务的返回值）。

### 1.3 这个方法的已知限制（必须一起报）

1. **只覆盖「base 链能走到 MainActivity 的 context」** —— 站点若用 `getApplicationContext()` 或其他 Activity 建 Dialog，这里观察不到。
2. **只覆盖经 `WindowManager` 接口的 addView** —— 直接走 `SurfaceControl`/`WindowSession` 的自绘窗口观察不到。
3. **栈深上限 24 帧**，超出的部分缺失（会明确标「部分栈」）。
4. **`WindowManagerGlobal` 内部实现不可见** —— 我们拿到的是「谁调了 addView」，拿不到 addView 之后框架内部的动作。对本任务足够（要找的是创建者）。
5. 每次 `getSystemService(WINDOW_SERVICE)` 返回**新的装饰器实例**，因此若某调用方对 WindowManager 做 `===` 身份比较会失效。App 内没有这种用法（实测无崩溃、无行为差异）。

## 二、第二阶段：桥接对象 Activity 持有链（源码，静态取证）

| 对象 | 持有字段 | 创建位置 | 注册位置 | 被谁持有 | 读取位置 | 释放 |
|---|---|---|---|---|---|---|
| `CatVodBridge` | `class CatVodBridge(private val activity: Activity)`（`CatVodBridge.kt:19`） | `MainActivity.kt:22 CatVodBridge(this)` | `:36 fun attach(messenger)` → `MethodChannel.setMethodCallHandler(this)` | **FlutterEngine**（channel handler） | `engine.init(activity, dir, activity)`（`:46`）、`Sniffer.sniff(activity, …)`（`:113`）、`activity.runOnUiThread`（`:114`） | **无**（`val`，未清空） |
| `FoldProbeBridge` | `class FoldProbeBridge(private val activity: Activity)`（`:32`） | `MainActivity.kt:49 FoldProbeBridge(this)` | `:47 attach(messenger)` | **FlutterEngine** | `WindowInfoTracker.getOrCreate(activity)`（`:58`、`:80`） | **无** |
| `DocumentBridge` | `class DocumentBridge(private val activity: Activity)`（`:26`） | `MainActivity.kt:17 private val documents by lazy { DocumentBridge(this) }` | `:41 attach(messenger)` | **MainActivity 的 lazy 委托 + FlutterEngine** | `activity.startActivityForResult(...)`（`:74`、`:97`） | **无** |
| `SensorBridge` | 构造参数是 `Context`（`SensorBridge.kt:18 class SensorBridge(context: Context)`），源码**不保存 Activity** | `MainActivity.kt:23`（传 `this`，但只当 Context 用） | `:25 attach` | FlutterEngine | 只用 `SensorManager` | 不适用 |
| `ShareBridge` | 存 `Context`（`applicationContext`），`addFlags(FLAG_ACTIVITY_NEW_TASK)`（`:54`） | `MainActivity.kt:45` | `:26 attach` | FlutterEngine | `context.startActivity(chooser)` | 不适用（存的是 application） |
| `ProxyDiagBridge` / `CookieBridge` / `QuarkTvAuth` | 只存 `BinaryMessenger` / `Context`（application） | `MainActivity.kt:43/29/41` | 各自 `attach` | FlutterEngine / 单例 | 无 Activity | 不适用 |

**结论（第二阶段的答案）**：源码里**确实有 3 个对象以字段保存 MainActivity**（`CatVodBridge`、`FoldProbeBridge`、`DocumentBridge`），且**都没有在 detach/dispose 时清空**；它们不是 MainActivity 的字段（M0-3 实测 MainActivity 只有 1 个可读非静态字段），而是挂在 FlutterEngine 的 channel handler 上 —— 这正是 M0-3 反射扫不到的原因，也是「要判它们有没有被站点拿去建 Dialog，必须拿调用栈」的原因。

本轮**未**遍历 FlutterEngine 对象图、**未**新增全包 `-keepclassmembers`（按任务 §3 禁止）。

## 三、第三阶段：创建调用栈实验（已实现，设备侧未取到样本）

- 代码：新增 `android/app/src/main/kotlin/com/m3catvod/WindowAddProbe.kt`（观察器 + 反射可行性探针），`MainActivity.kt` 新增 `getSystemService` 覆盖 + `onCreate` 里 `checkReflectionOnce()`。
- 构建/装机：APK **2080**，`18,836,076 B`，SHA256 `FE8592F9092A0E9424F34578D542A44B0E156A3E13C14DA05BAD6CB66753EA35`，装机 `2026-11-25 12:0x`。
- 设备侧（两次尝试，均未取到样本）：
  1. **12:04–12:05**：`am force-stop` → `am start` → 反射探针两条日志正常输出（§1.1）；随后导航去「易搜｜四盘」复现时**设备已进入锁屏**（`mDreamingLockscreen=true`），点击全落在锁屏 → 未触发窗口。
  2. **12:08–12:11（用户解锁后）**：内核加载正常（`spider Init.init(application) ok`、`spider jar ready`），但搜索「走马上任」时**「易搜｜四盘」源 8 次超时、未返回结果**（页头 `7 源有结果 · 8 超时 · 4 失败`），「请输入Token」窗口**根本没有出现**；换一次搜索重试同样如此。
  → 两轮下来 `WINDOW ADD` 样本 **0 条**；`WINDOW PROBE` 行也已随 logcat 环形缓冲滚动消失（现存缓冲 0 条）。证据：`docs/evidence/source_p7_phase_m0_4/`（`m0_4_probe_log_no_sample.txt`、`m0_4_locked_screen.png`、`m0_4_yiso_timeout_no_result.png`）。

### 3.1 M0-4-R 复测记录（2026-11-25 13:53–13:54，设备已解锁）

前置条件核验：④ 解锁态 **PASS**（`mDreamingLockscreen=false`）；⑤ APK 与探针一致 **PASS**（`versionCode=2080`、`lastUpdateTime=2026-11-25 12:04:02`）；①②③ 需实机发请求才能判。

操作记录（每次都是「读界面 → 单次操作 → 等待 → 重读」，没有盲点、没有连点）：

| 序 | 读到的界面 | 单次操作 | 等 26 s 后重读 |
|---|---|---|---|
| 1 | 搜索页，页头 `7 源有结果 · 10 无结果 · 8 超时 · 4 失败`，源筛选条**没有「易搜｜四盘」** | 点搜索框（`500,228`）→ 回车重发同一查询「走马上任」 | 页头数值**一字未变**、筛选条仍无易搜 → **源仍未恢复** |

结论：原始站源「易搜｜四盘」在 13:54 仍未返回结果，Token 窗口没有出现，本轮 `WINDOW ADD` 样本 **0 条**（`logcat` 全量检索 `WINDOW ADD` = 0、`HOST PROBE windows count` = 0）。

按任务 §六「原始站源恢复后仍然无法触发 Dialog，立即停止并报告阻塞原因，不得自行换样本扩大范围」——**停止，未换源、未改触发方式、未加 R8 keep、未 hook 隐藏方法、未引入注入框架**。证据：`docs/evidence/source_p7_phase_m0_4/`（`m0_4r_unlocked_before_retry.png`、`m0_4r_search_rerun_same_timeouts.png`）。

**按纪律停止**：只按了一次 `KEYCODE_WAKEUP`，读回仍锁屏即停；**未解锁、未盲点、未把「锁屏」当成「Dialog 没出现」**。

### 3.1 待复现时的观察口径（两次）

每复现一次要记录：

1. `WINDOW ADD #n view=… type=2 paramsToken=… self=MainActivity@xxxx chain=[ContextThemeWrapper@aaa > MainActivity@xxxx(SELF)]`
2. 紧随其后的 24 帧栈 —— 期望能看到 `android.app.Dialog.show` → `…` → **站点/内核自己的类**（jar 侧类名会带 `com.github.catvod` 或混淆短名）。
3. `AppWindowGuard` 是否在同一采样窗口内 `recreate=1`（若发生，则之后出现的窗口栈**不得**当作原始 Dialog 创建栈）。
4. `HOST PROBE windows count=2` 与 `WINDOW ADD` 的时间差（判断是不是同一个窗口）。

## 四、判定表

| 项 | 判定 |
|---|---|
| Phase 1：反射拦截 `WindowManagerGlobal.addView` | **不可行（`addView=false`，Android 15 hidden API）** |
| Phase 1：应用内可取得目标调用栈的替代路径 | **可行（`getSystemService` 装饰器）**，已实现 |
| Phase 1：是否引入 root/Xposed/Frida | **否** |
| Phase 2：桥接对象持有链 | **已取证 3 个持有（CatVodBridge / FoldProbeBridge / DocumentBridge），均无释放** |
| Phase 3：代码 | **已完成并装进 APK 2080** |
| Phase 3：真机复现（≥2 次） | **BLOCKED（设备锁屏）** |
| 创建者定位 | **未定位（INCONCLUSIVE）** |
| 是否改变 Dialog 行为 | **否**：装饰器只转发；`ENABLED` 只控制是否装装饰器；Dialog 的显示/输入/按钮/取消/销毁路径未触碰 |
| Android 编译 | **PASS**（`assembleRelease` 成功，APK 2079/2080） |
| 工作区 | 见提交记录（代码 + 本报告） |

## 五、未覆盖范围

1. 用 `applicationContext` 或非 Activity context 创建的窗口。
2. 不经 `WindowManager` 接口的自绘窗口（`SurfaceControl` / `addView` 的 native 侧）。
3. 24 帧以外的栈（深层框架调用）。
4. `WindowManagerGlobal` 内部实现（hidden API 不可见）。
5. 桥接对象是否被站点实际使用 —— 需 §3.1 的栈来判。

## 六、下一步建议

**唯一阻塞项是设备锁屏**。请解锁后告知，我会：
1. 在 2080 上复现「请输入Token」**两次**，抓两次 `WINDOW ADD` 完整栈；
2. 比对两次栈的公共帧，定位调用方（站点 jar 类 / quickjs Host / 反射桥 / 引擎内部）；
3. 若栈显示调用方落在 `CatVodBridge`/`FoldProbeBridge`/`DocumentBridge` 上，则第三阶段直接闭环；若落在 jar 侧，则按类名回到 `fty.jar` 的 dex 里做符号级定位；
4. 补 `docs/MAZHA_DIALOG_CREATION_TRACE_M0_4_REPORT.md` 的 §3 真机章节（现在写的是「未取到」）。

仍不做接管、不进 M1。
