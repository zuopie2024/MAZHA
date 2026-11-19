# MAZHA × 三家参照：冲突审计与适配方式

> 本文回答一个问题：**哪些能统一、哪些必须适配、哪些只能吸收思路、哪些是技术冲突、哪些受许可证限制、哪些暂不纳入。**
> 依据：`MAZHA_EXISTING_CAPABILITY_GAP_MATRIX.md` 的代码事实 + 三份项目审计。本轮不改代码。

## 1. 许可证面（先划红线）

| 项目 | 许可证 | 能否复制代码 | 结论 |
|---|---|---|---|
| FongMi/TV | **GPL-3.0** | 否（无 classpath 例外） | 只可读思路、按协议重写 |
| 映匣 tvbox-silicon | **GPL-3.0** | 否 | 同上；且 Apple 平台，实现层不可用 |
| MarcoMovie | **GPL-3.0-only** | 否 | 同上；`ConfigLibrary`/`LocalProxy`/`SearchCoordinator` 等类名可引用为「设计参照」，代码不得搬 |

**可安全吸收的东西**：协议格式（TVBox JSON 字段、`urls`/`storeHouse`、CatVod `2423` AES-CBC 的算法描述）、行为语义（续播阈值、去抖时长、墓碑上限）、错误分类与状态机设计。**不可吸收**：任何 `.java`/`.swift` 源码片段、类结构照抄、注释搬运。

## 2. 八个冲突面

### 2.1 数据模型
| 冲突 | 表现 | 判定 | 适配方式 |
|---|---|---|---|
| `WatchRecord` 是否带源身份 | MAZHA 现为 `sourceKey|siteKey|vodId|flag|episodeUrl`；映匣用 `origin` 迁移；MarcoMovie 用 `identity(origin, raw)` | **可统一** | 在 `sourceKey` 之上补 `origin`（订阅地址），迁移时按 origin 重写，不推翻现有 key |
| 站源 key 冲突（多订阅同名站） | MAZHA 合并时按 `site.key` 先到者胜 | 需适配 | key 空间加 origin 前缀（不改写入格式，仅比较时投影） |
| 收藏模型缺失 | 三家都有 Favorite；MAZHA 无 | 需适配 | 新建独立模型，不复用 `WatchRecord`（避免记录表膨胀） |

### 2.2 播放器与媒体加载
| 冲突 | 判定 | 说明 |
|---|---|---|
| MAZHA 基于 `video_player`（内核无字幕/音轨/弹幕 API） | **技术冲突（硬）** | 三家均基于 Media3/AVPlayer 原生栈；MAZHA 要拿到字幕轨必须换/扩原生 Media3 通道，属播放器核心改造，**本轮不做** |
| 本地代理（Range/206） | 需适配 | MarcoMovie `LocalProxy.java:199/:226`、映匣 `DownloadTransfer.swift:5-467` 都是本机 loopback 代理；MAZHA 可加一层 Dart/Kotlin 代理，与现有播放器解耦，风险中等 |
| 播放地址刷新/线路择优 | 可统一 | 都收敛为「候选地址列表 + 失败分类 + 重试上限」，MAZHA 的 `playback_error_text` 已是雏形 |

### 2.3 订阅协议与插件运行时
| 冲突 | 判定 | 说明 |
|---|---|---|
| MAZHA 用 CatVod `fallback.jar` + `DexClassLoader` | 可统一（协议层） | 订阅解析可完全按映匣的四形态补齐（JSON/BOM/图片马/`2423`），与内核无关 |
| 映匣的 Android 影子层（223 java） | **技术冲突（不可移植）** | 它是为「在 Apple 上跑 Android 站源」而生；MAZHA 在真 Android 上不需要，但可借其清单判断「某 spider 为何依赖 WebView/CookieManager」 |
| Python/DRPY3/XBPQ 运行时 | 需适配（成本高） | FongMi 用 chaquo + QuickJS，MarcoMovie 用 skulpt/`js-host`；MAZHA 引入任何一种都要新增运行时依赖，**P2 级，暂不纳入本轮** |
| 单文件站源导入 | 可统一 | 纯 Dart 逻辑，风险低 |

### 2.4 账号与凭据
| 冲突 | 判定 | 说明 |
|---|---|---|
| MAZHA 已用 `flutter_secure_storage` + Keystore | **可统一（已是更优解）** | 映匣 Keychain、MarcoMovie `SecureStorage.java:26 AndroidKeyStore`，三者语义一致；MAZHA 不换 |
| 阿里云盘官方网页扫码只给 Cookie | **外部约束（BLOCKED）** | 三家同样绕不开；不得把 Cookie 当 Bearer，保持现状 |
| 统一 QR provider 抽象（6 家） | 需适配 | 借协议思路，按 MAZHA 抽屉组件重写；不得复制 `CloudDriveQRLogin.swift` |

### 2.5 同步协议
| 冲突 | 判定 | 说明 |
|---|---|---|
| MAZHA 无同步 | 待建 | 映匣 `CloudSync` 的「键级注册 + 3 s 去抖 + 账号 adopt」是可直接照抄的**设计**；MarcoMovie `CloudSync.java:46 "marco-movie-sync"`、`:49 MAX_TOMBSTONES = 300` 提供版本名与墓碑上限参考 |
| 同步载体 | 需适配 | 两家都是 WebDAV/自建；MAZHA 若做，先只做导出/导入文件（风险最低），再做 WebDAV |

### 2.6 平台生命周期
| 冲突 | 判定 | 说明 |
|---|---|---|
| 映匣 `SpiderSandbox`/`InProcessHost`/`ProcessHost` | 平台不适用 | Apple 需自建进程隔离；Android 内核已有 `DexClassLoader` + 调度器 |
| 前后台/折叠切换 | 需适配 | MAZHA 双屏折叠（SM_W9025）已有专门处理，不得被参照实现覆盖 |

### 2.7 UI 与状态
| 冲突 | 判定 | 说明 |
|---|---|---|
| 三家 UI 体系（Compose/Java View/SwiftUI） | **技术冲突（不可合并）** | 一律不采纳其视觉实现；MAZHA 继续 M3 Expressive，保留液态 Dock、沉浸播放器、扫码 Drawer、GlyphIcon、AppTextStyle |
| 交互信息架构（一级/二级/三级页面） | 可统一（吸收） | 页面层级与工具入口可参考，但布局与动效按 MAZHA 规范重做 |

### 2.8 依赖与运行时
| 冲突 | 判定 | 说明 |
|---|---|---|
| 新增 Python/QuickJS/FFmpeg 依赖 | 需评估（体积 + 许可） | FongMi 的 chaquo、MarcoMovie 的 ffmpeg 解码器（`decoder-dependencies.json`）都会显著增包；**本轮不加依赖** |
| OkHttp/Gson/Guava/JSoup | 已具备 | `android/app/build.gradle.kts` 已有；ZXing 已按 R8 keep 修复 |

## 3. 汇总判定表

| 冲突面 | 可统一 | 需适配 | 只吸收思路 | 技术冲突 | 许可证限制 | 暂不纳入 |
|---|---|---|---|---|---|---|
| 数据模型 | ✓ | ✓ | | | | |
| 播放器/媒体加载 | | ✓ | | ✓（内核 API） | | ✓ |
| 订阅协议 | ✓ | | ✓ | | | |
| 插件运行时 | | ✓ | ✓ | ✓（影子层） | ✓ | ✓ |
| 账号与凭据 | ✓ | ✓ | | | ✓ | |
| 同步协议 | | ✓ | ✓ | | ✓ | ✓（本轮） |
| 平台生命周期 | | ✓ | | ✓ | | |
| UI 与状态 | ✓（信息架构） | | ✓ | ✓（实现层） | | |
| 依赖与运行时 | ✓（已具备） | ✓ | | | ✓ | ✓（本轮） |

## 4. 结论

1. **能立刻统一且零风险的三件事**：订阅四形态解析（含图片马/`2423`）、`WatchRecord` 补 `origin` 迁移、单文件站源导入。
2. **必须适配、风险中等**：本地代理层（Range/206）、统一 QR 抽象、同步（先文件后 WebDAV）。
3. **只能吸收思路**：六家网盘 provider 协议、直播插件运行时、线路择优与错误分类。
4. **硬冲突、本轮不做**：字幕/音轨/弹幕（内核 API）、映匣影子层、三家 UI 实现、Python/DRPY 运行时。
5. **许可证红线**：任何 GPL 代码不得进入 MAZHA；本文件与三份审计中的所有 `文件:行` 引用均只作「事实证据」。
