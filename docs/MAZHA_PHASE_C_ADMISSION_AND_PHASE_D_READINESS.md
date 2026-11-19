# 阶段 C 冻结 · 只读准入核对 · 阶段 D 准备

生成时间：2026-11-19 12:5x（设备本机时间）
HEAD：`5ade974`（`docs(phase-c)`），工作区：**clean**

## 0. 结论

- 阶段 C 冻结为 **PARTIAL**，状态与提交按用户口径登记，未做任何「为了 PASS」的改写。
- 只读准入核对 **5 项全部通过**：提交完整、隔离与生命周期无回归、代理与播放器调用链未被无关修改、D 的依赖关系已画清、D 不会动播放器 UI 与 M3 Expressive。
- 阶段 E 的 6 项遗留验证已登记（§3），作为 E 阶段验收的强制清单。
- 阶段 D **尚未开始写业务代码**：本轮只做核对与准备，D 按 roadmap `MAZHA_IMPLEMENTATION_ROADMAP.md:63-76` 的 C1→C2→C3→D1→D2 串行推进，E1→E2 可并行。

## 1. 阶段 C 冻结登记

| 项 | 值 |
|---|---|
| C1 本地代理与 Range | PARTIAL |
| C2 地址有效期与恢复 | PARTIAL |
| C3 网盘流传输 | PARTIAL |
| C4 线路择优 | NOT TESTED |
| 播放器接入 | PARTIAL |
| 性能与稳定性 | NOT TESTED |
| 代码提交 | `e1ce906` feat(phase-c): media transport plan, recovery planner, line ranker, proxy wiring |
| 文档提交 | `5ade974` docs(phase-c): playback and network chain report with device evidence |
| APK | versionCode 2054 / `18,715,572 B` / SHA256 `F59227764E2C89B6168E5FDC1BDE07E503B6BDD9111785DCF57E7684BCA3A2B2` / 安装 2026-11-19 12:34:32 |

冻结纪律（本轮遵守情况）：

- 未 reset / clean / 覆盖任何历史提交；
- 未修改任何未验证项的状态（C4 与性能仍是 NOT TESTED）；
- 未使用模拟媒体冒充真实 CDN 播放（夸克/阿里真实播放明确标 NOT TESTED）；
- 未把源站 403 认定成地址过期 —— `classifyPlaybackFailure` 把 403 归 `forbidden`，走「重新解析 → 换线 → 问用户」，401 才走授权刷新；
- 未把单测通过当成真机播放通过（报告 §8 分层列出）；
- 未重写本地代理内核与播放器调用链（见 §2.3 的改动面）。

## 2. 只读准入核对（阶段 D 前置）

### 2.1 阶段 A/B/C 的代码与文档提交是否完整

`git merge-base --is-ancestor <c> HEAD` 逐个验证，**10 个提交全部是 HEAD 祖先**：

| 提交 | 主题 |
|---|---|
| `e5e68f0` | b2: active-subscription isolation, perf probe, history scoping |
| `2cf9d21` | docs(b2): isolation audit/fix + main-isolate performance audit/report + device evidence |
| `da4248c` | feat(phase-a): envelope decode (image/2423), html error split, watch origin, single-file site, active-source delete rebind |
| `60d8cd8` | docs(phase-a): subscription base report + device evidence |
| `5faec0b` | fix(phase-a): delete-current rebind, single-file JS import, history origin label |
| `166e1b1` | docs(phase-a): completion batch |
| `23f7033` | feat(phase-b): runtime capability matrix, scheduler explainability, failure kinds |
| `ede0d93` | docs(phase-b): runtime capability matrix + phase B report |
| `e1ce906` | feat(phase-c): media transport plan, recovery planner, line ranker, proxy wiring |
| `5ade974` | docs(phase-c): playback and network report |

结论：**完整**，且 `git status --porcelain` 为 0 项。

### 2.2 当前源隔离与搜索生命周期有没有回归

代码位点仍在：

- `lib/providers/catvod_providers.dart:137` `ref.keepAlive();`
- `lib/providers/catvod_providers.dart:140` `final String url = list.activeUrl?.trim() ?? '';`（只解析当前源）
- `lib/providers/catvod_providers.dart:141` `_activate(url, generation: ++_generation, switching: false)`
- `lib/providers/catvod_providers.dart:169` `if (generation != _generation)`（迟到结果不落盘）
- `lib/catvod/aggregate_search_coordinator.dart:353` `this.concurrency = 6`

回归测试（本轮重跑）：

```
flutter test test/active_source_isolation_test.dart test/aggregate_search_lifecycle_test.dart \
             test/aggregate_search_diagnostics_test.dart test/media_plan_test.dart \
             test/playback_recovery_test.dart test/line_ranker_test.dart \
             test/single_file_sources_test.dart
→ 77 passed, 0 failed
```

结论：**无回归**。

### 2.3 代理与播放器代码有没有被无关修改

阶段 C（`ede0d93..HEAD`）的**全部**改动面：

```
android/app/src/main/kotlin/com/m3catvod/CatVodBridge.kt       +38   （两个新分支）
android/catvod/src/main/java/com/m3catvod/proxy/ProxyUrls.java +12   （一个静态方法）
lib/catvod/aggregate_search_coordinator.dart                   +19/−2（B-1 会计口径修正）
lib/catvod/catvod_api.dart                                     +74   （proxyStatus/proxyMediaUrl）
lib/catvod/catvod_models.dart                                  +30   （PlayerContent.transport）
lib/catvod/catvod_repository.dart                              +198  （媒体计划与直链快路径）
lib/catvod/{media_plan,playback_recovery,line_ranker}.dart      新增
lib/ui/player/player_view.dart                                 +148  （错误分类接线 + 代理状态日志）
lib/ui/player/widgets/player_stage.dart                        +10   （onPlaybackError 回调）
test/{media_plan,playback_recovery,line_ranker}_test.dart        新增
docs/…
```

- 代理内核的其余 8 个 Java 文件（`ProxyRuntime` / `ProxyServer` / `MediaStreamProxy` / `UpstreamTransport` / `ProxySecurity` / `ProxyDispatch` / `HlsProxy` / `HlsManifest`）**零改动**；
- 播放器调用链的既有方法（`_retryPlayback` / `_reparse` / `_refreshSession` / `_switchTo` 的原语义）**未被替换**，只在其上加了分类决策与线路排序；
- UI 层只碰了 `lib/ui/player/**` 两个文件，`lib/theme`、`lib/widgets`、`lib/l10n`、液态导航、扫码 Drawer **零改动**。

结论：**无无关修改**。

### 2.4 账号 / QR / 收藏 / 导入导出 / 同步 的依赖是否明确

| 能力 | 现状位点 | 状态 |
|---|---|---|
| 夸克账号 | `QuarkCredential`（`lib/catvod/quark_pan.dart:430`，键 `quark_cookie`:431）、`QuarkLogin.requestToken/poll`（`lib/catvod/quark_login.dart:59/:89`）、`QuarkPan`（`:33`）、`quark_tv_api.dart`、`quark_web_api.dart` | 已有，可用 |
| 阿里账号 | `AliyunPan`（`lib/catvod/aliyun_pan.dart:111`）、`AliyunAuth`（`lib/catvod/aliyun_auth.dart:41`；`loginWithRefreshToken`:65 / `refresh`:78 / `ensureFresh`:86）、`AliyunTokenStore`（`lib/catvod/aliyun_token_store.dart:20`）、`aliyun_oauth.dart`、`aliyun_web_login.dart` | 已有，可用 |
| 安全存储 | `SecureKeyValueStore`（`lib/catvod/secure_store.dart:15`）/ `KeystoreSecureStore`（`:34`，AndroidKeyStore 后端） | 已有；token 走它，不落 SharedPreferences |
| QR 抽象 | UI 已共用 `PanQrLoginShell`（`lib/ui/pan/pan_qr_login_shell.dart:15`）/ `PanQrLoginBody`（`:96`）/ `PanQrStage`（`:183`）；两家各自有 `aliyun_qr_login_view.dart`、`quark_tv_login_view.dart`、`quark_web_host.dart`、`pan_web_login_view.dart` | **半抽象**：外壳共用，取码/轮询/落凭证仍是每家自己实现（E1 要做的事） |
| 资源身份 | `lib/catvod/pan_identity.dart`：`quark:file:<fid>`，只用于历史键，不参与播放请求 | 已有 |
| 观看记录 | `WatchHistoryNotifier`（`lib/providers/history_providers.dart:136`，键 `watch_history`:137）、`WatchRecord.sourceKey/origin`、`lib/providers/history_scope.dart` 按当前源过滤 | 已有 |
| 订阅存储 | `SubscriptionStore`（`lib/providers/subscription_providers.dart:9`；键 `subscription_urls`:12 / `subscription_active`:13 / `subscription_health`:14 / `site_disabled`:15）+ `single_file_sources.v1` | 已有 |
| 收藏 | 全仓 grep `favorite|收藏` **0 命中** | **未实现**（C1 要建） |
| 整包导出/导入 | 只有 `single_file_sources` 的单文件导入与 `lib/diag/diag_export.dart` 的诊断导出 | **未实现**（C2 要建） |
| 本地墓碑 | 无 | **未实现**（C3 要建） |
| WebDAV 同步 | 无 | **未实现**（D1 要建） |
| 去抖/重试 | 无 | **未实现**（D2 要建） |
| `origin` 迁移 | `WatchRecord.origin` 字段已存在（阶段 A），迁移逻辑未做 | **未实现**（A4' 要做） |

结论：**依赖关系明确**——D 的所有新增能力都建立在「SharedPreferences 三个存储 + Keystore 安全存储 + `WatchRecord` 模型」之上，不需要动阶段 A/B/C 的核心链路。

### 2.5 D 阶段不会改变播放器 UI 与 M3 Expressive

承诺（写进 D 的验收）：

- 只允许改 `lib/providers/*`、`lib/catvod/*`、新增 `lib/ui/data/**`（收藏/备份/同步页）；**不改** `lib/ui/player/**`、`lib/ui/shell/**`、`lib/ui/pan/pan_qr_login_*` 的视觉；
- 新页面沿用现有 token：`AppTextStyle`、`GlyphIcon`、液态 Dock、M3 Expressive 动效；
- 任何必须触碰上述保留清单的改动，先出「为什么非改不可」的证据再动，并单独提交。

## 3. 阶段 E 遗留验证登记（强制清单）

| # | 遗留项 | 验收动作 | 通过判据 | 当前状态 |
|---|---|---|---|---|
| E-C1 | 真实媒体起播与首帧 | 用能播的真实源起播一次，记录首帧耗时 | 画面真的出来，`first_frame_ms` 有值 | NOT TESTED（阶段 C 无起播源） |
| E-C2 | 真实 CDN 的 Range 与请求头 | 对真实 CDN 发 `Range: bytes=0-`，核对 206 / `Content-Range` / 客户端头被透传 | 206 + 长度自洽 + 上游日志能看到客户端 Range | 仅 JVM 自检覆盖 |
| E-C3 | 401 / 410 / DNS / 超时 / 解码器 恢复 | 逐一构造五类失败，记录 `SOURCE_03_D recover kind=… action=…` 与实际行为 | 每类动作与 `RecoveryPlanner` 设计一致，且不递归 | 仅单测覆盖 |
| E-C4 | 夸克 / 阿里真实 CDN 播放 | **阶段 D 完成账号授权后优先回测**：扫码 → 直链 → 播放 → 取消释放 | 两家都能起播，退出后 `streams=0 conns=0` | NOT TESTED（未登录） |
| E-C5 | 两条真实可播线路的择优与切换 | 找到两条都能播的线路，制造第一条失败 | 自动切到评分更高的那条，`SOURCE_03_D line.switch` 有记录，手动选定不被覆盖 | NOT TESTED |
| E-C6 | 连续播放吞吐 / 缓存峰值 / 资源释放 | 连续播放 ≥10 分钟，采样吞吐与内存；退出后看代理计数 | 吞吐稳定、缓存不无界增长、退出后归零 | NOT TESTED |

登记纪律：以上六项在阶段 E 不得被任何文档改写成 PASS，除非有对应的真机日志与截图。

## 4. 阶段 D 计划（准备稿，尚未施工）

按 `docs/MAZHA_IMPLEMENTATION_ROADMAP.md:63-76`：

| 顺序 | 编号 | 任务 | 落地位置（计划） | 验收 |
|---|---|---|---|---|
| 1 | C1 | 收藏（视频/剧集/网盘文件） | `lib/providers/favorites.dart`（新）+ `lib/ui/data/favorites_view.dart`（新） | 三类可跳转；与历史互转 |
| 2 | C2 | 整包导出/导入（历史+收藏+设置+订阅，含版本与校验） | `lib/data/backup_package.dart`（新） | 另一设备导入逐项一致；损坏文件被拒；**不含 token** |
| 3 | C3 | 本地墓碑（先本地，不联网） | 同上包内 `tombstones` | 删除后不被复活；上限 300 生效 |
| 4 | D1 | WebDAV 同步（单文件，手动触发） | `lib/data/webdav_sync.dart`（新） | 双设备合并正确；墓碑生效 |
| 5 | D2 | 去抖（3 s）与失败重试 | 同上 | 连写 10 次只上传 1 次 |
| 并行 | E1 | QR provider 统一抽象（不改两家协议） | 抽 `PanQrProvider` 接口，夸克/阿里各实现；`pan_qr_login_*` 视觉不动 | 夸克/阿里取码与轮询回归 PASS |
| 并行 | E2 | 新增 1 家网盘（115/123/天翼 之一） | 需真实账号 | 无账号时只交付接口 + 单测，状态 **DEFERRED** |
| 并行 | A4' | `origin` 迁移 | `lib/providers/history_providers.dart` 迁移逻辑 | 改订阅地址后记录仍在，续播位置不丢 |

阶段 D 的硬边界：不改阶段 A/B/C 已提交的行为；不新增第五大系统；导出包与同步流量**不得包含任何 token / Cookie**；网盘对比只借鉴思路，不复制 GPL 代码。

## 5. 本轮末态

- `git status --porcelain`：**0 项**（本文件提交后 clean）；
- 业务代码：**零改动**（本轮只读核对 + 本文件）；
- 阶段 C 判定：C1/C2/C3/播放器接入 PARTIAL、C4/性能 NOT TESTED，未上调。
