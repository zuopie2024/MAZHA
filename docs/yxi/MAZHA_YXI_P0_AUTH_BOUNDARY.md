# MAZHA · YXI-P0-D 授权边界

> 基线 `ec9591c`。本文只定义边界，不改协议实现。

## 一、三条链路，一套展示层

| 链路 | 谁发起 | 授权凭据 | 存哪 | 能否复用给插件 |
| --- | --- | --- | --- | --- |
| MAZHA 原生网盘账号 | 用户在「网盘账号」抽屉里扫码 | 原生 SDK/接口返回的 cookie 或 token | **Android Keystore（原生侧）**；Dart 侧只拿到「有没有凭据」的布尔值（`pan_qr_wiring.dart:16-49` 注释） | 不能直接复用：Dart 拿不到明文 |
| 插件专属网盘授权 | 站源插件自己（`Spider.getActivity()` 场景） | 插件自定义（很多是它自己的 cookie / ticket） | 插件自己的存储域 | 与原生账号互不相通 |
| 插件配置中心二维码 | 订阅/配置中心页面 | 站点签发的 token | 站点侧 | 与网盘无关 |

**结论**：`showPanLoginCenter()` 统一的是「一个抽屉 + 一个选择器 + 一套状态提示」，**不是**授权协议。

## 二、允许与禁止

允许：
- 把夸克、阿里的登录体放进同一个抽屉（`lib/ui/pan/pan_login_center.dart`）；
- 用 `PanQrRegistry.usable` 决定「哪些盘出现在选择器里」；
- 各盘保留自己的二维码生成、轮询、终态映射与错误文案。

禁止：
- 把插件专属二维码改造成 MAZHA 原生账号二维码；
- 用统一入口吞掉插件要求的回调参数、redirect、scope 或 ticket；
- 把「MAZHA 已登录」当成「插件已授权」，或反之；
- 在没有协议实现时给出可用状态的假入口（`PanQrEngine.none` 必须不显示）。

## 三、状态归属

`PanQrState`（`lib/data/pan_qr_provider.dart:38`）描述的是**单个 provider 自己的**登录状态；
展示层只消费它，不合并、不缓存、不跨 provider 复用。跨盘统计（例如「已登录 2 个」）
必须逐盘查询 `hasCredential()`，不得用本地布尔缓存代替。

## 四、已知缺口

- 百度 / UC / 115 只有识别没有协议，天翼 / 123 / 光雅全仓 0 命中 → 覆盖 **2/8**；
- `CloudDriveStore`（`lib/catvod/cloud_drive.dart:103-134`）只有写入定义、零读取点，
  原生凭据并未进入插件播放链路（详见 `MAZHA_YXI_P0_CLOUD_CREDENTIALS.md`）。
