# SOURCE-02-E-R1：Quark 授权浮层定点复验与调用链审查

审查基线：代码 `7232eed`、文档 `7880633`（当前 HEAD，分支 `main`，工作区 clean）
设备：Samsung SM-W9025（W25），包 `com.m3catvod` versionName `0.1.0`，本轮未重新构建 APK。

## 一、实施前检查结论

| 检查项 | 结果 |
| --- | --- |
| `git rev-parse --abbrev-ref HEAD` | `main` |
| `git rev-parse --short HEAD` | `7880633`（文档提交），代码基线仍是 `7232eed` |
| `7232eed` 是否仍为代码基线 | 是。`7880633` 只新增 `docs/SOURCE_02_QR_DIALOG_REVIEW.md`，无代码改动 |
| `git status --short` | 空 |
| 差异范围 | `quark_tv_login_view.dart` +469/−51；`player_view.dart` 4 行（见第三节） |
| 破坏性操作 | 未执行任何 reset/checkout/clean |

## 二、窄窗 / 合盖真机验收：**NOT_TESTED**

**结论：未取得窄窗底部面板截图，本项按 NOT_TESTED 记录。**

过程与原因（按要求停止自动化，不再盲点）：

1. `adb shell wm size 1080x2160` 把窗口压到 392×785dp（`shortestSide=392 < 600`），确认进入紧凑断点。
2. 在「我的」页定位到「夸克网盘」行（`crop` 后测得行中心 y≈975、行内文字 x≈250），点击后应用却切到了「记录」页，未出现授权面板；同一操作在原生 1856×2160 下点击行中心可稳定打开（本轮 `startAuth ok qr.len=4828 qt.len=32`）。
3. 反复尝试三次后停止：窄窗重排导致行位置与命中区在截图与点击之间漂移，继续盲点只会污染证据。

判定依据（代码事实，非截图）：`showQuarkTvLogin` 在 `MediaQuery.sizeOf(context).shortestSide < 600` 时走 `showModalBottomSheet`，`_buildSheet` 会渲染底部面板（圆角 28、拖拽条、`min(W,520)` 宽、`≤H*0.92` 高）。逻辑在场，但**没有真机证据，不能判 PASS**。

待人工复核动作（一次点击即可）：在窄窗/合盖下进入「我的」→ 点「夸克网盘」整行（未登录时整行即入口），观察面板是否从底部弹出。

## 三、`player_view.dart` 修改审查

**修改前后调用链**

- 改前：`PlayerErrorView.onAction` → `_authorizeQuark()` → `Navigator.push(MaterialPageRoute(builder: (_) => const QuarkTvLoginView(embedded: true)))` → 全屏页 → `pop(true/false)`。
- 改后：`PlayerErrorView.onAction` → `_authorizeQuark()` → `showQuarkTvLogin(context)` → 按窗口断点选 `showModalBottomSheet` 或 `showGeneralDialog(card)` → 两者都 `pop(true/false)`。

**代码差异（全文，4 行）**

```diff
-    final bool? ok = await Navigator.of(context).push<bool>(
-      MaterialPageRoute<bool>(
-        builder: (BuildContext ctx) => const QuarkTvLoginView(embedded: true),
-      ),
-    );
+    final bool? ok = await showQuarkTvLogin(context);
```

**逐条回答**

| 问题 | 结论 |
| --- | --- |
| 是否仅接入统一入口 | 是。唯一改动是把「全屏路由」换成「统一入口」，`showQuarkTvLogin` 与 `QuarkTvLoginView` 同文件，import 未变 |
| 是否改变原有播放器业务行为 | 否。`ok == true` 后的 `ref.invalidate(playerProvider(query))`、`debugPrint`、`mounted` 判断全部原样 |
| 是否影响播放页的夸克授权入口 | 入口位置与触发条件不变（仍是 `PlayerErrorView` 的「去扫码授权」），只是呈现形态随窗口变化 |
| 是否引入导航/生命周期/上下文问题 | 未发现。`showGeneralDialog` 与 `showModalBottomSheet` 都走同一 Navigator，返回 `Future<bool?>` 语义与 `push` 一致；`_authorizeQuark` 仍在使用 `context` 前后各做一次 `mounted` 保护；未新增 `await` 之后的 `context` 使用 |

**非必要修改？** 无。这一处是「统一入口」的必要接线；若要完全不动 `player_view.dart`，只能在播放器侧再写一遍断点判断，反而重复。

## 四、OAuth 业务保护审计

对 `git diff 2122b71..HEAD -- lib/ui/pan/quark_tv_login_view.dart` 过滤业务关键字，命中行只有一条**注释**：

```
+  // ── OAuth 业务：本轮未改动（startAuth / poll / exchange / 取消 / 防重） ──
```

逐项核对（代码层面，与基线逐字一致）：

| 项目 | 状态 | 依据 |
| --- | --- | --- |
| `startAuth` | 未变 | `invokeMapMethod('startAuth')`、`qrBase64`/`queryToken` 解析、失败分支一致 |
| query_token 轮询 | 未变 | `Timer.periodic(Duration(seconds: 2), _tick)`、150s TTL 提示一致 |
| confirmed 处理 | 未变 | `case 'confirmed'` → `_exchange(code)` |
| code exchange | 未变 | `invokeMapMethod('exchange', {'code': code})`、失败文案一致 |
| Token 保存 | 未变（在原生侧） | Dart 未触碰存储；`QuarkTvAuth.kt` 本轮零改动 |
| 用户信息读取 | 未变 | 同上，界面只读 `quarkTvStatusProvider` |
| 取消授权 | 未变语义 | `_cancel()` 仍是 `pop(false)`，不调 logout |
| 防重复授权 | 未变 | `_busy` 门控仍在；新增 `_refresh()` 仅把 `_busy` 当闸门 |
| logout 调用链 | 未触碰 | 唯一调用点仍是 `quark_drive_view.dart:_logoutConfirm` 的确认分支 |

本轮未输出任何 Token/Cookie 明文，未扫码、未退出登录、未清除凭据。

## 五、窗口断点审查

现状：`showQuarkTvLogin` 在**打开时**读取 `MediaQuery.sizeOf(context).shortestSide >= 600` 决定形态，之后形态固定。

| 场景 | 行为 | 判定 |
| --- | --- | --- |
| 合盖（2376×968 横 / 窄竖窗） | `shortestSide < 600` → 底部面板 | 设计符合；真机未验 |
| 展开（2176×1812 / 1856×2160） | `shortestSide ≥ 600` → 右下卡片 | 已实测 PASS |
| 分屏 / 多窗口 | 按实际 `MediaQuery` 判定，语义正确；但窄边 < 600 时面板会占满宽度，属预期 | 合理 |
| 弹窗打开期间改变窗口 | 形态**不切换**，内部按新约束重排（实测：1080 宽下卡片重排为 367px，无溢出） | PARTIAL |

结论：`shortestSide` 判据对「打开时选形态」是够用的；不足在于「打开期间窗口变化」不会换形态。这属于体验优化（例如展开屏把卡片拖到一半时合盖），**不是布局缺陷**——没有溢出、没有裁切、没有不可达控件。

最小修法（若后续批准，仅 5 行以内）：把 `showQuarkTvLogin` 改为 `LayoutBuilder`/`MediaQuery` 驱动的 `showAdaptiveDialog` 包装，或在 `_buildCard`/`_buildSheet` 外层加 `LayoutBuilder`，当 `constraints.maxWidth` 跨阈值时重新 `pop` + 重开。本轮**不改**。

## 六、真机验收矩阵

| 项目 | 结果 | 证据/说明 |
| --- | --- | --- |
| 展开屏卡片位置（右下、不占满） | PASS | `E1_sheet_portrait.png`、`R1_05_dark_card.png` |
| 卡片宽高比例 | PASS | 实测约 420×620dp 上限内，边距 24–32 |
| 二维码完整无裁切 | PASS | 同上，含 10px 内边距白边 |
| 刷新保留旧码 + 过渡 | PASS | `E2_refresh_keepold.png`（旧码仍在，扫描光线可见） |
| 点卡片外关闭 | PASS | `E3_closed.png`，回到「我的」，日志无 `logout`/`exchange` |
| 关闭后不 logout | PASS | 日志核对 |
| 窄窗底部面板 | **NOT_TESTED** | 见第二节；自动化命中不稳，已停止盲点 |
| 下滑关闭面板 | NOT_TESTED | 依赖上一项 |
| 深色模式 | **NOT_TESTED** | 执行 `cmd uimode night yes` 后重新打开授权卡片仍是浅色容器，页面被 barrier 压暗而非切主题，未能取到可信的深色卡片证据 |
| 浅色模式 | PASS（弱） | `E1_sheet_portrait.png`、`R1_05_dark_card.png` 实际均为浅色容器；对比度合格，二维码白底清晰 |
| 减少动态效果 | NOT_TESTED | 代码就位（`disableAnimationsOf` → `value=1`），未做真机开关验证 |
| 窗口变化重算 | PARTIAL | 卡片在 1080 宽下重排为 367px 无溢出；形态不切换 |
| 二维码实际扫描 | 未做 | 按任务要求不进入扫码验收 |

## 七、交付

- 本轮**无代码改动**，仅新增本审查文档。
- APK 未重新构建；当前设备安装包即 `7232eed` 构建产物 17,016,675 B / `4CF881F17880B2AFB08BADBBFC109B3868E2BEC1382EA7087BC452EF815EBFB6`。
- Git：文档提交见 `git log`；工作区 clean。

---

# 八、SOURCE-02-E-R2 专项诊断（只读，无代码改动）

设备 SM-W9025｜代码基线 `7232eed`｜文档基线 `8d25b22`｜本轮结束 HEAD 见文末

## 8.1 深色模式：**确认是缺陷，不是「没截到」**

用像素实测取代肉眼判断（System.Drawing 采样，Y = 0.299R+0.587G+0.114B）：

| 采样区域 | `E1_sheet_portrait.png` | `R1_05_dark_card.png` |
| --- | --- | --- |
| 页面背景 (200,1300) 120×60 | Y = 19.3 | Y = 19.5 |
| 卡片容器 (900,870) 60×40 | Y = 232.8 | Y = 232.8 |
| 卡片容器 (1700,1080) 80×40 | Y = 231.8 | Y = 231.8 |

同一帧内：页面很暗（Y≈19），卡片很亮（Y≈232），两张截图数值一致 → 一直是「深色页面 + 浅色卡片」。

令牌实测（`flutter test` 临时用例跑 `resolveColorScheme`，跑完已删除，未提交）：

| Brightness | surface | surfaceContainerHigh | Y |
| --- | --- | --- | --- |
| dark | `ff121316` | `ff282a2d` | **41.7** |
| light | `fffaf9fd` | `ffe8e8ec` | **232.5** |

卡片实测 Y=232.8 ≈ light 令牌的 232.5，页面 Y≈19 ≈ dark 的 `#121316`。**结论：弹窗子树里 `Theme.of(context).colorScheme` 拿到的是 light scheme，而页面拿到的是 dark。** 不是 `surfaceContainerHigh` 令牌缺失，也不是 `resolveColorScheme` 出错（Flutter 3.47.8，`ColorScheme.fromSeed(brightness: dark)` 令牌齐全）。

主题上下文排查（逐项，均为代码事实）：

| 检查点 | 位置 | 结论 |
| --- | --- | --- |
| ThemeMode | `lib/providers/app_providers.dart:16` `this.themeMode = ThemeMode.system`；`app.dart:67 themeMode: appearance.themeMode` | 跟随系统，非写死 light |
| theme/darkTheme | `app.dart:68-77` 均传 `buildAppTheme(...)`，dark 用 `resolveColorScheme(brightness: dark)` | 两套都在 |
| buildAppTheme | `lib/ui/theme/app_theme.dart:35` | 只设 `useMaterial3/colorScheme/fontFamily/extensions`，无 `ThemeData.light`、无硬编码色 |
| withAppSurfaces | `lib/ui/surface.dart` | 用 `SurfaceLevel.*.colorOf(colorScheme)` 与 `colorScheme.*` 派生，无固定浅色 |
| 嵌套 Theme | 全仓 `Theme(` 命中点：`navigation_dock.dart:726`、`null_status.dart:231`、`scaffold.dart:2278`、`snap_sheet.dart:843`、`surface.dart:123`（`ElevatedSurfaceTheme` → `Theme.of(context).elevated`） | 都在具体组件内部，不在 MaterialApp 与 Navigator 之间 |
| 弹窗层 | `showQuarkTvLogin`：紧凑走 `showModalBottomSheet`（`useRootNavigator` 默认 false），展开走 `showGeneralDialog`（`useRootNavigator` **默认 true**） | 两条路径的主题来源不同，这是唯一结构性差异 |
| 主题切换后是否重建 | `app.dart:78 themeAnimationStyle: AnimationStyle.noAnimation`；`ThemeCrossFade` 只做截图淡入，不提供 Theme | 重建链路无阻塞 |

**根因（判定）**：卡片取到 light scheme，说明 `showGeneralDialog` 的页面子树没有继承到 `MaterialApp.darkTheme`。展开屏与窄窗用的是两套不同 API（general dialog / modal sheet），卡片亮、页面暗就是这条差异的直接表现。

**待确认的最后一环**：需要在 `_buildCard` 里打一次 `Theme.of(context).brightness` 才能把「未继承」钉死到具体层（是本轮唯一缺的运行时证据）。这需要一次带 `debugPrint` 的临时构建，属代码改动，等批准。

**最小修复方案（未实施，等批准）**

1. 文件：`lib/ui/pan/quark_tv_login_view.dart`，函数 `showQuarkTvLogin`。
2. 做法：在调用点先取 `final ThemeData theme = Theme.of(context);`，`pageBuilder` 外层包 `Theme(data: theme, child: ...)`；同时把 `showGeneralDialog` 显式设为 `useRootNavigator: false`，与 `showModalBottomSheet` 对齐。
3. 规模：约 4–6 行，不动 `QuarkTvLoginView` 内部布局、不动 OAuth。
4. 预期影响：卡片容器/图标底/文字全部跟随当前主题；浅色模式不受影响（light 时 `Theme.of` 本就是 light）。
5. 回归项：深色展开卡片、浅色展开卡片、窄窗面板（深/浅）、错误页「去扫码授权」入口、`pop(true)` 后 `ref.invalidate(playerProvider)` 重放。

## 8.2 窄窗自动化点击误入「记录」页：定位结论

事实链（不猜）：

1. 原生窗口（1856×2160）下，点 `(400,1091)` 命中「夸克网盘」行 → 授权界面打开，日志 `startAuth ok qr.len=4828`，本轮复现成功。
2. 执行 `wm size 1080x2160` 后，同样按截图量出的坐标 `(300,1048)`、`(250,975)` 点击，页面分别停在「我的」并最终切到「记录」。
3. 「记录」只在底部导航被点中时出现，而这两次点击的 y 都远高于导航栏所在区域。

**结论**：`wm size` 覆盖后，`adb shell input tap` 的坐标空间与截图坐标不再一一对应（覆盖尺寸下点击被映射到物理显示空间的另一处，于是命中了底部导航的「记录」）。这与页面布局或行坐标无关——布局本身在窄窗下正常重排（见 8.3 的截图依据：行间距、字号、内边距都按 dp 重算）。

**因此本轮按纪律停止盲点**，不再尝试用 `input tap` 验证窄窗面板。

## 8.3 窄窗人工验收（最短路径）

1. 合盖（或用 `adb shell wm size 1080x2160` 后**只用手指操作**，不要用 input tap）。
2. 底部导航 →「我的」。
3. 点击「夸克网盘」整行（未登录时整行即入口；行内右侧「重新授权」也可）。
4. 期望：面板从底部升起，圆角 28、顶部拖拽条、宽 `min(W,520)`、高 `≤H*0.92`，二维码在白色圆角框内完整不裁切。
5. 期望：下拉可关闭；点面板外可关闭；关闭后回到「我的」，状态仍为「未登录」，日志无 `logout`/`exchange`。

不得扫码、不得清除凭据、不得触发 logout。

## 8.4 R2 验收矩阵（增量）

| 项目 | 结果 |
| --- | --- |
| 深色模式卡片取色 | **FAIL**（页面 dark / 卡片 light，像素实测） |
| 根因定位 | PARTIAL（已排除 ThemeMode/令牌/硬编码；剩「dialog 未继承」待一次 instrumentation 确认） |
| 窄窗面板 | NOT_TESTED（坐标空间问题已定位，转人工） |
| 窄窗误入「记录」原因 | PASS（`wm size` 后 input 坐标空间不一致） |
| 代码改动 | 无 |

工作区 clean；本轮仅更新本文档。

---

# 九、SOURCE-02-E-R3 诊断构建结果：**预期不符，已按纪律停止实施**

实施前：HEAD `6359011`、分支 `main`、工作区 clean；`showQuarkTvLogin` / `showGeneralDialog` / `showModalBottomSheet` / `_buildCard` 均按批准范围检查完毕；未触碰任何凭据。

## 9.1 临时诊断代码（已移除，未提交）

- `_buildCard` 开头：`debugPrint('QUARK card ctx brightness=… surface=… sch=…')`
- `showQuarkTvLogin` 入口：`debugPrint('QUARK auth entry brightness=… platform=… surface=…')`

两次诊断构建（`--split-per-abi`，`adb install -r` 成功）后，诊断代码已从工作区移除，`git status` 为空。

## 9.2 实际日志

**系统浅色（`cmd uimode night no`）**

```
QUARK auth entry brightness=Brightness.light surface=fffef7ff
QUARK card ctx   brightness=Brightness.light surface=fffef7ff sch=ffece6f0
startAuth ok qr.len=4824 qt.len=32
```

**系统深色（`cmd uimode night yes`，force-stop 后重启）**

```
QUARK auth entry brightness=Brightness.light platform=Brightness.dark surface=fffef7ff
QUARK card ctx   brightness=Brightness.light surface=fffef7ff sch=ffece6f0
```

## 9.3 结论：不是弹窗没继承，是入口本身就没拿到深色主题

关键对比：

| 事实 | 数值 |
| --- | --- |
| 平台亮度 | `Brightness.dark` |
| 调用入口 `Theme.of(context).brightness` | `Brightness.light` |
| 弹窗内 `Theme.of(context).brightness` | `Brightness.light` |
| 入口 `surface` / 卡片 `surface` | `fffef7ff`（**两者完全相同**） |
| 卡片 `surfaceContainerHigh` | `ffece6f0`（light 令牌） |

入口与弹窗的 Theme **逐值相等**，说明 `showGeneralDialog` 的子树继承是正常的，不存在「dialog 丢 Theme」。真正的问题是：**系统切到深色后，应用 MaterialApp 仍在用 light theme**。

同一时刻的渲染却是深色，像素采样对照（同一点位，两次截图）：

| 采样点 | night=yes | night=no |
| --- | --- | --- |
| (200,1300) | Y = 20 | Y = 246 |
| (1700,300) | Y = 56 | Y = 217 |
| (150,400) | Y = 99 | Y = 162 |

即：**画面跟着系统变暗了，但 Flutter 的 Theme 仍是 light**。这说明深色观感来自另一层（候选：`ThemeCrossFade` 的旧主题快照叠加、`SurfaceLevel` 自己的取色、或 Android 侧对窗口的强制深色），而不是 `ThemeData`。授权卡片「不变色」只是这个全局现象的一个表现——它忠实地跟随了（错误的）light theme。

## 9.4 未实施批准的修复，原因

批准方案的前提是「弹窗子树拿到的 Theme 与调用入口不一致」。实测两者**完全一致**，所以：
- 在 `pageBuilder` 外层包 `Theme(data: entryTheme)`：零效果（entry 本身是 light）。
- 改 `useRootNavigator: false`：不影响取色（当前已证明 dialog 继承正常）。

按本轮要求「如果诊断结果与预期不符，停止实施，先报告实际原因」，**本轮未做任何生产代码修改**。

## 9.5 下一步建议（等批准，一条探针即可钉死）

1. 在 `ThemeCrossFade` 里临时打印 `_snapshot != null`，以及 `Theme.of(context).brightness`：判断是不是旧主题快照压在上面导致「看着是深色、主题是浅色」。
2. 同时在 `AppShell` 根部打印 `Theme.of(context).brightness` 与 `MediaQuery.platformBrightnessOf`：确认 MaterialApp 是否真的没有响应 `platformBrightness`。
3. 若确认是 `themeMode` 解析问题，最小修法是 `app.dart` 里让 `themeMode` 在 `system` 时直接映射到 `platformBrightness`（1 处判断）；若确认是 `ThemeCrossFade` 快照，最小修法是快照不参与常驻绘制（仅过渡期显示）。

这两条都属全局主题域，超出本轮「仅修授权弹窗」的批准范围，因此不动。

## 9.6 R3 验收矩阵

| 项目 | 结果 |
| --- | --- |
| 诊断构建（浅色） | PASS（entry=card=light） |
| 诊断构建（深色） | PASS（platform=dark，entry=card=light） |
| 「弹窗继承异常」假设 | **否证** |
| 主题未跟随系统 | 已证实（Flutter 层） |
| 批准的修复方案 | 未实施（前提不成立） |
| 生产代码改动 | 无 |
| 工作区 | clean |

APK 未重新构建（工作区无代码改动）；设备上当前安装的是诊断构建，功能与 `7232eed` 一致，仅多两行日志。

停止，等待审核。
