# QR Provider UI 接线：最小改造方案（D-REPAIR-1 / P2）

> 状态：**方案（未落地）**。改动会碰到保护文件 `lib/ui/pan/pan_qr_login_*` 的调用方，
> 按任务书要求先交方案与受影响文件清单，**停下等人工审阅**再动。

## 1. 现状核查（事实，带行号）

| 事实 | 证据 |
|---|---|
| `PanQrProvider` / `PanQrRegistry` 在生产代码里**零调用**，只有测试引用 | `git grep -n "PanQrProvider\|PanQrRegistry" -- lib` → 仅 `lib/data/pan_qr_provider.dart` 自身 |
| 夸克扫码的真实入口是整页 `PanQrLoginShell` | `lib/ui/pan/quark_tv_login_view.dart:203` `PanQrLoginShell(` |
| 阿里扫码复用同一个 Drawer 外壳 | `lib/ui/pan/aliyun_qr_login_view.dart:18` `showPanQrLoginDrawer(content: AliyunQrLoginDrawer(...))` |
| 阿里页里没有截图/裁切：WebView 是 1×1 不可见授权引擎，用只读 JS 取官方二维码节点后**原生绘制** | `docs/evidence/source_p7_phase_d_verify/qr_ui_paths.txt` |
| `PanQrLoginShell` 本身是**通用外壳**（`title/status/error/qr/qrChild/onRefresh/onClose/finished/busy`），能承载任意 Provider | `lib/ui/pan/pan_qr_login_shell.dart:15-50` |

结论：**接口能承载**，不需要改 `PanQrLoginShell` 的签名。缺的只是「谁去驱动它」——
现在两个调用方各自维护状态机（夸克自己的轮询、阿里自己的 WebView 回调）。

## 2. 已完成的语义修正（本次已提交）

`PanQrCapability` 之前把**实现手段**当**产品能力**：`webView` 既表示「网页登录」，
又被阿里复用成「我们的能力是 webView」。实际阿里也是**扫码授权**，只是码来自官方页。
现在拆成两维：

```dart
enum PanQrCapability { nativeQr, webAssistedQr, webLoginOnly, unsupported }
enum PanQrEngine { native, webView, none }
```

- 夸克：`capability = nativeQr`、`engine = native`
- 阿里：`capability = webAssistedQr`、`engine = webView`
- 注册表 `usable` 同时排除 `unsupported` 与 `webLoginOnly`

## 3. 最小改造方案（待批准后执行）

### 3.1 新增文件（不碰保护文件）

`lib/ui/pan/pan_qr_provider_view.dart`：

```dart
class PanQrProviderView extends StatefulWidget {
  const PanQrProviderView({
    required this.provider,
    required this.qrBuilder,   // (challenge) => Widget，由调用方给二维码画法
    this.onAuthorized,
    this.onClose,
  });
}
```

职责（只做四件事）：

1. `provider.request()` 取 `PanQrChallenge`；
2. 每 2 s `provider.poll(challenge)`，状态映射到 `PanQrLoginShell.status`；
3. `authorized` → `onAuthorized(credential)`；`expired` → 提供「刷新二维码」；
4. `dispose` / `onClose` → `provider.cancel(challenge)`，取消后**不再发起任何请求**。

`qrBuilder` 由调用方注入的原因：夸克的码来自 `QuarkScanSession.qrData`（自有协议，
现有 `quark_tv_login_view.dart` 里有画法），阿里的码来自 WebView 视口。
**不复制那两处实现**，也不在 Provider 层伪造二维码。

### 3.2 需要改动的保护文件（逐处，均为最小替换）

| 文件 | 改动 | 影响面 |
|---|---|---|
| `lib/ui/pan/quark_tv_login_view.dart:203` | `PanQrLoginShell(...)` 的外层状态机换成 `PanQrProviderView(provider: QuarkQrProvider(), qrBuilder: 现有画法)` | 保留同一外壳、同一视觉；夸克轮询逻辑下沉到 Provider（行为等价，已有 4 个单测覆盖状态映射） |
| `lib/ui/pan/aliyun_qr_login_view.dart:18` | `AliyunQrLoginDrawer` 内部改为 `PanQrProviderView(provider: AliyunQrProvider(), qrBuilder: 现有 WebView 视口)` | WebView 仍是 1×1 引擎，只是把「谁轮询」交给 Provider |

风险与回滚：两处都是**入口内部**替换，`showPanQrLoginDrawer` / `PanQrLoginShell` 签名不变，
回滚只需还原这两个文件。

### 3.3 验收口径（批准后）

- 夸克：扫码 → `scanned` → `authorized` → 凭据落 `SecureKeyValueStore` → 原请求继续；
- 取消：`cancel` 后 `pollCount == 0`（单测已有），真机日志无后续请求；
- 过期：`expired` 后点「刷新二维码」重新取码，状态从 `pending` 重新开始；
- 阿里：仍用官方页二维码，**不出现任何截图/裁切**；`capability` 显示「官方页辅助扫码」。

## 4. 本轮为什么停在这里

- 任务书写明：「如果现有扫码 Drawer 接口无法承载 Provider，先提交最小接口改造方案和受影响文件，
  停止等待审阅」。接口**能**承载，但落地点在**保护文件内部**（两个现有登录页的状态机），
  属于「必须触碰保护文件」的情形 → 先出方案、先审。
- 已经可以先做的两件事都做完了：能力语义修正（`webAssistedQr` + `engine`）与状态机单元测试。
