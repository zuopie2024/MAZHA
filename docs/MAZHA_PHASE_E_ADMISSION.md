# MAZHA 阶段 E 准入检查（第 0 批）

- 时间：2026-11-20
- 基线：`HEAD=5e3073f`（阶段 D 冻结），工作区 clean，APK 2063，阶段 D = PARTIAL
- 本批只做准入：核对基线、定位六项遗留的实现位置与证据缺口、列外部条件与依赖、给风险排序。**不重做阶段 D、不重研三项目、不改 138 条总账。**

## 1. 基线核对

| 项 | 值 | 与阶段 D 冻结是否一致 |
|---|---|---|
| Git HEAD | `5e3073f docs(d-final): final phase D report, pan provider matrix and device evidence` | 一致 |
| 工作区 | clean | 一致 |
| APK | versionCode 2063 / `18,815,572 B` / `SHA256 947BDF57…B123` | 一致 |
| 阶段 D 判定 | PARTIAL（接受冻结） | 一致 |
| 设备 | SM_W9025（`RFCX61NMQQM`），Android 15，`mWakefulness=Awake` | 可操作（未锁屏） |
| 网络 | 设备侧 `https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json` → **200** | 可拉订阅、可尝试真实播放 |

## 2. 六项遗留：实现位置 / 生产调用链 / 已有证据 / 缺失证据

### E1 真实播放与首帧

| 维度 | 内容 |
|---|---|
| 代码实现 | `lib/ui/player/player_view.dart:96 class PlayerView`；`lib/ui/player/controller/player_facade.dart:74 abstract PlayerFacade`、`:137 initialize()`、`:238 dispose()` |
| 生产调用链 | 详情页选集 → `CatVodRepository.player()` → `_playQuark`/`_directMediaContent` → `_finalizePlayback`（`MediaPlanBuilder.build` + `_probeMedia`）→ `PlayerContent` → `PlayerView` → `PlayerFacade.initialize()` → 首帧 |
| 已有证据 | 阶段 C：`docs/MAZHA_PHASE_C_PLAYBACK_NETWORK_REPORT.md`（代码与网络层就位，**全程没有一次成功起播**）；阶段 D：无新增 |
| 缺失证据 | 任一真实链路的第一帧时间、错误分类、来源站点/线路、设备信息 |

### E2 真实 CDN 与 Range

| 维度 | 内容 |
|---|---|
| 代码实现 | `lib/catvod/media_plan.dart`（`needsProxy`/`proxyReason`/`supportsRange`/`withProbe`）；`_probeMedia` 用 `Range: bytes=0-1`（`catvod_repository.dart:1043`）；代理状态 `CatVodApi.proxyStatus()/proxyMediaUrl()` |
| 生产调用链 | 解析地址 → 探测（206/200 + `content-range`）→ 需要头/跨域时走本地代理 `segment_proxy` → 播放器消费 `127.0.0.1` 地址 |
| 已有证据 | 阶段 C 单测与代码；D 阶段无真机 CDN 报文 |
| 缺失证据 | 夸克/阿里真实 CDN 的 HTTP 状态、请求头透传、重定向、`Content-Range`、文件长度，以及**播放器实际消费的地址**抓包 |

### E3 失败恢复闭环

| 维度 | 内容 |
|---|---|
| 代码实现 | `lib/catvod/playback_recovery.dart:14 enum PlaybackFailureKind`、`:92 classifyPlaybackFailure`、`:275 RecoveryPlanner`（动作含 `retrySame` / `reResolveAddress`）；视图侧 `player_view.dart` `_onPlaybackError/_switchToRanked` |
| 已有证据 | 单测 `test/playback_recovery_test.dart`、`playback_error_text_test.dart`、`playback_diag_test.dart` |
| 缺失证据 | 401/403、404/410、DNS、超时、解码失败、网盘未登录六类在**真实链路上**的分类与恢复动作；是否无限重试；用户取消是否被保留 |

### E4 线路择优与切换

| 维度 | 内容 |
|---|---|
| 代码实现 | `lib/catvod/line_ranker.dart:89 class LineRanker`、`pickNext`；视图 `player_view.dart:382 _rankNextLine`、`:389 _switchToRanked`、`:451` 失败后切换 |
| 已有证据 | 单测 `test/line_ranker_test.dart` |
| 缺失证据 | **两条真实可播放线路**下的择优、手切、失败回退、播放记录与线路关联 |

### E5 连续播放、缓存与资源释放

| 维度 | 内容 |
|---|---|
| 代码实现 | `player_facade.dart:238 dispose()`（控制器 `dispose` + aspect/snapshot 释放）；连播/循环在 `player_view` 与 `playback_sequencer`；缓存峰值无埋点 |
| 已有证据 | 单测 `playback_sequencer_test.dart`、`playback_sequencer_order_test.dart`、`player_episode_logic_test.dart` |
| 缺失证据 | 连续播放吞吐、缓存峰值、卡顿、退出后 streams/connections/tasks 归零的**实测数据** |

### E6 真实设备与数据闭环

| 维度 | 内容 |
|---|---|
| 代码实现 | 进度 `lib/providers/playback_providers.dart`（`PlaybackPosition.clamp` + `savePosition(durationMs:)`）；收藏 `lib/data/favorites.dart`；备份 `backup_service.dart`/`document_export.dart`；WebDAV `webdav_client.dart`/`sync_engine.dart`；墓碑 `tombstones.dart` |
| 已有证据 | 阶段 D：设备身份 10 例、双副本墓碑 5 例、真 HTTP 412 3 例、SAF 7 例 + 真机八步、WebDAV 基础同步实测 |
| 缺失证据 | 进度落盘/重启恢复的真机证据（需真实起播）；**第二台物理设备**下的 WebDAV 并发与墓碑传播 |

## 3. 外部条件清单

| 条件 | 是否具备 | 影响项 | 恢复入口 |
|---|---|---|---|
| 真实可播订阅源 | **具备**（4 条订阅、235 站，网络可达） | E1、E4、E5 | 直接真机操作 |
| 夸克账号（可扫码确认） | 不具备 | E1 网盘线、E2、D 遗留 1 | 用户提供账号或扫码 |
| 阿里云盘账号 + 可播文件 | 不具备 | E2、D 遗留 2 | 用户提供 refresh_token/文件 |
| 第二台物理设备 | 不具备 | E6 双端、D 遗留 3/4 | 用户接入第二台设备 |
| UC / 百度官方授权 | 不具备 | D 遗留 5 | 无可验证官方方案前保持 BLOCKED |

## 4. 依赖图与执行顺序

```
E1 真实播放（可立即）
 ├─ E2 真实 CDN/Range（需夸克/阿里账号）
 ├─ E3 失败恢复（跟随 E1 的真实失败样本）
 ├─ E4 线路择优（需两条真实可播线路）
 └─ E5 连播/缓存/释放（跟随 E1）
E6 数据闭环（本机部分可立即；双端需第二台设备）
```

- 先做：E1 的公共链路（订阅 → 详情 → 选集 → 地址 → 播放器 → 首帧）。
- 再做：E3（用 E1 产生的真实失败）、E5（用 E1 的成功起播）、E6 本机部分（进度落盘需 E1）。
- 最后：E4（取决于是否找到第二条线路）、E2 与双端项（外部条件）。

## 5. 风险排序

| 级别 | 项 | 理由 |
|---|---|---|
| P0 | E1 首帧 | 没有起播，E2–E6 与阶段 C 的六项遗留全部无解；也是阶段 D 所有「待验证」条目的共同前置 |
| P1 | E3 恢复分类 | 真实失败一旦出现，若无正确分类会造成无限重试或错误覆盖 |
| P1 | E5 资源释放 | 退出不释放会拖垮整机，且难以事后诊断 |
| P2 | E4 线路择优 | 依赖第二条真实线路，条件未具备时只能 BLOCKED |
| P2 | E6 双端数据 | 依赖第二台设备 |

## 6. 本批可立即执行 / 只能等待

- **可立即执行**：E1 全链路真机尝试（含首帧、失败分类、地址与请求头取证）、E5 退出释放观察、E3 基于真实失败的分类核对、E6 本机回归（收藏/订阅隔离/备份/基础同步）。
- **只能等待**：E2 网盘 CDN、E4 第二条真实线路、E6 双端、D 遗留 1–4；UC/百度保持 BLOCKED。

## 7. 判定口径（不降低）

- 只有「代码 + 生产调用链 + 自动化测试 + 真机操作证据」四项齐，才算 PASS；
- 真实起播、真实 CDN、双端同步这三类，缺真机证据一律 PARTIAL / BLOCKED，不得用单测或双副本模拟替代。
