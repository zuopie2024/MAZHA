# P2 S12-0 · Fold6 真机基线报告（只读采集）

> 本阶段**未修改任何代码**：仅通过 ADB 采集设备、安装包与运行期事实。
> 采集时间：2026-11-04 13:14–13:17（设备本地时间）；采集时 HEAD = `6498ede`（S11 docs pin）。

## 0. 执行摘要（先看这一条）

**当前 ADB 上只有一台设备，且就是 S11 用过的那台**，不存在"换机"：

| 判据 | S11 记录 | 本次采集 | 是否一致 |
|---|---|---|---|
| 序列号 | `RFCX61NMQQM` | `RFCX61NMQQM` | ✅ 同一台 |
| 型号 | SM-W9025 / q6q | SM-W9025 / q6q | ✅ |
| 指纹 | samsung/q6qzcx/q6q:15/AP3A.250522.025.A2 | 同 | ✅ |
| 已装 APK | 16,894,475 B / `E7BECADB…2B70C` | 16,894,475 B / `E7BECADB…2B70C` | ✅ 逐字节相同 |
| 安装时间 | 2026-11-04 13:05:38（我装的） | lastUpdateTime=2026-11-04 13:05:38 | ✅ |
| 系统 uptime | — | 966,660 s ≈ **11.2 天**（期间未重启） | 说明机器一直在线 |

**关于命名**：SM-W9025 就是三星「心系天下 W25」，即 **Galaxy Z Fold6 中国版**（baseband `F956B…` 亦为 Fold6 平台）。
所以"Fold6（W25）"这个称呼对这台机器是准确的 —— 但它**不是新设备**，而是 S11 那台。
👉 若你预期接入的是一台**另一台 Fold6**，请确认 ADB 是否连错、或新机是否未授权（`adb devices` 只有 `RFCX61NMQQM device`）。
👉 因为身份可确认，按 S12-0 要求继续采集；但**S11 与本轮的设备证据同源**，不存在"旧设备结论作废"的问题。

## 1. `adb devices -l`

```
List of devices attached
RFCX61NMQQM            device product:q6qzcx model:SM_W9025 device:q6q transport_id:1
```

`adb get-state` = `device`；`adb get-serialno` = `RFCX61NMQQM`。

## 2. 设备属性（getprop 原始值）

| 属性 | 值 |
|---|---|
| `ro.product.model` | `SM-W9025` |
| `ro.product.device` | `q6q` |
| `ro.product.brand` | `samsung` |
| `ro.build.version.release` | `15` |
| `ro.build.version.sdk` | `35` |
| `ro.product.cpu.abi` | `arm64-v8a` |
| `ro.product.cpu.abilist` | **`arm64-v8a`（仅此一项）** |
| `ro.build.fingerprint` | `samsung/q6qzcx/q6q:15/AP3A.250522.025.A2/F9560ZCU2BYDB:user/release-keys` |
| `ro.build.display.id` | `AP3A.250525.025.A2.F9560ZCU2BYDB` ← **日期段与 fingerprint 不一致** |
| `ro.build.type` / `ro.build.tags` | `user` / `release-keys` |
| `ro.boot.verifiedbootstate` | `green` |
| `ro.csc.sales_code` | `CHC`（中国） |
| `gsm.version.baseband` | `F956BXXU2BYD9,F956BXXU2BYD9` |
| 屏幕 | 1856×2160 / density 420 |

## 3. 安装包状态

```
codePath=/data/app/~~3XFTydtnwBhvuTbm4dhUiw==/com.m3catvod-f6hQx9OH-Mq6CtDjbktvQA==
primaryCpuAbi=arm64-v8a
versionCode=2001   versionName=0.1.0   minSdk=24 targetSdk=37
lastUpdateTime=2026-11-04 13:05:38
flags=[ HAS_CODE ALLOW_CLEAR_USER_DATA ALLOW_BACKUP ]
```

APK 实物（`adb pull base.apk`）：

```
length  = 16,894,475 B
sha256  = E7BECADBFBE9109767230B88791CDAD0DF2F428A6293F23D4BE296E31271B70C
签名     = V2 Signer, CN=Android Debug
          SHA-256 e17ee96b5aab784139cdc34d15d5a4548aad83bcf595fd6eb896d4e6bdd063ae
          SHA-1   0908a8d57bd044b2e357cc3c967799a68cb134c3
```

= S11 的**生产包**（无 selftest define）。

其他相关包：
```
com.fongmi.android.tv          已装（FongMi 官方 App）
com.fongmi.runtime.quickjs     已装，versionCode=112 / versionName=1.1.2（2026-11-04 12:51:38）
```
manifest 已声明 6 个运行时包可见性：
`com.fongmi.runtime.{bdj,python,nodejs,quickjs,thunder,mpv}`。

## 4. 启动与崩溃日志

- 崩溃（`logcat -b crash`）：**本次会话空**。
- ANR 目录：仅 `anr_2026-10-31-13-48-38-104`（3 天前，非本轮）。
- `/data/tombstones`：系统级累计 64 个，**未确认**归属 `com.m3catvod`（无 root，不能逐条归属）。
- 运行期已知告警（与 S5 一致，非新增）：
  ```
  guard so load fail: libftyguard_v8.so :: UnsatisfiedLinkError JNI_ERR returned from JNI_OnLoad
  guard so load fail: libftyguard_v7.so :: dlopen failed: ... is 32-bit instead of 64-bit
  ```
  说明：M3 自带的加固 .so 在这台机器上仍不可用（v8 JNI_OnLoad 失败、v7 是 32 位而本机仅 arm64），
  站点仍靠 `gao.jar` / `fallback.jar` + 别名映射工作（见 §5）。
- 非致命但要注意：`ClassLoaderContext classpath element mismatch`（覆盖安装后旧 dex 路径缓存告警）、
  `Shell does not have permission to access user 150`（Knox/多用户 user 150 存在，shell 无权访问）。

## 5. 48 站加载与五入口（生产包，off 模式）

```
M3CatVod: config loaded, sites=48
M3CatVod: fallback spider jar ready (685819 bytes)
M3CatVod: gao jar ready: 266777 bytes
M3CatVod: home[玩偶] 55285B  class: [{"type_id":"1","type_name":"玩偶电影"},…] classLen=8
flutter : HOME[玩偶] rawLen=55285 keys=[class, list, parse, jx]
```

| 入口 | 结果 | 证据 |
|---|---|---|
| 首页（玩偶） | **PASS** | `home[玩偶] 55285B`，8 个分类，三横带海报正常（`S12_0_home.png`） |
| 分类 | **PASS（后台探针）** | 启动期 `probe <站点> ids=…` 持续输出，说明类目/首页接口在跑 |
| 详情 | **PASS** | 点「杀或救」→ 名称/年份/地区/导演/主演/简介/立即观看齐全（`S12_0_detail.png`） |
| 播放 | **PARTIAL** | 进入播放器、`ExoPlayerImpl Init [AndroidXMedia3/1.9.2]`、URL 514 B，但 15s 内只有 `PLAYER wait t=3s…15s`，无音视频输出（黑屏 + 转圈，`S12_0_play.png`） |
| 站点切换 | **NOT TESTED** | 本轮只做基线，未切站 |

播放相关日志原文：
```
flutter : PANPLAY save … ok=true（夸克分享转存）
flutter : PLAYER flag=own url.len=514 jx= parse=0
flutter : ROUTECTX stage=PLAY site=玩偶 track=UNKNOWN fp= flag=own resolver=QUARK
ExoPlayerImpl: Init 7c1ff44 [AndroidXMedia3/1.9.2] [q6q, SM-W9025, samsung, 35]
flutter : PLAYER wait t=3s … t=15s
```
> `track=UNKNOWN / fp=` 是**预期**：`M3_KERNEL_ROUTES=off` 时路由表不加载，RouteContext 只能给出站点与 resolver。
> 按 S12-D 口径：**PLAY 拿到 URL ≠ 播放成功**，本轮记为 PARTIAL。

## 6. 特别检查（7 项）

| 检查项 | 结论 | 依据 |
|---|---|---|
| Fold6 实际 Android 版本 | **Android 15 / API 35** | `ro.build.version.release=15`、`sdk=35`、ExoPlayer 日志 `[q6q, SM-W9025, samsung, 35]` |
| W25 是否存在非标准 ROM 行为 | **存在需注意的迹象，但不影响本阶段** | ① `ro.build.display.id`(`…250525…F9560ZCU2BYDB`) 与 `ro.build.fingerprint`(`…250522…F9560ZCU2BYDB`) 日期段不一致；② `abilist` 只有 `arm64-v8a`（无 32 位）；③ 存在 Knox 多用户 `user 150`（shell 无权）；④ 设置里出现 `HoneySpace`/`PlayLastSongHelper` 等三星私有服务。未见 SELinux 关闭或 root 迹象（`verifiedbootstate=green`、`user` + `release-keys`） |
| arm64-v8a 是否正常 | **正常** | APK `primaryCpuAbi=arm64-v8a`；`lib/arm64` 下 .so 加载正常（`gao jar`/`fallback jar` 可用）；未出现 `Expected one packaged ARM ABI` |
| FongMi QuickJS Runtime 能否加载 | **NOT TESTED（生产路径不触发）** | 模块已装（112/1.1.2），manifest `queriesPackages` 已声明；但 48 站全是 Guard/JAR，生产包无 JS 站点，故本轮没有真实加载事件。S11 的 selftest 包曾在本机验证过 QuickJS 五出口，但那不是当前安装的这一枚 APK |
| DexClassLoader 是否正常 | **PASS** | `gao jar ready: 266777 bytes`、`fallback spider jar ready (685819 bytes)`，随后 48 站与首页正常 |
| runtime module 包可见性 | **声明正确，运行时未实测** | `pm dump` 显示 `queriesPackages=[…quickjs…]` 六项；能否 `getPackageInfo` 成功需在 S12-A 用 selftest 包验证 |
| 网络请求与证书验证 | **PASS** | 订阅 JSON、首页、详情均通过 HTTPS 正常返回（`home[玩偶] 55285B`）；无 SSL/证书异常日志 |

## 7. 判定矩阵（S12-0）

| 项 | 判定 |
|---|---|
| 设备身份 / ADB / 安装状态可确认 | **PASS**（但结论是：与 S11 同一台，非新机） |
| App 安装与启动 | **PASS** |
| 48 站加载 | **PASS**（48/48 解析，`sites=48`） |
| 首页 / 分类 / 详情 | **PASS** |
| 播放（真实音视频） | **PARTIAL**（进播放器 + ExoPlayer 初始化，无有效输出） |
| QuickJS Runtime 加载 | **NOT TESTED**（生产包无 JS 站点） |
| 崩溃 | **PASS**（本轮 crash buffer 空） |

## 8. 结论与待确认（停止点）

1. 设备层面**没有变化**：同一台 W25（=Fold6 中国版，SM-W9025），装着 S11 那枚生产包。
   **需要你确认**：是不是本来就有第二台 Fold6 没连上？还是本轮就用这台继续？
2. S12-0 自身没有阻塞项：ADB、设备身份、安装状态、启动、48 站、五入口（播放除外）均可复现。
3. 若按"同一台设备"继续，S12-A 可直接开工；若确有新设备，请先接上并授权，我会重跑本报告（约 10 分钟）。
4. 本阶段**未修改任何代码、未启用 on、未切换站点**；HEAD 仍是 `6498ede`，工作区 clean。

### 证据文件
`S12_0_home.png`、`S12_0_detail.png`、`S12_0_play.png`、`S12_0_installed.apk`（16,894,475 B）。
