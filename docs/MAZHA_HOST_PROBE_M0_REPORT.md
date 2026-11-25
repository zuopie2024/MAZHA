# MAZHA Host Probe M0 —— 「请输入Token」原生 Dialog 来源定位实验报告

> 任务：m77534（基于设计审计 `ade20ac`）。本轮**只做观察**，不接管、不改行为。
> 结论先行：**C1 / C2 / C3 三条均未取得决定性证据 → 本轮判定 INCONCLUSIVE**。
> 原因不是代码没做出来，而是**真机在完成观察前锁屏/休眠**，探针日志一条都没拿到（详见 §4）。按任务纪律「设备状态不允许操作时立即停止」我停在了这里，没有解锁、没有盲点。

---

## 1. 本轮交付的观察代码（已提交 `8330474`）

| 文件 | 改动 | 作用 |
|---|---|---|
| `android/app/src/main/kotlin/com/m3catvod/HostSourceProbe.kt` | 新增（214 行） | 三条只读通道：`LayoutInflater.Factory2`（记录 inflate 调用栈，**永远 `return null` 不接管**）、`Application.ActivityLifecycleCallbacks`（记录本进程每个 Activity 的创建/销毁与实例身份）、500 ms 窗口轮询（反射 `WindowManagerGlobal.mViews`，记录每个窗口的 `type` / `token` 身份 / 根视图 `Context` 类与实例 / 控件树摘要） |
| `android/app/src/main/kotlin/com/m3catvod/MainActivity.kt` | `onCreate` 里 `HostSourceProbe.install(this)`（+4 行） | 装配探针 |
| `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java` | `Runtime.setActivity` lambda 内加 `HOST PROBE activity-read thread=… + 调用栈`（+17 行，其中 `stackOf(int)` 辅助方法） | C3：记录「谁在读 Activity」，**返回值仍是 `null`** |

**未改**（逐项对照任务 §五）：`Spider.getActivity()` 返回行为（仍转 `Runtime.activity()`，仍返回 null）、`Runtime.dialog()`（仍返回 `""`）、`Host.dialog()`、`AppWindowGuard`（`git diff` 里该文件零改动，`INTERVAL_MS/STRAY_TICKS/RECREATE_COOLDOWN_MS` 全未动）、未新增任何 Drawer / 二维码授权逻辑、未改播放/订阅/账号。

日志字段覆盖任务 §四要求：时间戳（`t=<elapsedRealtime>`）、线程、Activity 类名与实例（`SimpleName@identityHash`）、Window token（`token=<identityHash hex>`）、Dialog 类型（`ty=`）、调用栈（inflate 与 activity-read 两处）、Spider 标识（随 `JAR ACTIVITY BLOCKED` 同线程栈出现）、source/site/generation（由既有 `SPIDER life` 行给出）。
**不记敏感内容**：`EditText` 只记 `hint` 与 `empty=`，绝不记输入值；二维码只记 `drawable` 类名，不记内容；Token/Cookie 一律不落日志。

## 2. 本轮已获得的证据（真机，APK 2071 / SM-W9025 / Android 15）

| 证据 | 内容 | 对 C1/C2/C3 的意义 |
|---|---|---|
| E1 窗口形态（R0-1 与 2070 已确证，本轮未变） | 弹窗时 `dumpsys window windows` 多出 `Window #16 … ty=BASE_APPLICATION fmt=TRANSLUCENT`；探针行 `count=2 \|#0 … ty=1 \|#1 DecorView … ty=2 act=MainActivity` | **C2 弱否证**：`act=MainActivity`，没有第二个 Activity 类名出现（但不等价于「加固壳一定不用别的 Activity」，需 lifecycle 回调证据） |
| E2 控件树 | `uiautomator dump`：`android.widget.EditText` ×1、`android.widget.Button` ×3、`android.widget.TextView` ×1 | 说明是**标准 AlertDialog 布局**（标准控件），不是自绘 Window —— 这决定了「将来可接管」的技术前提 |
| E3 三条正规路径均不产生窗口 | `Runtime.activity()` 由宿主设为返回 null（`CatVodEngine.java:217`，本轮 lambda 内只多打日志）；`Runtime.dialog()` 返回 `completedFuture("")`（`:222-225`）；`Host.NONE.dialog()` 返回 failedFuture（`Host.java:11-28`） | **C1/C3 的必要性**：窗口既然出现，就必然绕过了这三条路径之一 —— 但**哪一条被绕过、怎么绕过，本轮没有抓到** |
| E4 无 `JAR ACTIVITY BLOCKED` | 09:26 / 09:40 / 10:0x 多次复现中，该行**一次都没出现** | 说明站点**没有**走 `Spider.getActivity()` → `Runtime.activity()` 这条被拦截的路径（或走了但未触发日志——本轮新加的调用栈日志将用于区分，尚未取得） |

## 3. C1 / C2 / C3 判定

| 候选 | 判定 | 依据 | 缺什么 |
|---|---|---|---|
| **C1 jar 反射拿 Activity**<br>（`ActivityThread` / 自家静态字段 / `mInitialApplication`） | **INCONCLUSIVE** | `Factory2` 已装配、`onCreateView` 会打调用栈；但**本轮没能复现弹窗**，因此一条 `HOST PROBE inflate …` 日志都没有 | 解锁后复现一次弹窗，读 `HOST PROBE inflate` 栈：若栈里出现 `com.github.catvod.spider.*` 或 `android.app.AlertDialog` 链，则 C1 成立（站点自建 AlertDialog 必然经 Activity inflater 或直接 `new TextView(ctx)`） |
| **C2 加固壳独立 Activity** | **INCONCLUSIVE（当前证据倾向 REJECTED）** | E1 显示窗口 `act=MainActivity`；`dumpsys activity` 未观察到第二个 `com.m3catvod` Activity 记录 | lifecycle 回调日志（APK 2071 已装但未运行到弹窗）将给出「本进程是否创建过 >1 个 Activity」的确定性答案 |
| **C3 宿主泄漏 Activity** | **INCONCLUSIVE** | `Runtime.setActivity` 的调用栈日志已就位（`HOST PROBE activity-read`）；`seedStaticContext`（`CatVodEngine.java:1742-1777`）只塞 `context`（Application），理论上不会给 Activity | 需要一次弹窗，看是否有 `HOST PROBE activity-read` 行；若无，则 C3 也被否证，真正供体只剩「jar 内部反射」这一支（C1） |

**一句话**：现有证据把「C2 加固壳 Activity」「C3 宿主显式泄漏」都压到低概率，但**没有任何一条被确证或彻底否证**；C1 仍是主要嫌疑（标准 AlertDialog + EditText/Button 的组合，符合站点用 `Runtime.context()` 或反射拿 Activity 后自建弹窗）。

## 4. 为什么本轮没有完成观察（阻塞点）

1. 10:22:57 安装 APK 2071（`18,830,616 B`、SHA256 `474715A590E00E3D2E2DE0A9823C594CD78E65EA852FC720CEA28B0CF00C7A44`）后 `am start` 拉起，10:23:17～10:23:43 进程在前台；
2. 我按坐标去开「搜索 → 走马上任 → 易搜《大博弈》」，**同一时刻设备因息屏进入 Dozing**（`mWakefulness=Dozing`、`mDreamingLockscreen=true`）；
3. `logcat` 里**没有任何 `M3CatVod` / `HOST PROBE` 行**（缓冲在 09:51 之后的唯一 FATAL 是历史 `NanoHttpd` 崩溃，与本轮无关）——说明这次启动没有跑到弹窗，探针也就没有可记录的素材；
4. 按任务纪律「设备状态不允许操作时立即停止」，我**只按了一次 WAKEUP 键**确认状态（仍是锁屏），随后停止，没有解锁、没有盲点、没有循环点击。

> 这不是「探针不工作」的结论，也不是「问题不存在」的结论——**只是没拿到那一次观察**。

## 5. 证明本轮未改变行为

| 断言 | 证据 |
|---|---|
| 第三方 Dialog 行为不变 | `HostSourceProbe` 的 `Factory2.onCreateView` **两条分支都 `return null`**（不接管、不替换视图）；未加任何 `dismiss()`/`recreate()`/延时/屏蔽点击 |
| `Spider.getActivity()` 不变 | 仍为 `return Runtime.activity();`（`Spider.java:50-52` 未改）；lambda 仍 `return null` |
| `Runtime.dialog()` / `Host.dialog()` 不变 | `CatVodEngine.java:222-225` 与 `kernel/host/Host.java:11-28` 均未改 |
| `AppWindowGuard` 触发条件不变 | `git show --stat 8330474` 只含 3 个文件；`AppWindowGuard.kt` 未在 diff 中 |
| 业务代码未动 | `git diff dd0caf4..8330474 -- lib test pubspec.yaml` 为空；Android 侧只 3 个文件（其中 2 个 + 日志行） |

## 6. 构建 / 静态检查 / 测试

| 项目 | 结果 |
|---|---|
| Kotlin/Gradle 构建 | `flutter build apk --release --target-platform android-arm64 --build-number=2071` → **BUILD SUCCESSFUL**（首轮因我写的 lifecycle 回调 `= Log.i(...)` 返回 `Int` 编译失败，已改为块体，属纯编译修正） |
| APK 2071 | `18,830,616 B`、SHA256 `474715A590E00E3D2E2DE0A9823C594CD78E65EA852FC720CEA28B0CF00C7A44`、versionCode **2071**、装机 `2026-11-25 10:22:57`、SM-W9025 / Android 15 |
| `flutter analyze lib --no-pub` | **243 issues / 0 error**（与 R0 基线同数） |
| `flutter test` | 本轮未跑全量（改动全在 `android/`，`flutter test` 不覆盖 Kotlin；不跑不报 PASS）。历史基线仍为 **885 passed / 16 failed（B1–B16）**，本轮未触碰这些用例 |
| 提交 | `8330474 test(host): m0 dialog-source probe (inflate/activity/window observation only)`（3 files / +236 −1），`git status` clean |

## 7. 下一步最小取证点（只需要一次解锁 + 一次复现，约 10 分钟）

1. **用户解锁设备**（本会话不解锁、不改锁屏设置）；
2. 打开已装的 2071 → 搜索「走马上任」→ 点「易搜｜四盘」的《大博弈》详情；
3. 弹窗出现瞬间抓：`adb logcat -d -s M3CatVod`（关键行 `HOST PROBE inflate …`、`HOST PROBE win#1 …`、`HOST PROBE activity created/resumed …`、`HOST PROBE activity-read …`）、`dumpsys window windows`、`dumpsys activity activities`；
4. 判读规则：
   - 有 `HOST PROBE inflate` + 栈里出现 `AlertDialog`/`com.github.catvod.spider.*` → **C1 CONFIRMED**；
   - 有 `HOST PROBE activity created` 且类名非 `MainActivity` → **C2 CONFIRMED**；
   - 有 `HOST PROBE activity-read` 行 → **C3 CONFIRMED**（栈会指出泄漏点）；
   - 三者都没有 → 三条同时 REJECTED，剩余唯一可能：jar 用反射直接在 `ActivityThread` 内部拿 Activity（此时下一步最小取证点是 hook `WindowManagerGlobal.addView` 打调用栈，或在 `:spider` 子进程跑 spider 做对照）。

## 8. 判定表

| 项 | 判定 |
|---|---|
| 探针代码（观察能力） | **PASS**（编译通过、装机成功、三条通道齐备） |
| C1 判定 | **INCONCLUSIVE** |
| C2 判定 | **INCONCLUSIVE**（现有证据倾向 REJECTED） |
| C3 判定 | **INCONCLUSIVE** |
| 真机完整观察 | **BLOCKED**（设备锁屏，未解锁） |
| 行为未改变 | **PASS**（静态 diff + 代码路径） |
| 全量测试 | **NOT TESTED（本轮）**（Android-only 改动） |
| 工作区 | **clean** |
