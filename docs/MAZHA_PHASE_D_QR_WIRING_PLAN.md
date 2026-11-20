# MAZHA 阶段 D · 二维码 Provider 生产接线方案（保护文件变更清单）

- 目的：把已经存在的 `PanQrProvider` / `NativeQuarkQrBackend` 真正接进生产链路，让**扫码 → 授权 → 凭据保存 → 原请求恢复**是一条闭环，而不是两套并行实现。
- 纪律：**先提交本方案，再改代码**；只动必要文件，容器与视觉不动；不替换协议、不伪造轮询、不截图裁切。
- 基线：`HEAD=2435930`（阶段 D 上一批末态），APK 2062，工作区 clean。

---

## 1. 只读审计：现在的真实调用链

### 1.1 夸克（原生 TV 扫码）

```
mine_view.dart:185 说明「只打开现有 QuarkTvLoginView」
  └─ quark_drive_view.dart:50   Navigator.push(MaterialPageRoute(builder: (_) => const QuarkTvLoginView(embedded: true)))
       └─ quark_tv_login_view.dart:203  PanQrLoginShell(...)            ← 容器（复用）
            └─ quark_tv_login_view.dart:222/242  PanQrDrawerSheet / PanQrDrawerCard（同一文件内的两种摆法）
                 └─ _QuarkTvLoginViewState（:34）**自己直连 MethodChannel**
                      :35  static const MethodChannel _ch = MethodChannel('m3catvod/quark')
                      :74  _ch.invokeMapMethod('startAuth')
                      :109 _ch.invokeMapMethod('poll', {queryToken})
                      :145 _ch.invokeMapMethod('exchange', {code})
```

- 原生侧：`android/app/src/main/kotlin/com/m3catvod/QuarkTvAuth.kt`（`CHANNEL = "m3catvod/quark"`），`startAuth` / `poll` / `exchange` 的返回结构已在本轮之前实测过。
- 结论：**Provider 完全没有参与**。`QuarkQrProvider` + `NativeQuarkQrBackend`（16 条单测）是并行实现，`git grep` 在生产代码里零引用。

### 1.2 阿里云盘

```
pan_accounts_view.dart:77 / aliyun_view.dart:115  showAliyunQrLoginDrawer(context)
  └─ aliyun_qr_login_view.dart:18  showPanQrLoginDrawer(content: AliyunQrLoginDrawer())
       └─ AliyunQrLoginDrawer（:35）**自己驱动 1×1 隐藏 WebView**
            :85-99   WebViewController + onPageFinished
            :93-96   onPageFinished → _inspect(url) + _extract(attempt)
            :47-69   _extractJs：只读 JS 取官方二维码节点（img.src / canvas.toDataURL）
            :43      MethodChannel('m3catvod/cookies') 读登录态
```

- 结论：阿里是**页面事件驱动 + Cookie 判定**，没有远程 poll（也不该有）。Provider 侧的 `AliyunQrProvider`（`capability = webAssistedQr`、`engine = webView`，`poll` 只读本地凭据）同样零引用。

### 1.3 容器一致性

| 入口 | 容器 | 是否用 Provider |
|---|---|---|
| 夸克（`QuarkTvLoginView` 全屏 + `surface: sheet/card` 三形态） | `PanQrLoginShell` + `PanQrDrawerSheet/Card` | ❌ 直连通道 |
| 阿里（`showAliyunQrLoginDrawer`） | `showPanQrLoginDrawer` → `PanQrDrawerSheet` → `PanQrLoginShell` | ❌ 自带状态机 |

即：**容器已经统一，状态机没有统一**。本轮只统一状态机。

---

## 2. 接线设计（不动协议、不动视觉）

### 2.1 新增 wiring 层（唯一注入点）

新增 `lib/data/pan_qr_wiring.dart`：

```dart
final Provider<PanQrProvider> quarkQrProviderProvider = Provider<PanQrProvider>((ref) {
  return QuarkQrProvider(
    backend: NativeQuarkQrBackend(),          // 继续走 m3catvod/quark 的 startAuth/poll/exchange
    saveCredential: ...,                       // 复用既有 QuarkCredential.save
    readCredential: ...,                       // 复用既有 QuarkCredential.load
    clearCredential: ...,                      // 复用既有 QuarkCredential.clear
  );
});

final Provider<PanQrProvider> aliyunQrProviderProvider = Provider<PanQrProvider>((ref) {
  return AliyunQrProvider(
    saveCredential: ..., readCredential: ..., clearCredential: ...,  // 走既有 AliyunTokenStore
  );
});
```

- 只有这一处 new Provider；测试可整体 override，生产可整体替换。
- 不引入 Riverpod 代码生成、不新增大依赖。

### 2.2 夸克视图改为「UI 壳 + Provider 状态机」

`lib/ui/pan/quark_tv_login_view.dart`：

| 位置 | 改法 | 必要性 |
|---|---|---|
| `:35 static const MethodChannel _ch` | 删除 | 视图不再直连通道，通道只在 backend 里出现一次 |
| `:62-102 _start()` | 改为 `provider.request()` → `PanQrChallenge`；`payload` 走 `NativeQuarkQrBackend` 暴露的二维码字节（base64/dataURL 两种都解） | 让 Provider 决定「怎么取码」 |
| `:104-134 _tick()` | 改为 `provider.poll(challenge)` → `PanQrUpdate.state` 映射到既有文案（pending/scanned/expired/failed/cancelled） | 让 Provider 决定「状态含义」与取消语义 |
| `:136-173 _exchange()` | 删除（**exchange 已在 `QuarkQrProvider.poll` 的 confirmed 分支里完成**，含 saveCredential） | 避免两处换票，避免重复落库 |
| `:175-179 _cancel()` | 补 `provider.cancel(challenge)` 再 pop | 取消后 Provider 侧立刻停止（`_cancelled`），不会再有网络 |
| `:181-186 _refresh()` | 不变（仍保留旧码直到新码到位） | 视觉行为不变 |
| `:203-260 build` | 不变 | 视觉零改动 |

保真项：`_poll` 2 s 节奏、`_ttl` 150 s 只提示不换码、成功后 420 ms `pop(true)`、`_finished` 防重 —— **全部保留在视图层**。

### 2.3 阿里视图改为「WebView 仍是授权引擎 + Provider 判定状态」

`lib/ui/pan/aliyun_qr_login_view.dart`：

| 位置 | 改法 |
|---|---|
| `:85-99` WebView 初始化 / `onPageFinished` | 保留（这是真实页面事件源） |
| `:47-69 _extractJs` | 保留（只读取官方二维码节点，不截图不裁切） |
| 新增 | 进入抽屉时 `await provider.request()` 拿 `webLoginUri`；`onPageFinished` 用 `provider.poll(challenge)` 读凭据判定 `authorized`；关闭抽屉 `provider.cancel(challenge)` |
| 不新增 | **不加任何 2 秒远程轮询**（`AliyunQrProvider.poll` 只读本地凭据，`capability` 仍 `webAssistedQr`） |

### 2.4 原请求恢复

- 夸克：既有 `QuarkAuthRequired` → 播放页「去扫码授权」→ 授权成功后重取地址；本轮把「成功」判定从视图的 `pop(true)` 改为 `PanQrUpdate.state == authorized`（同一个 pop(true) 结果），**调用方无需改动**。
- 阿里：`aliyun_view.dart:115 await showAliyunQrLoginDrawer(context)` 返回值语义不变（true = 已登录），恢复逻辑已在调用方。

---

## 3. 保护文件变更清单

| 文件 | 变更 | 行数估计 | 必要性 | 可独立回滚 |
|---|---|---|---|---|
| `lib/ui/pan/quark_tv_login_view.dart` | 删 `_ch`、`_start/_tick` 改 Provider、删 `_exchange`、`_cancel` 补 cancel | ≈ -45 / +55 | 唯一办法：让原生扫码走 Provider | 是（单文件 revert，容器与其余 UI 不受影响） |
| `lib/ui/pan/aliyun_qr_login_view.dart` | 注入 Provider、`poll` 判定授权、`cancel` | ≈ +30 | 让阿里与夸克同一状态机语义 | 是 |
| `lib/data/pan_qr_wiring.dart` | 新增 | ≈ +60 | 唯一注入点 | 是（新文件） |
| `lib/data/native_quark_qr_backend.dart` | 暴露二维码字节读取（若视图需要） | ≈ +10 | 现状 `qrPng(token)` 已有，仅确认公开 | 是 |
| `lib/ui/pan/pan_qr_login_shell.dart` / `pan_qr_login_drawer.dart` | **不改** | 0 | 容器已可用 | — |

**不改**：`android/**`（原生登录实现）、`lib/ui/player/**`、`lib/theme/**`、`lib/widgets/**`、`lib/l10n/app_strings.dart`。

---

## 4. 测试计划

| 层 | 用例 |
|---|---|
| Provider（已有） | `watch_migration_and_qr_test.dart` 17 条（含夸克四态、取消不复活、阿里不伪造二维码） |
| Backend（已有） | `native_quark_qr_backend_test.dart` 16 条（含 release 后零网络、超时、PNG/JPEG） |
| **接线（新增）** | `test/qr_wiring_test.dart`：①`quarkQrProviderProvider` 返回 `capability=nativeQr / engine=native`；②注入 `FakePanQrProvider` 后 pump `QuarkTvLoginView`，断言二维码字节被画出来、`confirmed` 后 `Navigator.pop(true)`（不再走通道）；③取消后 `cancel()` 被调用一次且随后零 poll；④阿里入口 `engine=webView` 且不触发远程轮询（poll 计数=0 直到有凭据） |
| 真机 | 锁屏则不做；解锁后：打开夸克扫码 → 看到真码 →（不要求真的扫码）→ 取消不报错 → 阿里抽屉能取到官方二维码 |

---

## 5. 风险与回滚

| 风险 | 处理 |
|---|---|
| Provider 的 `poll` 内含 exchange，视图若仍调 `_exchange` 会双换票 | 直接删视图的 `_exchange`（本方案已列） |
| `NativeQuarkQrBackend.qrPng` 需要 token 才返回字节，视图刷新时可能取旧码 | `_start(keepOldQr: true)` 期间不覆盖旧码；新码到位才替换（与现状一致） |
| Widget 测试里 `Haptics`/`WebViewController` 不可用 | 夸克视图测试用 Provider override，不建 WebView；阿里只测 Provider 语义（不 pump WebView） |
| 回滚 | 三个提交互相独立：wiring 层、夸克接线、阿里接线；任一 revert 不影响另两个 |

---

## 6. 明确不做

- 不把夸克换成网页扫码协议（`QuarkPan` 的 `uop.quark.cn` 链路只作为 `QuarkPanQrBackend` 的备用实现保留，不接生产）。
- 不给阿里加远程轮询，不假装有原生二维码接口。
- 不截图/裁切官方页面冒充二维码。
- 不新增“第五大系统”，不动播放器与代理。
