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

停止，等待审核。不进入 SOURCE-02-C。
