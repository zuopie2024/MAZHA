# MAZHA 架构重整（ARCHITECTURE REALIGNMENT）

> 任务 m77000 交付物 ③。基于 `HEAD = 258bf00` 的实际代码，不是设计稿复述。
> 目标：给四大系统各定「唯一入口 / 唯一状态所有者 / 唯一模型 / 唯一错误分类 / 唯一取消机制 / 唯一日志标识 / 唯一释放责任 / 依赖方向」，并对每处给出 KEEP / FIX / REFACTOR / REPLACE / REMOVE / DEFER 的明确决定。

---

## 0. 四系统总览（当前真实调用方向）

```
UI (lib/ui/**)
  │  Riverpod providers (lib/providers/**)
  ▼
业务门面
  ├── CatVodRepository        lib/catvod/catvod_repository.dart:901  player()
  ├── SubscriptionNotifier    lib/providers/subscription_providers.dart:305 replaceUrl()
  ├── PendingPlaybackNotifier lib/providers/catvod_providers.dart:831
  └── DataHub UI 直调        lib/ui/data/data_hub_view.dart（收藏/备份/WebDAV/墓碑）
        │
        ▼
能力层
  ├── CatVod 内核桥 (MethodChannel)  lib/catvod/catvod_bridge.dart
  ├── 网盘 provider 识别            lib/catvod/pan_provider.dart
  ├── 网盘 QR provider              lib/data/pan_qr_provider.dart + pan_qr_wiring.dart
  ├── 本地代理 / Range              lib/catvod/http_proxy.dart（+ media transport plan）
  └── 数据层                        lib/data/{favorites,tombstones,device_identity,backup_*,sync_engine}.dart
        │
        ▼
Android 原生 (android/app/src/main/kotlin/**) + catvod 内核 (Java)
```

---

## 1. 播放系统

| 维度 | 当前实现 | 决定 |
|---|---|---|
| 唯一入口 | `CatVodRepository.player({siteKey, flag, id})` `lib/catvod/catvod_repository.dart:901`（唯一播放入口） | **KEEP** |
| 分派顺序 | provider 判定 → `quark://` → `quarkown://` → `http(s)` 直链 → `_looksLikeUnsupportedPan` → 内核 `_api.player` | **KEEP**（顺序已修正，见债务 D-002） |
| 唯一状态所有者 | `playerProvider` `lib/providers/catvod_providers.dart:880`（`Future<PlayerContent>`）+ `PlayerFacade` 持有播放器实例 | **FIX**：`PlayerFacade` 目前不持有「会话」概念，见下 |
| 唯一模型 | `PlayerContent`（`lib/catvod/catvod_models.dart`）+ `PlayerQuery` | **KEEP** |
| 错误分类 | `QuarkAuthRequired` / `SourcePlayException`（`catvod_repository.dart:1150-1278`）+ `PlaybackRecoveryPlanner`（`lib/catvod/playback_recovery.dart`）+ UI `_onPlaybackError`（`player_view.dart:417-453`） | **REFACTOR**：收敛为 `PlaybackFailure{kind,retryable,action}` 单一分类，恢复决策只留一处（债务 D-007） |
| 取消机制 | Riverpod 自动 dispose + `PlayerFacade.dispose` + recovery 计时器 + `PendingPlaybackStore.clear` 各自为政 | **REFACTOR**：引入 `PlaybackSession`（持有 facade/timer/pending/handles），单一 `dispose()`（债务 D-008） |
| 日志标识 | `PLAYER page create …`、`QUARK play begin/failed`、`SOURCE_03_C pan.detect`、`SOURCE_03_C pending.*`、`SOURCE_03_A favorite.toggle` | **KEEP**（前缀规范已存在），**FIX**：补 `traceId` 把一集从点击到首帧串起来 |
| 资源释放责任 | `PlayerFacade.dispose`（`lib/ui/player/controller/player_facade.dart`）+ native 侧 ExoPlayer release | **REFACTOR**（同上，释放须可被证明：streams/connections/tasks 归零） |
| 依赖方向 | UI → provider → repository → 内核/网盘；无反向依赖 | **KEEP** |
| 播放器 UI | `lib/ui/player/**`（27 文件全 `part of player_view.dart`） | **KEEP**（设计体系不动），**FIX** 设置项与底层状态对齐（债务 D-028） |

**待删除/替换**

- `lib/dev/player_proto/**`（原型播放器 6 文件）：**REMOVE**（债务 D-004）。
- `_looksLikeUnsupportedPan` 与 `detectPanProvider` 职责重叠（都判断「这是哪个网盘」）：**REFACTOR** 合并为 `pan_provider.dart` 单一判定。

---

## 2. 订阅系统

| 维度 | 当前实现 | 决定 |
|---|---|---|
| 唯一入口 | `SubscriptionNotifier`（`lib/providers/subscription_providers.dart`）：`add`/`remove:285`/`replaceUrl:305`/`setActive`；导入走 `SubscriptionImportService` | **KEEP** |
| 唯一状态所有者 | `SubscriptionStore`（URL 列表 + activeUrl + health）+ `subscriptionIdsProvider`（稳定身份） | **KEEP** |
| 唯一模型 | `Subscription`/`SubscriptionRecord{id,url,firstSeen,siteKeys,retired}`（`lib/data/subscription_ids.dart`） | **KEEP** |
| 当前源隔离 | `activeSourceProvider` `lib/providers/catvod_providers.dart:399`（`ActiveSource{url,sourceKey,generation,phase,config,siteCount,elapsedMs,error}`） | **KEEP**（阶段 A 的隔离成果，`ACTIVE_SUBSCRIPTION_GLOBAL_ISOLATION_*` 文档） |
| 唯一错误分类 | 订阅导入错误 `ImportIssue`；运行期错误散落在 `CatVodBridge` 返回码与 provider `catch` | **FIX**：运行期错误也归一到 `SourceFailure{init,home,category,search,detail,player}` |
| 取消机制 | 聚合搜索 `AggregateSearchCoordinator`（`lib/catvod/aggregate_search_coordinator.dart`，并发 6 在 `:353`）+ 切源时 `generation` 自增 | **KEEP**（`generation` 是有效隔离手段），**FIX** 统计口径（债务 D-005） |
| 日志标识 | `SOURCE_02_ACTIVE rebind …`、`PROBE {…}` | **KEEP** |
| 资源释放 | Spider 任务生命周期在 native（`CatVodEngine` / `SpiderTaskScheduler`），Dart 侧不持有句柄 | **DEFER**（需 native 侧统一 `cancelAll(siteKey)`） |
| 依赖方向 | UI → SubscriptionNotifier → store/ids → 内核 bridge | **KEEP** |

**风险点**

- `replaceUrl` 的实现顺序是「先 `rebindChecked` 判冲突，再落盘」，正确；但 UI 入口只在订阅页单行菜单（债务 D-023），其他入口（导入覆盖、单文件站源）没有等价改绑。
- `subscriptionIds.ensure` 在 `rememberSiteKeys` 时才调用（`catvod_providers.dart:298` 附近），即「订阅身份」依赖一次配置应用；冷启动未 apply 前 `candidatesForSiteKey` 为空。**FIX**：改为添加订阅即 ensure。

---

## 3. 账号与网盘系统

| 维度 | 当前实现 | 决定 |
|---|---|---|
| 唯一入口 | 识别：`detectPanProvider`（`lib/catvod/pan_provider.dart`）；授权 UI：原生 Drawer + `pan_qr_wiring.dart` provider；凭据：`pan_qr_provider.dart` + `native_quark_qr_backend.dart` | **KEEP** |
| 唯一状态所有者 | `PanQrProvider`（每个网盘一个实例）+ 各网盘 token store（`AliyunTokenStore` / Android 侧 `quark_tv_auth`） | **KEEP** |
| 唯一模型 | `PanDetection{provider,evidence,scheme,shareHost,labelProviders,labelConflict}` + `PanQrCapability/Engine` | **FIX**：补 `PanShareRef{shareId,passcode,shareUrl}` 与 `PanMediaRef{url,headers,expiresAt}`（E-W2 前置） |
| 证据优先级 | scheme > shareUrl > label（`pan_provider.dart`），冲突记 `labelConflict`；显示名不参与（E-W1 修正） | **KEEP** |
| 唯一错误分类 | `QuarkAuthRequired`（授权类）/ `SourcePlayException`（其它） | **FIX**：拆成 `PanAuthRequired` / `PanShareInvalid` / `PanRateLimited` / `PanTemporary`（撤回 vs 503 要区分） |
| 取消机制 | QR：`provider.cancel(challenge)`；分享解析：无（未实现） | **KEEP** + **REPLACE**（分享解析引入 `PanResolveJob` 可取消） |
| 日志标识 | `startAuth ok qr.len=…`（native）、`SOURCE_03_C pan.detect`、`pending.stash/resume` | **KEEP** |
| 资源释放 | QR 后端 `release(token)`/`dispose()`；WebView（阿里）`dispose` 释放 | **KEEP** |
| 依赖方向 | UI → provider → backend（channel/HTTP） → 原生/官方 API | **KEEP** |

**真正缺口（不是接线问题）**

- 夸克：只有 `quark://` 直供；无 share → stoken → 转存 → 目录 → 定位 → 媒体地址（债务 D-009）。
- 百度 / UC：只有识别与拒绝（债务 D-010）。
- 阿里：有网页登录与 token 刷新，媒体头未贯通播放器（债务 D-011）。

**决定**：`REPLACE`（Quark resolver 自建）+ `DEFER`（百度/UC 等授权方案）+ `FIX`（阿里头透传）。

---

## 4. 数据与同步系统

| 维度 | 当前实现 | 决定 |
|---|---|---|
| 唯一入口 | `DataHubView`（`lib/ui/data/data_hub_view.dart`）：收藏/迁移/备份/SAF/WebDAV/墓碑 | **FIX**：把每个动作抽成 `DataHubController`，UI 只发意图（当前 UI 直接调 store，违反 D-arch-1） |
| 唯一状态所有者 | `favoritesProvider`、`tombstonesProvider`、`watchHistoryProvider`、`deviceRegistryProvider`、`subscriptionIdsProvider` | **KEEP** |
| 唯一模型 | `Favorite{...subscriptionId}`、`Tombstone{identity,deviceId,confirmedBy,syncedTo}`、`SyncDevice`、`BackupPackage` | **KEEP** |
| 身份 | 收藏 `favorite:<subscriptionId>:<siteKey>:<vodId>`；设备 `dev-<uuid v4>`；订阅 `sub_<uuid v4>` | **KEEP** |
| 错误分类 | `ImportIssue`（notJson/unsupportedVersion/corrupt/…）、`WebdavFailure{kind,status}` | **KEEP** |
| 取消机制 | 同步无取消（一次性 Future）；备份无取消 | **DEFER**（长任务需要） |
| 日志标识 | `SOURCE_03_A favorite.toggle …`、`SOURCE_03_A backup.saf.export uri=…`、`SOURCE_03_A tombstone.propagate …` | **KEEP** |
| 资源释放 | 无长驻资源（HTTP client 由 Dio 管理） | **KEEP** |
| 依赖方向 | UI → providers → data store → prefs/文件/WebDAV | **FIX**：`data_hub_view.dart` 直接调用 4 个 store 与 `DocumentExporter`，需下沉 |

**关键约束（已实现，需保持）**

1. 删除先写墓碑（`favorites.remove` → `TombstoneStore.record`）。
2. 导入/同步后必须重载内存 store（`_reloadAfterImport`，`dcade09`）。
3. 墓碑清理要求「所有活跃设备都确认且 >1 台」（`tombstones.dart:266-277`）。
4. 敏感凭据不得进入备份包（`excluded: quark_cookie / aliyun.session.v1 / aliyun.oauth.v1 / webdav.password / keystore.private`，真机导出包已验）。

---

## 5. 跨系统一致性决定表

| 编号 | 位置 | 问题 | 决定 | 批次 |
|---|---|---|---|---|
| AR-01 | 播放错误三处分类 | 同一错误多入口恢复 | **REFACTOR** | R2 |
| AR-02 | 播放会话缺失 | 释放不可证明 | **REFACTOR** | R2 |
| AR-03 | `lib/dev/**` | 原型进包 | **REMOVE** | R1 |
| AR-04 | 聚合搜索统计 | 分母混乱 | **FIX** | R1 |
| AR-05 | provider 判定与 `_looksLikeUnsupportedPan` | 双判定 | **REFACTOR** | R2 |
| AR-06 | 订阅身份生成时点 | 冷启动候选为空 | **FIX** | R1 |
| AR-07 | 数据页直调 store | UI 承担业务 | **REFACTOR** | R3 |
| AR-08 | 网盘媒体模型缺失 | 无法承载 headers/expiry | **FIX**（补模型） | R2 |
| AR-09 | 详情页芯片命中 | 真机点不动 | **FIX**（P0） | R0 |
| AR-10 | 收藏无反馈 | 用户不确定 | **FIX** | R1 |
| AR-11 | 16 条基线红 | 掩盖新失败 | **FIX** | R0 |
| AR-12 | 播放入口 `_dispatch(siteKey,'PLAY')` 与 `player()` 双层 | 轻微重复 | **KEEP**（可读性优于合并） | — |

---

## 6. 依赖图与执行顺序

```
R0（阻断性，先做）
  ├─ AR-09 详情页命中（否则真机永远验不了播放）
  └─ AR-11 测试基线（否则回归无法判读）

R1（低风险清理，独立可回滚）
  ├─ AR-03 dev 代码隔离
  ├─ AR-04 搜索统计口径
  ├─ AR-06 订阅身份时点
  └─ AR-10 收藏反馈

R2（播放/网盘主干，需设计）
  ├─ AR-01/AR-02 错误分类 + 会话（先设计后改）
  ├─ AR-05 provider 判定合并
  └─ AR-08 网盘媒体模型 → 之后才谈 Quark resolver

R3（数据层收敛）
  └─ AR-07 DataHubController
```

**禁止**：在 R2 设计未评审前动 `player_view.dart` / `catvod_repository.dart` 大结构；R0/R1 每项必须独立提交并可回滚。
