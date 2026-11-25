# MAZHA Spider Host Interaction Bridge —— 设计与技术可行性报告

> 任务来源：m77507「Spider 原生弹窗自动识别、统一接管与网盘扫码联动」。
> **本轮只做设计审计，不改运行时**（除未来评审通过后的最小试点）。基线：`dd0caf4`（R0 完成）。APK 2070。
> 这份文档的第一原则是**不夸大**：能接管的写「可接管」，不能接管的写「技术边界」，未知的写「未知 + 证明方法」。

---

## 0. 结论速览

| 问题 | 结论 |
|---|---|
| `Spider.getActivity()` 现在返回什么 | `Runtime.activity()`。MAZHA 现在**故意把它设成返回 null**（`CatVodEngine.java:217`，R0-1 改动），并在返回前打 `JAR ACTIVITY BLOCKED` |
| 那为什么「请输入Token」还能弹出来 | **未定位到确切供体**。R0-1 只证明了「它是本进程的原生窗口（`ty=2`、Activity 上下文），且不来自 MAZHA 自己的代码」。§2 给出三条候选路径与**逐条证伪方法** |
| 任意历史 JAR 的原生 Dialog 能否无损自动接管 | **不能承诺「任意」**。可接管范围：标准 `AlertDialog` + 标准控件（`EditText`/`Button`/`TextView`/`ImageView`），通过 `LayoutInflater.Factory2` + 视图树回读 + 反写 + `performClick()`；不可接管：自绘 `Window`/`SurfaceView`/`WebView` 主界面、非 Activity 上下文创建的窗口、加固壳自带 Activity |
| 二维码能不能自动认 | 能：`ImageView` 里的 Bitmap 可用仓内已有 ZXing 解码（`ZxingRuntimeProbe` 已证明 ZXing 在 release 可用），得到二维码文本后按 host/scheme 判 Provider；**只有图片没有上下文时不得猜 Provider** |
| `AppWindowGuard.recreate()` 去留 | 降级为**最后一级故障恢复**，且必须先在「已登记业务窗口」白名单之外才允许触发；不得因为出现合法 Dialog 就重建 |
| 唯一 UI | 仍是现有 Drawer 体系（`PanQrLoginDrawer` + 新增 `SpiderInteractionDrawer`），一 Provider 一套 UI 的做法明确禁止 |

---

## 1. 现状审计：Spider 拿 Activity 的真实链路

### 1.1 内核侧（vendored，可读可改但不该改）

| 事实 | 位置 |
|---|---|
| `Spider.getActivity()` 直接转发 `Runtime.activity()` | `android/kernel/src/main/java/com/github/catvod/crawler/Spider.java:50-52` |
| `Runtime.activity()` 对 null / `isFinishing()` / `isDestroyed()` 有保护 | `android/kernel/src/main/java/com/github/catvod/Runtime.java:38-42` |
| `Runtime.dialog(...)` 未设置时返回 failedFuture | `android/kernel/src/main/java/com/github/catvod/Runtime.java:56-60` |
| 站点基类自带 `Dialog` 字段与 `closeDialog()` | `android/kernel/src/main/java/com/github/catvod/crawler/Spider.java:32`、`:42-44` |

### 1.2 宿主侧（MAZHA 自己写的）

| 事实 | 位置 |
|---|---|
| 引擎保存 `activity` 字段，但 `context` 存的是 **Application** | `android/catvod/src/main/java/com/m3catvod/catvod/CatVodEngine.java:184-187` |
| `Runtime.set(this.context)`（Application） | 同上 `:189` |
| **`Runtime.setActivity(() -> null)`** + 日志 `JAR ACTIVITY BLOCKED` | 同上 `:210-220`（R0-1 改动） |
| `Runtime.setToast(...)` 只写日志 | 同上 `:221` |
| **`Runtime.setDialog(...)` 直接返回空串** | 同上 `:222-225` |
| jar 的 `Init.init(Context)` 收到的是 Application | 同上 `:1425-1431`，注释明确「对齐 FongMi：Init.init 收的是 Application」 |
| 反射把 Application 塞进 jar 的静态 Context/Activity/Application 字段（只补 null） | 同上 `:1742-1777`（`seedStaticContext`）、`:1785+`（`seedAllContextFields`） |
| JS 侧 dialog 走 `Host.dialog(...)`；`Host.NONE` 默认返回 failedFuture | `android/kernel/src/main/java/com/fongmi/quickjs/host/Host.java:11-28`、`android/kernel-quickjs/src/main/java/com/fongmi/quickjs/method/Dialogs.java:60`、`Global.java:73/83` |

**推论**：按现有代码，`Spider.getActivity()` 返回 null、`Runtime.dialog()` 返回空串、`Host.NONE.dialog()` 失败——
**三条「正规」路径都不该产生窗口**，但真机确实出现了 `ty=2` 的原生 Dialog（R0-1 证据）。所以供体在正规路径之外。

### 1.3 R0-1 已确证的窗口事实（不重复推测）

- `dumpsys window windows`：多出 `Window #16 … ty=BASE_APPLICATION fmt=TRANSLUCENT`；
- `AppWindowGuard` 探针（APK 2070）：正常 `count=1`（`DecorView ty=1`），弹窗时 `count=2` 且 `#1 … ty=2 act=MainActivity`；
- `uiautomator dump`：`android.widget.EditText` ×1、`android.widget.Button` ×3、`android.widget.TextView` ×1；
- 结论：**是原生 Dialog（`TYPE_APPLICATION=2`），且挂在 MainActivity 的 window token 上**，不是 Flutter 画的。

---

## 2. 未解问题：谁把窗口建出来的（三条候选 + 证伪方法）

> 这一节是整份设计的地基。**在定位供体之前，任何「接管」都是盲改。** 三条候选互斥，每条都有可执行的判定实验。

| # | 候选 | 机制 | 证伪/证实方法 | 若成立的含义 |
|---|---|---|---|---|
| C1 | **jar 内部反射拿 Activity** | 站点用 `ActivityThread.currentActivityThread()` / `mInitialApplication` / 自家静态字段（被 `seedStaticContext` 塞的是 Application，但如果站点自己 `Class.forName("android.app.ActivityThread")` 拿 `mActivities`，就能拿到 Activity） | 在 `Activity` 创建后 hook：给 `MainActivity` 装 `LayoutInflater.Factory2`，把每次 `onCreateView` 的调用栈（`Thread.currentThread().stackTrace` 前 12 帧）写日志 —— 建 Dialog 必然要 inflate | 宿主无法从「不提供 Activity」这一侧根治；只能在**视图层**接管（§4.2） |
| C2 | **加固壳自带 Activity** | 某些 guard jar 反射启动自己的 Activity（`startActivity`），再在它上面弹窗 | 布局 dump 里的 `act=` 若是别的 Activity 类名即成立；R0-1 探针显示 `act=MainActivity`，**目前不支持** | 需要在 `ActivityLifecycleCallbacks` 里登记「非 MAZHA 的 Activity」，并禁止其成为交互承载 |
| C3 | **宿主某处仍把 Activity 交出去** | 例如 `seedStaticContext` 的字段集合里某个类的类型是 `Activity` 且被塞了 Application（类型不匹配会被 catch 跳过），或某条桥（`CookieBridge`/`GripEngine`）把 `this`（Activity）传进 jar 可达的对象 | `git grep` 全仓 `Activity` 传递点 + 运行时在 `Runtime.setActivity` 的 lambda 里打调用栈（当前只打日志字符串，没打栈） | 这是**最好修**的一条：改传递点即可 |

**下一步必做的实验（R0-1b，20 分钟级）**
1. 给 `MainActivity` 装 `LayoutInflater.Factory2`（只记录、不改行为），弹出 Token 窗口时 dump 一次栈 + 视图类名；
2. `Runtime.setActivity` 的 lambda 内 `Log.w(TAG, "JAR ACTIVITY BLOCKED at\n" + stacktrace)`（确认是否有调用）；
3. `dumpsys activity activities` 看是否存在第二个 Activity 记录；
4. 三条都落空 → 升到 C1 的深层变体（`WindowManagerGlobal.addView` 的调用栈），仍落空则用 §4.3 的「进程隔离」兜底。

> 在报告里**不得**写「已确证由 Spider.getActivity() 弹窗」，只能写「已知是本进程原生 Dialog，供体待定（见 C1–C3）」。

---

## 3. 统一交互模型（Host Interaction Bridge）

### 3.1 分层

```
站点（jar / JS）
   │ ① 正式 API（新/可改站点）
   │    SpiderHost.showInput / showQr / showConfirm / showChoice / showMessage / showFilePicker
   │ ② 旧路径（不可改站点）
   │    Spider.getActivity() → AlertDialog（C1/C2/C3 之一）
   ▼
HostInteractionService（Kotlin，单例，进程内）
   │  - 生成 interactionId / 绑定 siteKey + spider 实例 + 请求类型 + generation
   │  - request 描述（JSON）
   ▼
MethodChannel `m3catvod/host` → Flutter
   ▼
SpiderInteractionDrawer（统一 Drawer，M3 Expressive）
   │  - 输入型：TextField（预填 hint/默认值）
   │  - 选择型：单选/多选列表
   │  - 二维码：交给 PanQrLoginDrawer（现有）
   │  - 确认型：正文 + 主/次按钮（按钮文案沿用站点原文）
   ▼
结果回填 → HostInteractionService.resolve(interactionId, result)
   │  - 正式 API：直接 complete 站点等待的 CompletableFuture
   │  - 旧路径：反写控件 + performClick（见 §4.2）
```

### 3.2 交互描述（`HostInteractionRequest`）

字段（Kotlin 与 Dart 双侧一一对应，版本号 `v:1`）：

| 字段 | 说明 |
|---|---|
| `interactionId` | 宿主生成（`host_<seq>_<rand>`），全局唯一 |
| `siteKey` / `sourceId` | 来源站点；切源后旧请求必须失效 |
| `spiderId` | Spider 实例身份（`siteKey + generation`），用于「切源后旧弹窗不污染」 |
| `generation` | 引擎代次；重建/切源时自增，旧 generation 的请求一律拒绝 |
| `kind` | `input` / `qr` / `confirm` / `choice` / `message` / `filePicker` |
| `title` / `body` | 站点原文，不改写 |
| `fields[]` | `{key,label,hint,defaultValue,obscure,maxLength}` |
| `options[]` | `{key,label,selected}`（单选/多选） |
| `buttons[]` | `{key,label,kind:primary|secondary|destructive}`，**顺序与文案沿用站点** |
| `qr` | `{bitmapBase64, text, providerHint}`（见 §5） |
| `provider` | 识别结果：`quark|baidu|uc|aliyun|unknown` |
| `timeoutMs` | 默认 120 s（站点侧 10 s 的超时**不**等于交互超时） |
| `createdAt` / `expiresAt` | 生命周期 |

回填：`{interactionId, action: submit|cancel|timeout|dismissed, values:{...}, buttonKey}`。

### 3.3 生命周期与并发纪律

- **一站点一交互**：同一 `siteKey + spiderId` 同时只允许一个活跃交互；重复请求 → 复用并 `dedupe` 计数（不弹第二次）。
- **防重复提交**：`resolve` 幂等，第二次同 `interactionId` 直接返回上一次结果，不重复回调。
- **切源/切页清理**：`generation++` 时对旧 generation 的所有交互发 `dismissed`，站点侧 Future 以 `CancellationException` 失败（明确不等于「用户取消」）。
- **页面退出**：Flutter `dispose` → `host.cancel(interactionId)`；站点回调不复活。
- **超时**：120 s 后 `action=timeout`，站点侧得到明确失败，而不是永久挂起。

---

## 4. 两条兼容路径

### 4.1 A 路径：正式 Host API（新站点/可改站点）

- 形态：`Spider.init(context, extend)` 里可拿 `HostInteractionService.get()`；或通过 `extend` 里的 `hostApiVersion` 声明能力；
- 优点：语义完整（输入值、按钮、取消、回调全在宿主掌控）；
- 缺点：**现有 219 个 jar 站不会用**——它们不知道这个 API。所以 A 路径只是「未来正确姿势」，不能解决存量。

### 4.2 B 路径：旧 JAR 原生 Dialog 的接管（存量，技术边界明确）

**可用的两个钩子（都需要在 Activity 上，且都是 Android 公开机制）**

| 钩子 | 作用 | 局限 |
|---|---|---|
| `LayoutInflater.Factory2`（`MainActivity.setFactory2`） | 站点用 Activity 的 inflater inflate Dialog 内容时，我们能**看到**每个控件（`EditText`/`Button`/`ImageView`）并记录 | 站点若用 `LayoutInflater.from(application)` 或用代码 `new EditText(ctx)`，则**不经过** Factory2 |
| `WindowManagerGlobal.mViews` 只读快照（已有探针） | 定位「新出现的 `ty=2` 根视图」 | 只能拿到根视图，拿不到 `Dialog` 对象；**只读，不删** |

**接管流程（能接管时的标准动作）**

1. 探针发现 `count` 从 1 变 2，且新窗口 `ty=2`、Activity ∈ 允许集合 → 记为 `pending native dialog`；
2. 通过 Factory2 收集到的控件引用（或对根视图 `ViewGroup` 深度遍历）提取：
   `EditText` 的 hint/当前值、`TextView` 文案、`Button` 文案（确定/QRCode/取消 等）、`ImageView` 的 `Drawable`；
3. 组装 `HostInteractionRequest{kind: input 或 qr}` → 推给 Flutter Drawer；
4. 用户在 Drawer 里提交 → Kotlin **反写原控件**：
   - 输入型：`editText.setText(value)`；然后对「主按钮」`performClick()`；
   - 取消型：对「次按钮」`performClick()`；
   这是**利用站点自己的回调**，不重写站点逻辑，也不伪造结果；
5. 若站点点击后自己 `dismiss()` → 探针看到 `count` 回到 1，关闭 Drawer；
6. 若站点点击后仍不关（加固壳常见）→ 90 s 后由守卫 `dismiss`（**只对已登记窗口**，见 §7）。

**明确不可接管（写进技术边界，评审时不要当成待办）**

- 自绘 `Window` / `SurfaceView` / `WebView` 全屏交互（不是控件树，无法回读）；
- 用非 Activity 上下文创建、靠 `TYPE_APPLICATION_OVERLAY` 显示的窗口（无 Activity token，探针 `ty` 不是 2）；
- 加固壳自己起 Activity 承载的交互（C2）；
- 站点在**后台线程**里直接操作 UI（本身就违反 Android 线程模型）——这类调用本身就不可靠。

> 结论一句话：**标准 AlertDialog 能接管（观察 + 反写 + performClick）；非标准窗口不能，只能「识别 + 提示 + 恢复」。**

### 4.3 C 路径：进程隔离（终极兜底，本轮只做可行性结论）

把 spider 运行时放进 `:spider` 进程，用 AIDL/Messenger 通讯：
- 站点弹窗弹在子进程，**物理上不可能**挡住 Flutter 主进程的触摸；
- 代价：Spider 与宿主跨进程（`getActivity()` 语义变化、Cookie/Proxy/数据库都要搬或代理）、`CatVodEngine` 全部同步调用要改异步；
- 结论：**可行但成本高**，建议作为「若 C1 证成立且 B 路径覆盖率不足」时的备选，不排进 R0/R1。

---

## 5. 二维码识别与 Provider 识别

### 5.1 提取

- 首选：`ImageView.getDrawable()` → `Bitmap`（`AdaptiveIconDrawable`/`VectorDrawable` 需先 `toBitmap()` 兜底）；
- 解码：仓内已 vendored ZXing（`com.m3catvod.kernel.ZxingRuntimeProbe` 证明 release 下 ZXing 类可用），`MultiFormatReader` 解 `QR_CODE`；
- 失败：返回 `{text:null, bitmapBase64:...}` —— **仍然可以在 Drawer 里展示二维码**（用户可自己扫），但不进入任何授权流程。

### 5.2 Provider 判定（证据优先级，不允许只看图片）

```
1) 二维码文本本身：解析 URL → host
      pan.quark.cn → quark
      pan.baidu.com → baidu
      drive.uc.cn / fast.uc.cn → uc
      alipan.com / aliyundrive.com → aliyun
2) Dialog 文案：含「夸克 / 百度 / UC / 优汐 / 阿里 / 嘟嘟」等站点原文（仅作辅助，不单独定案）
3) 站点上下文：siteKey 的 `ext.Cloud-drive`、该站历史成功记录（若已有持久化记录，用它；**不要为这件事新造一张表**）
4) 已有凭据状态：对应 Provider 是否已登录（影响是「授权」还是「刷新」）
5) 以上全无 → provider=unknown
       → Drawer 只展示二维码 + 明确文案「未能判定网盘，请扫码后在站点内继续」
       → 不调用任何 Provider 的授权接口（严禁拿夸克接口跑百度/UC）
```

复用现有实现：`lib/catvod/pan_provider.dart` 的 `detectPanProvider` / `PanShareRef.parse` / `PanProvider`；Flutter 侧 `lib/data/pan_qr_wiring.dart` 的 `quarkQrProviderProvider` / `aliyunQrProviderProvider` / `panQrRegistryProvider`。

### 5.3 与现有原生扫码 Drawer 的关系

- **Drawer 只有一个**：`lib/ui/pan/pan_qr_login_shell.dart` 的 `PanQrLoginShell` / `showPanQrLoginDrawer`；
- 夸克：`QuarkQrProvider` + `NativeQuarkQrBackend`（原生 `m3catvod/quark` 的 `startAuth/poll/exchange`）；
- 阿里：`AliyunQrProvider`（webAssistedQr，WebView 页面事件，**没有远程 poll**，不许伪造）；
- 百度 / UC：**当前没有官方授权实现**（`B-02` 已登记 BLOCKED）。因此「自动联动」对这两家的落地方式只能是：
  1. 从弹窗里拿到二维码 → 在统一 Drawer 展示 → **用户用官方 App 扫码**；
  2. MAZHA 只能**等待站点自己的轮询**把登录态写进它自己的 Cookie/Token，再由宿主读取（不自造授权协议）；
  3. 无法确认登录结果时，如实显示「等待站点确认」，不谎报成功。

---

## 6. 唯一 UI 规则（落地约束）

| 交互 | 承载 |
|---|---|
| 二维码 | `PanQrLoginDrawer`（现有） |
| Token / Cookie / 分享链接 / 普通文本 | `SpiderInteractionDrawer`（新增，Drawer 内表单） |
| 单选 / 多选 / 文件选择 | 同上，列表型 |
| 确认 / 取消 / 重试 | 同上，按钮型（文案沿用站点原文） |
| 错误 / 提示 | 统一反馈（SnackBar / Drawer 内错误行），不用原生 Toast |

禁止：站点各自弹不受管窗口（→ 探针 + 接管）、直接销毁所有 Dialog（→ 只对已登记窗口 action）、每家网盘一套 UI、网页裁切当二维码、「二维码出现 = 授权成功」。

---

## 7. `AppWindowGuard` 改造方案（现在就该改，评审通过即执行）

### 7.1 窗口分类（替代现在「count>=2 就重建」）

| 类别 | 判定 | 动作 |
|---|---|---|
| K1 MAZHA 自有合法窗口 | `ty=1` 的 `DecorView`（主窗口）、Flutter 的 popup/dialog route（不出新窗口） | 无视 |
| K2 已登记 Spider 业务窗口 | 探针发现 `ty=2` **且** `HostInteractionService` 里存在同 generation 的活跃交互 | 不重建；由 Drawer 驱动完成/取消 |
| K3 未登记第三方窗口 | `ty=2` 但无对应交互（站点绕过 API 直接弹） | 先尝试**登记 + 接管**（§4.2）；6 s 内接管成功 → K2；失败 → K4 |
| K4 超时残留 | 站点已报错/超时（`source 10 s 无响应`）但窗口仍在 | 允许 `dismiss`（仅对本进程、且已识别为 `ty=2` 的窗口做**受控关闭**，走 `Dialog.dismiss()` 而非删 `mViews`） |
| K5 真正异常/无响应 | 窗口在但视图树读不到任何控件、或点击无反应 | 最后一级：`recreate()`（保留为兜底，**不得默认**） |

### 7.2 关键修正（必须落到代码评审清单里）

1. **合法业务窗口不触发 `recreate()`**（K2 白名单）；
2. 触发前先尝试 `HostInteractionService` 接管（K3）；
3. 恢复时**优先保留业务上下文**：现状 recreate 会回首页。可选改进：
   - 方案 1（低成本）：重建前把当前路由写入 `restore-route`，冷启后自动 `push` 回详情页（Flutter 侧 `RouteContext` 已具备 `siteKey/flag/id`，E-W1 已落地）；
   - 方案 2（中成本）：`Fragment`/多 `FlutterEngine` 保活（改动大，建议 R2 再谈）；
   - 默认采用方案 1，并在 R0-1 报告里把「退回首页」标注为**待改进**而非已解决。
4. 所有动作写日志：`APP WINDOW GUARD kind=K2 interaction=host_12 action=drawer` / `kind=K5 action=recreate restore=1`。

---

## 8. 迁移策略（存量 → 新模型）

| 阶段 | 内容 | 风险 |
|---|---|---|
| M0（本轮） | 只出设计；探针加 `Factory2` 取证（不改行为） | 极低 |
| M1 | 落地 `HostInteractionService` + `m3catvod/host` 通道 + `SpiderInteractionDrawer`（input/confirm/choice/message）；**先只接「未登记窗口 → 提示」**，不接管 | 低（新代码，默认关闭） |
| M2 | 打开 B 路径接管：`AlertDialog` + `EditText`/`Button` 反写与 `performClick`；白名单站点（先 易搜/四盘）灰度 | 中（反写失败要能回退到「只展示」） |
| M3 | 二维码联动：`ImageView` → ZXing → provider → `PanQrLoginDrawer`；只对 quark/aliyun 真正走授权，baidu/uc 只展示 + 等站点确认 | 中高（授权语义必须真实） |
| M4 | `AppWindowGuard` 五级分类上线，`recreate` 降为 K5；补路由恢复 | 中 |
| M5（可选） | `:spider` 进程隔离评估 | 高，待 C1 结论 |

回滚：每个阶段用 `hostInteraction=off/observe/takeover` 三级开关（`SharedPreferences` + `--dart-define` 双保险），现场可一键退回 R0 行为。

---

## 9. 测试计划（必须用真实/等效 JAR-JS 调用路径）

**单元/集成（可在 `flutter test` / JVM 侧跑）**

1. `AlertDialogPolicyTest`：`ty=2` + 活跃交互 → 判 K2、不触发恢复；
2. `InteractionDedupeTest`：同 `interactionId` 二次 `resolve` 幂等；同站点并发请求只保留一个；
3. `GenerationGuardTest`：切源后旧 generation 的 `resolve` 被拒且记 `dismissed`；
4. `TimeoutCleanupTest`：120 s 超时 → 站点 Future 失败、Drawer 关闭；
5. `QrProviderTest`：二维码文本 → provider 判定（quark/baidu/uc/aliyun/unknown 五档，含「只有图片无文本 → unknown」）；
6. `NoFakeAuthTest`：provider=unknown 时**零** Provider API 调用（用 mock 断言调用次数 0）。

**设备/端到端（SM-W9025）**

7. 探针用 `Factory2` 记录到 `EditText`+3×`Button` 的 inflate 栈（C1/C3 判定）；
8. 输入 Token → 反写 → `performClick` → 站点继续请求（看 `PROBE`/`SPIDER life` 日志变化）；
9. 取消 → 站点请求中止且不重试；
10. 站点异步弹二维码 → 提取 → Drawer 展示（`provider` 记录在日志）；
11. 合法 Dialog **不**触发 `recreate`（日志里没有 `kind=K5`）；
12. 真正卡死窗口仍能恢复（人为构造：站点不响应 + 窗口残留）。

**判定口径**：每条都要 `PASS / PARTIAL / BLOCKED / NOT TESTED` 四档，且「二维码出现过」不算授权成功、「Drawer 弹出过」不算交互闭环。

---

## 10. 风险与兼容性

| 风险 | 说明 | 缓解 |
|---|---|---|
| R1 `Factory2` 影响面 | `setFactory2` 会接管整个 Activity 的 inflate（含 Flutter 插件视图） | 只观察不替换；`onCreateView` 直接 `return null`（表示不处理） |
| R2 反写失败 | 站点按钮文案不是「确定」、或按钮在自定义布局里 | 按 `Button` 顺序 + 文案双重匹配；失败则降级「只展示 + 用户手动点原生窗口」 |
| R3 合法 Dialog 被误判 | 站点用 Dialog 做业务交互（如选择线路） | 白名单 + 证据门槛（`ty=2` + 有控件树 + 站点 generation 匹配） |
| R4 recreate 频繁 | K5 误触发 → 用户被反复踢回首页 | 冷却 30 s（已有）+ 只对 K5 + 记录 `restore-route` |
| R5 QR 解码率 | 加固壳把二维码画在 `Canvas` 上（不是 ImageView） | 用根视图 `drawToBitmap` 后整图解码兜底 |
| R6 授权语义 | baidu/uc 没有官方授权实现 | 只展示 + 等站点确认，状态写 `BLOCKED`，不伪造 |
| R7 加固壳反调试 | 反射 `WindowManagerGlobal` 可能被检测 | 探针 try/catch + 只在 debug 日志，不影响主流程 |

**兼容性结论**：本方案不动 vendored 内核（`android/kernel*`）、不改线路命名与 provider 分派（E-W1 成果）、不改播放器；新增的是「一层 Host 交互服务 + 一个 Drawer + 五级窗口分类」。

---

## 11. 待评审决策（希望本轮就定）

1. **C1–C3 定位实验是否批准**（只加日志/Factory2 观察，不改行为）——不定位就接管，等于盲改；
2. **B 路径接管范围**是否接受「标准 AlertDialog 可接管、其它只识别 + 恢复」这个边界；
3. **baidu / UC** 是否接受「只展示二维码 + 等站点自身轮询」的降级（否则需外部官方授权方案）；
4. **重建后恢复路由**（方案 1）是否纳入 M4；
5. `hostInteraction` 三级开关是否作为发布默认（建议默认 `observe`，灰度后再 `takeover`）。
