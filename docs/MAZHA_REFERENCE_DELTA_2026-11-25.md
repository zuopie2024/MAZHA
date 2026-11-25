# MAZHA 对标差异 · 2026-11-25（REFERENCE DELTA）

> 任务 m77000 交付物 ④。**不重新研究对标项目**：本文件只把仓库内已有审计（阶段 0、P7、S11/S12、MarcoMovie 八份、映匣、138 矩阵）里的**真实版本 / 提交 / 源码路径 / 许可**抽出来，标注 2026-11-25 时点与 MAZHA 的差、以及本轮决定。
>
> **联网核实状态**：本机到 `api.github.com` 被解析为内网地址、无法取远端 Tag（`web_fetch` 返回 `non-public IP address`）。因此下面「版本」列一律标注来源：`仓内审计`（有本地快照/提交号）或 `未核实`。**不得**把未核实版本写成已发布。

## 0. 三家基线与许可（真实可追溯）

| 项目 | 版本 / 提交 | 证据来源 | 许可 | MAZHA 使用方式 |
|---|---|---|---|---|
| FongMi / TV（**已核实 Release**） | **5.8.7**，commit `8626650ebcbc0d028e16d859e826fcf439720f3a` | `docs/P2_S11_许可证与第三方依赖清单.md` §1（vendored 基线） | GPL-3.0（`LICENSE.md` 35,149 B） | 内核 `:kernel`、`:kernel-quickjs` 原样引入；`:kernel-vod` 为 app 层 VOD 语义 Kotlin 重写；分发 APK 须同时提供源码（GPL-3.0 §6） |
| FongMi / TV（**未核实**：分支/提交，非正式 Release） | 字符串 5.8.8，HEAD `097917c1c5eb6c94a14b2ede3f371a681dbb751f`（提交信息「Bump app version to 5.8.8」，2026-11-13） | `docs/MAZHA_FONGMI_COMPLETE_AUDIT.md:2`（素材 `C:\pt\p8\inv_fongmi.md`）；**本地无法访问 GitHub API 校验 Tag 与 Release 页** | GPL-3.0（同上游） | **不得**据此声称「MAZHA 已对齐 5.8.8」；RD 表中引用 5.8.8 的条目一律按「上游分支提交」理解 |
| MarcoMovie（**按平台分列，见 §0.1**） | Android TV **0.5.25/87**、Android Mobile **0.5.26/89**、Android Lite **0.5.7/57**（`android/edition-versions.json`）；Windows / iOS-iPadOS **未核实** | `docs/MAZHA_MARCOMOVIE_COMPLETE_AUDIT.md` §1 | **GPL-3.0-only**（`LICENSE` 34,674 B + `assets/MarcoMovie-GPL-3.0.txt`） | 只取**协议/结构/状态机**，不复制代码；原生解码包 `marco-native-decoders 1.5.1-armv7-v1 / arm64-v1` |
| tvbox-silicon（映匣） | HEAD `23b5eb5063b0ddff4dcdcf737fee26fac5d30835`（2026-11-18，`main`，544 stars）；本地稀疏快照 `C:\pt\p8\yx2`（`App/`、`Sources/`） | `docs/MAZHA_YINGXIA_COMPLETE_AUDIT.md:2` | GPL-3.0（无 classpath 例外） | **Apple 平台专属**（iOS/iPadOS/tvOS/macOS，Xcode + SwiftUI/AVPlayer/Keychain）：只取协议/产品结构/失败恢复策略，实现层对 MAZHA（Android/Flutter）平台不适用；**无任何 MAZHA 侧真机验证记录** |

**是否有更新版本**：`未核实`（网络受限）。本文件不声称 5.8.9 或任何更新 Tag 存在。

### 0.1 平台分列（R0-3 校准：不得跨平台替代）

| 项目 | Android Mobile | Android TV | Android Lite | Windows | iOS / iPadOS | 依据 |
|---|---|---|---|---|---|---|
| FongMi / TV | 5.8.7 已核实 Release（vendored 基线）；5.8.8 为**未核实分支提交** | 同仓库同 Tag（一套 app，按设备形态切换） | 无此发行端 | 无 | 无 | `docs/MAZHA_FONGMI_COMPLETE_AUDIT.md`、`docs/P2_S11_…清单.md` |
| MarcoMovie | **0.5.26 / versionCode 89** | **0.5.25 / versionCode 87** | **0.5.7 / versionCode 57** | **未核实**（本轮无本地快照与版本证据） | **未核实**（审计只覆盖 `MobileIosSettings.java` 等 Android 端内命名，不能证明存在 iOS 发行版） | `android/edition-versions.json`（`docs/MAZHA_MARCOMOVIE_COMPLETE_AUDIT.md` §1） |
| tvbox-silicon（映匣） | 无 Android 端 | 无 Android 端 | 无 | 无 | **iOS/iPadOS/tvOS/macOS**（Xcode 工程 + `Config/{iOS,macOS,tvOS}`）；运行时为 SwiftUI/AVPlayer/Keychain | `docs/MAZHA_YINGXIA_COMPLETE_AUDIT.md:11-16` |

**校准规则（本轮新增）**

1. 只能引用**该平台**的版本与源码路径；把 iOS/Windows 的实现或版本写进 Android 能力，一律视为未核实。
2. 「上游有版本号」≠「MAZHA 已验证」：MAZHA 侧能力状态仍以 `MAZHA_MASTER_CAPABILITY_LEDGER.md` 为准。
3. 本文件所有版本都必须带来源（仓内文件:行 / 提交号）与日期；缺一项即标 `未核实`。

**许可结论（不变）**

1. MAZHA 本体因 vendored FongMi 内核受 GPL-3.0 约束，分发必须随附源码。
2. MarcoMovie（GPL-3.0-only）与映匣（GPL-3.0）代码**不可复制**；只能按协议/思路独立实现。
3. 「改名 / 拆分文件 / 改写缩进」不构成规避许可义务。
4. 本仓库 `docs/P2_S11_许可证与第三方依赖清单.md` 已列 Android 直接依赖；其中标「待核」的条目仍未逐一比对发行页——本轮不宣称完成全面合规审查。

---

## 1. 2026-11-25 差异清单（只写对 MAZHA 有决策意义的项）

字段：来源 / 版本 / 能力 / 平台 / 源码路径 / MAZHA 模块 / 当前状态 / 决策 / 原因 / 许可。

### 1.1 播放内核与解码

| # | 来源 | 版本 | 能力 | 平台 | 源码路径 | MAZHA 模块 | 当前状态 | 决策 | 原因 | 许可 |
|---|---|---|---|---|---|---|---|---|---|---|
| RD-01 | FongMi | 5.8.8 | 定制 media3 + 自定义 RenderersFactory（可插帧/双字幕/蓝光） | Android | `app/player/exo/ExoUtil.java:85-133`、`app/player/PlayerManager.java:9-30` | 播放（`PlayerFacade`/`video_player`） | 尚未实现（2.5-2） | **拒绝** | 需 fork media3，维护成本不可控 | GPL-3.0（vendored 内核可用，但 UI 层不移植） |
| RD-02 | FongMi | 5.8.8 | 多内核（EXO / mpv / IJK）可切换 | Android | `app/player/engine/PlayerEngineFactory.java:42-60` | 播放 | 尚未实现（2.5-1） | **暂缓** | 需真实起播基线先成立（E1 BLOCKED） | GPL-3.0 |
| RD-03 | MarcoMovie | 0.5.26 | `marco-native-decoders`（ffmpeg/av1/vp9 原生包） | Android | `android/decoder-dependencies.json` | 播放 | 尚未实现（2.5-4） | **暂缓** | 引入原生二进制需 ABI/体积/许可复核 | LGPL-2.1-or-later; Apache-2.0; BSD-3-Clause |
| RD-04 | FongMi | 5.8.8 | 运行时插件化（同签名 APK + sha256 + ABI + DEX 头校验） | Android | `cv/utils/RuntimeModule.java:143-151` 区段 | 订阅运行时 | 尚未实现（2.9-5） | **暂缓** | 需先有站点生命周期与释放（AR-02） | GPL-3.0 |
| RD-05 | 三家 | — | HLS 代理 / 分块缓存 | Android/iOS | 见 138 矩阵 2.6-13、2.10-6 | 播放（本地代理） | 部分（代理存在，缓存/合成未做） | **改进（独立实现）** | 与真实 CDN 验收同批 | 各自 GPL |

### 1.2 片源 / 订阅

| # | 来源 | 能力 | 源码路径 | MAZHA 模块 | 当前状态 | 决策 | 原因 |
|---|---|---|---|---|---|---|---|
| RD-06 | 映匣 | 订阅刷新失败保留上次可用配置 | `Sources/TVCore/*`（快照 `C:\pt\p8\yx2`） | 订阅（`SubscriptionStore` + health） | 部分（`SOURCE_P2_06_*` health 体系；失败保留未验） | **改进** | 已有 health，需补「刷新失败回滚」真机验证 |
| RD-07 | 映匣 | 全站聚合搜索实时返回 + 参与/未参与区分 | 同上 | 订阅（`aggregate_search_coordinator.dart`） | 部分（统计口径混杂，D-005） | **改进** | 只补口径与未参与单列 |
| RD-08 | FongMi | TVBox JSON 多类型站源（CMS/CatVod/DRPY/JS/Python） | `app/src/main/java/com/fongmi/android/tv/…` | 订阅运行时 | 部分（2.9-1/2.9-2 部分实现，2.9-3 Python 未实现） | **改进** | 逐类型按真实站点验证 |
| RD-09 | MarcoMovie | WebResolver / 网页解析兜底 | `WebResolver` 相关类 | 订阅 / 播放 | 尚未实现 | **暂缓** | 需先有真实播放 |

### 1.3 网盘

| # | 来源 | 能力 | 源码路径 | MAZHA 模块 | 当前状态 | 决策 | 原因 |
|---|---|---|---|---|---|---|---|
| RD-10 | MarcoMovie | 夸克分享解析（share → stoken → 目录 → 转存 → 定位 → 直链） | 见 `MAZHA_MARCOMOVIE_COMPLETE_AUDIT.md` 网盘章 | 账号网盘（`_playQuark`） | 未实现（D-009） | **独立实现（REPLACE）** | 这是 MAZHA 播放闭环的真正缺口；按协议重写，不复制代码 |
| RD-11 | MarcoMovie | 撤回分享 vs 临时 503 区分 | 同上 | 账号网盘 | 未实现 | **独立实现** | 决定恢复策略（重取 vs 换源） |
| RD-12 | MarcoMovie | 百度 / UC provider | 同上 | 账号网盘 | 只识别（D-010） | **暂缓** | 缺官方授权方案，不得伪造 |
| RD-13 | 映匣 | Cloud Files 文件定位 / Play On | `Sources/TVCore/CloudDrive*` | 账号网盘 | 未实现 | **暂缓** | 平台不同，仅取定位算法 |

### 1.4 数据 / 同步

| # | 来源 | 能力 | MAZHA 模块 | 当前状态 | 决策 |
|---|---|---|---|---|---|
| RD-14 | MarcoMovie | WebDAV 增量同步 + 冲突策略 | 数据（`sync_engine.dart` / `webdav`） | 基础同步真机 PASS；双端冲突 BLOCKED（D-016） | **改进** |
| RD-15 | MarcoMovie | 键级同步（3s 去抖 + 账号 adopt） | 数据 | 部分（2.11-7） | **暂缓** |
| RD-16 | 映匣 | 键级去抖 + 本地优先 | 数据 | 部分 | **暂缓** |

### 1.5 UI / 平台

| # | 来源 | 能力 | 平台 | 决策 | 原因 |
|---|---|---|---|---|---|
| RD-17 | MarcoMovie | 折叠 / 分屏 / 自适应布局 | Android | **KEEP（自有实现）** | MAZHA 已有液态导航与折叠适配（`LIQUID_NAV_*`），不套用对标 UI |
| RD-18 | 映匣 | SwiftUI / Liquid Glass | Apple | **拒绝** | 平台不适用；MAZHA 保持 M3 Expressive |
| RD-19 | MarcoMovie | Windows MDK 专属能力 | Windows | **拒绝** | 平台不适用 |
| RD-20 | FongMi | 数字键直选台 / EPG / Catchup | Android | **暂缓** | 直播整体未起步（2.7-*） |

---

## 2. 与 138 矩阵的对照（不重算，只指向）

| 域 | 矩阵条目数 | 本轮差异新增 | 说明 |
|---|---|---|---|
| 2.5 播放器核心 | 18 | RD-01/02/03 | 内核与解码 |
| 2.6 播放周边 | 13 | RD-05 | 缓存/离线 |
| 2.9 站源运行时 | 12 | RD-04/08 | 插件化与多类型 |
| 2.10 网盘与账号 | 8 | RD-10/11/12/13 | 本轮最大缺口 |
| 2.11 数据 | 11 | RD-14/15/16 | 同步 |
| 2.7 直播 | 11 | RD-20 | 整体未起步 |

> 矩阵统计（17/31/3/6/63/1/5/12 = 138）**不变**；本文件只补「2026-11-25 视角的新增/变化项」。

---

## 3. 结论

1. **MAZHA 与三家最大的差距不在 UI，而在「网盘分享 → 媒体地址 → 首帧」这条链路**（RD-10/11/12）。三家都在这条链路上投入了自定义协议实现。
2. **播放内核差距（RD-01/02/03）不应在 E 阶段解决**：没有真实起播基线时，换内核无法验证收益。
3. **许可边界必须继续守住**：MarcoMovie 与映匣只能按协议独立实现；MAZHA 自身因 vendored 内核已是 GPL-3.0。
4. **不搬平台专属**：MDK、SwiftUI/AVPlayer、X5 内核等一律拒绝。
5. 版本核实：FongMi 5.8.8（仓内快照 `097917c…`）为最新**可核实**基线；更高版本 `未核实`，不作为依据。
