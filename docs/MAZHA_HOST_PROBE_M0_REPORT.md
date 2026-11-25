# MAZHA Host Probe M0 —— 「请输入Token」原生 Dialog 来源定位（终版）

> 任务 m77534。**只观察，不接管**。基线 `dd0caf4` → 本轮提交见 §7。
> 结论：**C2 REJECTED、C1 REJECTED（就本 dex 与 inflate 观察而言）、C3 CONFIRMED（事实层）但泄漏点未定位**。
> 也就是说：**宿主确实把 MainActivity 实例交到了 jar 手里，但不是通过 `Runtime.activity()`，也不是通过 `seedStaticContext`。**

---

## 1. 本轮关键观察（真机 APK 2071，SM-W9025 / Android 15，10:31:35）

### 1.1 窗口与 Context 链

```
HOST PROBE windows count=2 self=MainActivity@c77db1c t=265355496
HOST PROBE win#0 view=com.android.internal.policy.DecorView ty=1 token=180ad36 ctx=DecorContext@55061ab owner=-
HOST PROBE win#1 view=com.android.internal.policy.DecorView ty=2 token=180ad36 ctx=ContextThemeWrapper@7c8fedb ctxClass=android.view.ContextThemeWrapper owner=MainActivity@c77db1c
HOST PROBE   DecorView#9505731
HOST PROBE     FrameLayout#a6bf20 / FrameLayout#dd36e23 / LinearLayout#8473b52 …
HOST PROBE             ImageView(drawable=NinePatchDrawable)#7fb50d9
HOST PROBE             ScrollView#eb8017c
```

- 弹窗窗口 **与主窗口共用同一个 window token `180ad36`**，`ty=2`（`TYPE_APPLICATION`）；
- 它的 `Context` 是 `ContextThemeWrapper`，沿 `baseContext` 链**能走到 `MainActivity@c77db1c`** —— 即**该 Dialog 手里握着真实的 MainActivity 实例**（不是 Application，否则 `show()` 会 `BadTokenException`）。

### 1.2 两条关键的「没有发生」

| 观察 | 计数 | 含义 |
|---|---|---|
| `HOST PROBE inflate …`（`LayoutInflater.Factory2.onCreateView`） | **0** | 弹窗的视图**没有**经过 Activity 的 `LayoutInflater`（否则每个控件都会被记录）→ 站点是**程序化构造**视图（`new LinearLayout(ctx)` 等），或用了不属于 Activity 的 inflater |
| `HOST PROBE activity-read` / `JAR ACTIVITY BLOCKED`（`Runtime.setActivity` lambda） | **0** | 站点**没有**调用 `Spider.getActivity()` / `Runtime.activity()` —— R0-1 装的那道闸门**根本未被触碰** |

### 1.3 Activity 实例数量

`dumpsys activity activities`：只有一个 `ActivityRecord{cc09075 com.m3catvod/.MainActivity t6179}`；`HOST PROBE activity created/destroyed` 也只出现 `MainActivity`（10:31:38 那次 destroyed→created 是 `AppWindowGuard` 的 `recreate()` 造成的，不是新 Activity 类）。

### 1.4 jar 静态扫描（`fty.jar` → `classes.dex`，1,643,820 B）

| 字符串 | 次数 |
|---|---|
| `AlertDialog` | 2 |
| `Builder` | 9 |
| `Token` (含 `token`) | 11 / 14 |
| `QRCode` | 2 |
| `请输入`（UTF-8） | 1 |
| `ActivityThread` | **0** |
| `currentActivityThread` | **0** |
| `mInitialApplication` | **0** |
| `android/app/Activity` | 1 |
| `getActivity` | 1 |

→ 弹窗文案与 `AlertDialog` 使用**确实在 jar 内**；但**经典的 `ActivityThread` 反射链路字符串一个都没有**（加固壳可能运行时拼字符串，不能 100% 排除，但至少不是明文）。

---

## 2. 三条候选判定

| 候选 | 判定 | 决定性证据 | 备注 |
|---|---|---|---|
| **C1** jar 通过 `ActivityThread`/`mInitialApplication` 反射拿 Activity | **REJECTED（本 dex 明文层）** | dex 里 `ActivityThread` / `currentActivityThread` / `mInitialApplication` **均为 0 次**；且弹窗视图完全没走 Activity inflater（0 条 inflate 日志），不符合「标准 `AlertDialog.Builder(activity)` 经 Activity inflater 建视图」的形态 | 保留说明：若加固壳运行时拼接类名，仍可能反射；但这已不是「明文 ActivityThread」这条路 |
| **C2** 加固壳自带独立 Activity 承载弹窗 | **REJECTED** | 只有 1 个 Activity（MainActivity）；弹窗窗口 token 与主窗口**完全相同**（`180ad36`），说明它挂在**同一个 Activity** 的 token 上；`owner=MainActivity@c77db1c` | — |
| **C3** 宿主把 Activity 泄漏给 jar | **CONFIRMED（事实层）/ 泄漏点未定位** | ① 弹窗确实握着 `MainActivity` 实例（§1.1）；② `Runtime.activity()` 从未被调用（§1.2），排除「正规路径」；③ `CatVodEngine.activity` 字段（`:187`）赋值后**全仓无读取点**（`git grep` 仅 `:187` 赋值与 `:220` 我的日志）；④ `seedStaticContext` / `seedAllContextFields` 把 `context`（Application）塞给 `Context/Activity/Application` 类型的静态字段，但 **Application 赋给 `Activity` 字段会抛 `IllegalArgumentException` 并被静默 catch**（`CatVodEngine.java:1765-1773`、`:1801-1811`），因此这两处不可能产出 Activity | 剩余可能：某个宿主对象（`AppHolder` / `GripEngine` / `CatVodBridge` / `JsSpider` / `KernelBridge` / `DocumentBridge` / `ShareBridge`）把自己的 `Activity` 传进了 jar 可达的空间；本轮未定位到具体字段 |

**一句话**：**弹窗不是「第三方自建 Activity」，也不是「走我们给的正规 API」；是宿主里某个我们还没查到的对象，把真实的 MainActivity 递了出去。**

---

## 3. 为什么它不是「R0-1 修错了」

- R0-1 的闸门（`Runtime.setActivity(() -> null)`）**工作正常**：本轮全程 0 次 `activity-read`，说明「正规路径」确实被关死了；
- 但站点**绕过了它**（拿到 Activity 的另有其路），所以 R0-1 的 `AppWindowGuard.recreate()` 在真机上仍然是唯一有效手段——这正好印证 M0 任务的核心判断：**MAZHA 缺的是统一交互接管，而不是再加一道拦截**。

---

## 4. 本轮未改变任何行为（可核对）

| 断言 | 证据 |
|---|---|
| `Spider.getActivity()` 返回行为不变 | `Runtime.setActivity` lambda 仍 `return null`（只多打日志 + `stackOf` 辅助） |
| `Runtime.dialog()` / `Host.dialog()` 不变 | 未触碰 `CatVodEngine.java:222-225`、`kernel/.../Host.java` |
| 不关闭/不替换第三方 Dialog | 探针只读：`Factory2.onCreateView` **两条分支均 `return null`**；无 `dismiss()`；无屏蔽点击；无延时 |
| `AppWindowGuard` 触发条件不变 | `git show --stat 8330474` 无 `AppWindowGuard.kt` |
| 业务代码不变 | `git diff dd0caf4..HEAD -- lib test pubspec.yaml` 为空 |

---

## 5. 判定表

| 项 | 判定 |
|---|---|
| 真机完整观察（一次弹窗） | **PASS**（10:31:35 抓到完整窗口/Context/树/生命周期） |
| C1 | **REJECTED**（明文 ActivityThread 链路不存在；inflate 观察亦不支持） |
| C2 | **REJECTED**（单一 Activity + 同 token） |
| C3 | **CONFIRMED（事实层）**；**泄漏点 NOT FOUND** |
| Dialog 行为未变 | PASS |
| 全量测试 | NOT TESTED（本轮为 Android-only 观察代码；历史基线 885/16 未触碰） |
| `flutter analyze lib` | 243 issues / 0 error（与 R0 同数） |
| 工作区 | clean |

---

## 6. 下一步最小可行取证点（已定位到可执行的一步）

**在弹窗出现瞬间，扫描「谁持有这个 Activity 实例」**：

1. 探针在检测到 `count>=2` 时，遍历
   - `dexClassLoader` 里所有已加载的 jar 类；
   - `com.github.catvod.**`、`com.fongmi.**`、`com.m3catvod.**` 的已知类；
   用反射读它们的 **static 字段**，凡是值 `=== selfActivity`（同一个实例）的，打印 `类名.字段名`；
2. 同时对 `AppHolder`、`GripEngine`、`CatVodBridge`、`KernelBridge`、`JsSpider`、`DocumentBridge`、`ShareBridge` 的**实例字段**做一次同身份比对；
3. 命中即定位到泄漏点，随后才能决定 M1 的接管落点（以及是否需要在 `CatVodEngine` 侧改「只发 Application」）。

这一步是**只读反射 + 一次重建**（约 30 行、一次 3 分钟构建），不需要新增任何交互逻辑，也不违反 M0 的禁令。

---

## 7. 本轮交付物

| 类型 | 内容 |
|---|---|
| 代码 | `8330474 test(host): m0 dialog-source probe (inflate/activity/window observation only)` — `HostSourceProbe.kt`（215 行）、`MainActivity.kt`（+4）、`CatVodEngine.java`（+17，含 `stackOf`） |
| 报告 | `9640bba`（初版 INCONCLUSIVE）+ 本文件（终版，含真机观察） |
| 证据目录 | `docs/evidence/source_p7_phase_m0/`：`m0_probe_log.txt`(25,078 B)、`m0_dumpsys_window.txt`(150,604 B)、`m0_dumpsys_activity.txt`(80,191 B)、`m0_fty_dex_scan.txt`(373 B)、`m0_token_dialog_2071.png`(410,403 B)、`m0_detail_after_guard.png`(87,349 B) |
| APK | **2071**：`18,830,616 B`、SHA256 `474715A590E00E3D2E2DE0A9823C594CD78E65EA852FC720CEA28B0CF00C7A44`、versionCode 2071、装机 `2026-11-25 10:22:57`、SM-W9025 / Android 15 |
