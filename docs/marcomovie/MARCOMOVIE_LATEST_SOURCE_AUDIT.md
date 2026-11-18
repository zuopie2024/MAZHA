# MarcoMovie 最新源码审计（版本基线）

## 1. 基线（全部来自真实抓取，非 README 转述）

| 项 | 值 | 来源 |
|----|----|------|
| 仓库 | `Pilipala9919/MarcoMovie` | GitHub API |
| 默认分支 | `main` | API |
| 树根 SHA | `c701ab53d3a8a67673b8e0acd9271f9f568c1a6b` | API `git/trees/main` |
| 最近推送 | `2026-11-18T02:30:53Z` | API |
| 创建时间 | `2026-10-26` | API |
| 仓库体积 | 15,136 KB | API |
| 主语言 | Java | API |
| Star / Fork | 970 / 87 | API |
| 许可证 | **GPL-3.0-only**（`LICENSE` 34,674 B、`assets/MarcoMovie-GPL-3.0.txt`） | 仓库文件 |
| 版本 | `android-mobile 0.5.26 (89)`、`android-tv 0.5.25 (87)`、`android-lite 0.5.7 (57)` | `android/edition-versions.json` |
| 实测抓取方式 | `codeload` tar.gz（7,977,956 B）解包后本地审计 | 本次审计 |

> 说明：`api.github.com` 匿名配额用尽后返回 403，改用 `codeload` 全量下载，所有引用均为本地解包后的真实文件行号。

## 2. 代码规模（解包统计）

- 文件总数 **1,272**。
- `android/src/main/java/com/pilipala/marcomovie` 下 **130 个 .java**。
- 最大文件：`MobileShell.java` 277 KB、`PlaybackControls.java` 137 KB、`Cms.java` 125 KB、`PlaybackController.java` 115 KB、`MobileIosSettings.java` 95 KB、`MobileDetailScreen.java` 88 KB、`ImmersivePoster.java` 88 KB、`HomeScreen.java` 88 KB、`MoviePlayer.java` 84 KB、`CastService.java` 82 KB、`JsEngine.java` 79 KB、`MainActivity.java` 79 KB、`SourceController.java` 74 KB、`CloudSync.java` 74 KB、`CspEngine.java` 69 KB。

## 3. 结构证据（与本次对标相关的真实入口）

| 领域 | 关键类 |
|------|--------|
| 播放 | `PlaybackController`、`PlaybackControls`、`MoviePlayer`、`SystemPlayer`、`PlaybackFailure`、`DecoderRenderersFactory`、`FfmpegAudioDecoder/Renderer`、`Gav1Decoder`、`VpxDecoder`、`Libgav1VideoRenderer`、`LibvpxVideoRenderer`、`WebResolver`、`LocalProxy`、`MagnetStream` |
| 订阅/站源 | `ConfigLibrary`、`ConfigStore`、`Cms`、`SourceController`、`SourceEngine`、`SourceGate`、`SingleFlight`、`QueuedSourceEngine`、`JsEngine`、`DrpyEngine`、`CatPawEngine`、`CspEngine`、`EmbyEngine`、`HttpT4Engine`、`JsonCmsEngine`、`SourcePreferences`、`SourcePicker` |
| 搜索 | `SearchCoordinator`、`SearchVariants`、`PhoneticSearchIndex`、`GlobalSearchScreen` |
| 账号/网盘 | `AccountPanel`、`SecureStorage`、`PrivacySpace`、`PrivacyPin` |
| 数据/同步 | `WatchHistory`、`Favorites`、`CloudSync`、`CloudSyncDialog`、`ConfigTransferServer`、`Prefs`、`DetailCache`、`VideoSkipStore`、`DownloadManager`、`LocalSourcePackage` |

## 4. 测试与验证范围（诚实区分）

`android/tests/` 共 50+ 个 `*Checks.java` + `device/` 探针：

- 纯逻辑/模拟：`CmsChecks`（22 KB）、`ConfigLibraryChecks`、`FavoritesChecks`、`CloudSyncChecks`（88 KB）、`SecureStorageChecks`（34 KB）、`LocalProxyRangeChecks`（31 KB）、`SchedulingChecks`、`GlobalSearchChecks`、`DrpyChecks`、`JsPlayerChecks`、`CatvodTransportChecks`、`ConformanceChecks`。
- 真机/设备探针：`device/HomeProbe`（83 KB）、`DetailProbe`、`InteractionProbe`（63 KB）、`PerformanceProbe`、`MotionProbe`、`DecoderProbe`、`ConfigLiveProbe`、`MobilePlayerProbe` 等。

> 结论：**存在自动化测试与设备探针代码**，但本仓库为 GPL 项目，MAZHA 不具备其测试运行环境，因此“有测试代码”≠“在 MAZHA 侧已验证”。本次审计只把测试当作**能力存在性证据**，不作为 MAZHA 可用性证据。

## 5. 文档基线（仓库自带）

`README.md`（13 KB）、`CHANGELOG.md`（133 KB）、`NOTICE`、`THIRD_PARTY_NOTICES.md`、`DISCLAIMER.md`、`SECURITY.md`、`docs/`（USER_GUIDE、BUILD、PRIVACY、DECODERS、COMPATIBILITY、STATUS 等）。

README 自述的能力（仅作线索，逐项需源码核对）：Android 端 Media3 + FFmpeg/AV1/VP9 软解；手机端独立 UI；全局搜索并发；`marco-movie-sync` v2 跨端同步（WebDAV + 局域网）；四盘扫码授权 + 本机 `127.0.0.1` 6 路并发分片回环代理播放 4K 原画。

## 6. 审计边界与不做的事

- 本批**不复制任何 GPL 源码**，只提取架构与算法思路（见 `MARCOMOVIE_LICENSE_AND_REUSE_ASSESSMENT.md`）。
- 不运行其测试（缺环境），不宣称任何能力“MAZHA 已支持”。
- 不修改 MAZHA 任何业务代码。
