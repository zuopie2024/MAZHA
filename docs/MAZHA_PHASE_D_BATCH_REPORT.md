# MAZHA 阶段 D 批次报告：收藏入口 · 备份交付 · WebDAV 真实服务 · 墓碑传播 · 设置校验

- 任务来源：用户 m73136「阶段 D 恢复执行指令」（第 5 条五项优先事项）
- 基线：`HEAD=b7e7342`（D-REPAIR-3 末态），阶段 D 仍是 PARTIAL，阶段 E 未启动
- 本轮只做五件事，每件都给「代码 / 单测 / 真机」三态证据；**没有把只有底层或只有 UI 的东西写成完成**

---

## 0. 状态总表

| 项 | 代码 | 单测 | 真机（W25 / SM_W9025） | 判定 |
|---|---|---|---|---|
| A 收藏真实业务入口与身份绑定 | 已接（详情页 appbar） | `favorite_entry_test` 10 passed | 已实测：点星写入 `favorite:sub_mwn83zvk_1:玩偶:/voddetail/130955.html`，数据页显示「收藏 1 条 · 四渡 · 来源 …/m.json · 玩偶」 | **PASS**（截图见 §A） |
| B 备份导出交付与恢复 | 已接（外部目录 + 从文件恢复） | `backup_files_test` 5 passed | 已实测：导出到 `/storage/emulated/0/Android/data/com.m3catvod/files/backups/mazha-backup-1795147557679.json`（10.0 KB），`adb pull` 成功、JSON 校验通过；「从文件恢复」→ 新增 0 / 更新 0 / 跳过 7 / 结果 ok | **PASS** |
| C WebDAV 真实服务 | 已接（含 probe 语义修正） | `webdav_client_test` 12 passed | 已实测（真实 HTTP 服务 + `adb reverse`）：PROPFIND 404 → MKCOL 201 → PROPFIND 404 → PUT 10278 B 201；远端损坏 → `corruptRemote` 且**不上传**；再次同步 → `noop: 两边一致` | **PASS** |
| D 墓碑传播与跨设备防复活 | 已接（`onPeerSeen` → confirm/markSynced/purgeConfirmed） | `tombstone_propagation_test` 5 passed | 单机无法造两台设备 → **未做真机** | **PARTIAL**（真机项 NOT TESTED） |
| E 设置值范围校验（2.12-1） | 已接（`PlaybackPosition.clamp`） | `playback_position_range_test` 7 passed | 依赖真实起播，本轮无起播源 → **未做真机** | **PARTIAL**（真机项 NOT TESTED） |

新增测试合计 **27 条**（10 + 5 + 7 + 5），全绿；业务面 `flutter analyze lib --no-pub` → **245 issues / 0 error**（与阶段 D 基线同数）。

---

## A. 收藏真实业务入口与身份绑定

### 改了什么

- 新增 `lib/data/favorite_scope.dart`：`FavoriteScope{subscriptionId, origin, reason}` + `resolveFavoriteScope({siteKey, records, activeUrl})`
  - 唯一认领 → `unique-subscription`；多认领且命中当前源 → `active-subscription`；多认领无平局 → **不写作用域**（`ambiguous-subscription`）；无认领 → `no-subscription`。
- 新增 `lib/ui/detail/detail_favorite_button.dart`：详情页 appbar 星标按钮
  - 身份一律走 `FavoritesStore.identityOf(siteKey, vodId, subscriptionId)`，**不在 UI 拼身份串**；
  - 已收藏时按钮加一圈强调色描边（只换 tooltip 在真机上等于没有反馈，这是这次真机看出来的）；
  - `ScaffoldMessenger.maybeOf` 取不到时不抛异常（真机上详情页确实没有 ScaffoldMessenger）；
  - 日志：`SOURCE_03_A favorite.toggle site=… vod=… scope=… why=… result=…`。
- `lib/l10n/detail_strings.dart` 追加 5 个七语言键（`detail.favoriteAdd/Remove/Added/AddedUnscoped/Removed`）。
- `lib/ui/detail/unified_detail_view.dart`：`SliverAppBar.actions` 挂按钮（其余布局零改动）。

### 真机证据（2058，2026-11-20 11:44）

```
I/flutter: SOURCE_03_A favorite.toggle site=玩偶 vod=/voddetail/130955.html scope=sub_mwn83zvk_1 why=unique-subscription result=added
I/flutter: SOURCE_03_A favorite.snackbar skipped (no ScaffoldMessenger)
```

数据页（12:00）显示：`收藏 1 条` → `四渡 / 来源 https://cdn.jsdelivr.net/gh/liu673cn/box@main/m.json · 玩偶`。

> 说明：这里的 `sub_mwn83zvk_1` 是旧格式 id（D-REPAIR-3 之前生成的记录，读回继续用）。D-REPAIR-3 之后新建的订阅走 `sub_<uuid v4>`。

### 单测（`test/favorite_entry_test.dart` 10 passed）

作用域 6 例（唯一/当前源/歧义/无认领/空 siteKey/跨订阅同 siteKey 不合并）+ 落库 4 例（带作用域身份落盘并重启仍在、跨订阅同片删一条不影响另一条且墓碑只一条、无作用域退回旧身份、取消后重启不复活）。

---

## B. 备份导出交付与恢复

### 改了什么

- 新增 `lib/data/backup_files.dart`：`BackupFileStore`
  - 目录优先 `getExternalStorageDirectory()/backups`（`/storage/emulated/0/Android/data/<pkg>/files/backups`，`adb pull` 可读），不可用时退化应用私有目录；
  - `write()` 落 `mazha-backup-<ms>.json` 并 flush；`list()` 前缀过滤 + 新文件在前；`read()` 读回全文。
- `lib/ui/data/data_hub_view.dart`
  - `_export()` 改用 `_files.write`，状态行改成 `已导出 <大小> → <路径>（格式 mazha.backup v1，可 adb pull 取走）`；
  - 新增「从文件恢复」：列备份文件 → 选中 → 读回 → `preview` + `importPackage`，结果写 `新增/更新/跳过/冲突/墓碑挡下/含墓碑/版本兼容 | 结果`。

### 真机证据（2059，2026-11-20 12:05–12:06）

```
已导出 10.0 KB → /storage/emulated/0/Android/data/com.m3catvod/files/backups/mazha-backup-1795147557679.json（格式 mazha.backup v1，可 adb pull 取走）
（从文件恢复）新增 0 / 更新 0 / 跳过 7 / 冲突 0 / 墓碑挡下 0 / 含墓碑 否 / 版本兼容 | 结果 ok
```

PC 侧校验（`adb pull` 后）：`format=mazha.backup`、`version=1`、`checksum=0a8c6bb21855c877…`、7 个数据段、`favorites=1`；凭据段不在数据区（`quark_cookie` 等只出现在 `excluded` 名单里）。

> 这一项把阶段 D 补证时只能记 PARTIAL 的「导出到应用私有目录、adb 读不到」补成了 PASS。

### 单测（`test/backup_files_test.dart` 5 passed）

落盘名/大小、列举排序与过滤、导出→落盘→读回→导入闭环（原样导回 `added == 0` 幂等，清空 prefs 后导入能恢复收藏）、损坏文件 `ImportIssue.notJson` 不伪成功、外部目录不可用时退化私有目录。

---

## C. WebDAV 真实服务验证

### 服务端（PC，真实 HTTP）

`C:\pt\p0\dav\dav_server.py`：最小 WebDAV（PROPFIND/MKCOL/PUT/GET/HEAD，Basic 认证，`If-Match` 不匹配回 412），每条请求写 `dav_requests.log`；设备侧用 `adb reverse tcp:18080 tcp:18080` 以 `http://127.0.0.1:18080/dav` 访问。

### 真机实测流水（2059）

```
12:03:xx  PROPFIND /dav/mazha/ -> 404                # 连接测试：目录还没建
12:03:xx  MKCOL    /dav/mazha/ -> 201                # 同步：ensureDirectory
12:03:xx  PROPFIND /dav/mazha/mazha-data.json -> 404
12:03:xx  PUT      /dav/mazha/mazha-data.json bytes=10278 if-match=- -> 201
12:04:xx  MKCOL -> 405 / PROPFIND -> 207 / GET 25 B -> 200     # 远端被写坏
12:04:xx  （无 PUT）                                   # corruptRemote：不上传以免覆盖
12:05:xx  MKCOL -> 405 / PROPFIND -> 404 / PUT 10278 B -> 201  # 删远端后重新上传
12:05:xx  MKCOL -> 405 / PROPFIND -> 207 / GET 10278 B -> 200   # 两边一致
```

界面状态随之变化，全部落在「WebDAV 同步」区块内（不是别处）：

- `corruptRemote: 远端备份无法解析（notJson），本次不上传以免覆盖`
- `noop: 两边一致，无需同步`

### 顺带修掉的语义缺陷

`testConnection()` 原来把「目录 404」直接报成连接失败（真机第一次就给 `连接测试失败：WebdavFailure(notFound, status=404)`，而服务器其实可达、认证也过了）。改成 `probe()`：

- 目录 200/207 → `连接成功：目录已存在`；
- 目录 404 但服务器根可达 → `连接成功：服务器可达，目录待创建（同步时自动建）`；
- 根也 404 → 才报 notFound；401/403 → 认证失败。

`testConnection()` 保留为 `probe().ok`，既有调用与测试不受影响。

### 未覆盖（如实标注）

- **`If-Match` 412 的真机路径没跑成**：要让「本地与远端都变过」才触发上传，本轮用假 etag 试了一次，只走到下载+合并（两端一致 → noop），没有真的发出带失效 etag 的 PUT。412 → `conflict` 目前只有单测与 curl 直连两种证据。
- 未测真实第三方 WebDAV（坚果云/Nextcloud）；本轮验证的是协议层与客户端行为。
- 未做「两端同时改」与「一删一改」的真实双端并发（需要两台设备）。

### 单测（`test/webdav_client_test.dart` 12 passed）

- 原有 10 例保持通过（`testConnection` 仍是 `probe().ok`，行为兼容）；
- 新增 2 例：目录 404 + 服务器根 207 → `ok` 且 `directoryExists=false`；目录与根都 404 → `notFound`。
- 设备上「目录待创建」这条文案没有单独复跑（重新敲三个输入框成本高），按单测结论记录；真机上复跑过的是旧文案 `连接测试失败：WebdavFailure(notFound, status=404)`，截图留在 `docs/evidence/source_p7_phase_d_batch/device_webdav_probe_404_old.png`。

---

## D. 墓碑传播与跨设备防复活

### 改了什么

- 新增 `lib/data/device_registry.dart`：`SyncDevice{id,label,firstSeen,lastSeen,retired}`；`DeviceRegistry`（`sync_devices.v1`，`remember/retire/activeIds`）。
- `SyncEngine` 增 `onPeerSeen(remoteDeviceId, remoteTombstones)`：读到远端整包后把「谁参与过同步、带哪些墓碑」交给上层。
- 数据页 `_syncNow()` 注入该回调：
  - 登记对端 → 对每条远端墓碑 `confirm(identity, peer)` → `markSynced(remoteTombstones)`；
  - `active = peers.activeIds() ∪ {本机}`，>1 台时 `purgeConfirmed(active)`；
  - 日志 `SOURCE_03_A tombstone.propagate peer=… stones=… active=… purged=…`。

### 顺手修掉的一个真 bug（跨设备复活）

`BackupMerge.merge()` 原来只对**远端**条目做墓碑过滤，本地旧条目照样留在合并结果里 —— 也就是「A 删了、B 还留着旧副本，B 导入 A 的包之后旧收藏复活」。现在本地条目同样受墓碑约束：

```dart
for (final item in local)
  if (!tombstoned.contains(item['identity'] as String? ?? ''))
    (item['identity'] as String? ?? ''): item,
```

这是本轮真机/单测之外唯一一处「改动既有语义」的地方，属于任务书要求的「跨设备防复活」，因此单列说明。

### 证据等级

- 单测 `test/tombstone_propagation_test.dart` **5 passed**：设备清单 2 例、清理需所有设备确认 1 例、**两份独立数据副本**的防复活 1 例、同步回调带出对端 id 1 例。
- 真机：**NOT TESTED** —— 需要两台设备（或两台独立 data 副本）同时在线；本机只有一个可用的 `RFCX61NMQQM`。因此本项记 **PARTIAL**。

---

## E. 设置值范围校验（2.12-1 `存在缺陷`）

- `lib/providers/playback_providers.dart`：`PlaybackPosition.clamp(ms, {durationMs})` —— ≤0 归 0；有总时长则截到总时长；无总时长按 12 h 封顶；`savePosition` 在归零时清键（清脏值）。
- `lib/ui/player/player_view.dart`：`onPositionChanged` 传 `durationMs: duration`（**只有这一行**是播放器保护面改动）。
- 单测 `test/playback_position_range_test.dart` **7 passed**（负值/0/超时长/未知时长/正常值/落盘读回/关掉记忆进度）。
- 真机：**NOT TESTED** —— 需要一次真实起播才能产生进度写入；本轮订阅里没有可起播的源（与阶段 C 相同的阻塞原因）。判 **PARTIAL**。

---

## F. 全量与工程状态

- `flutter test`：**810 passed / 16 failed**；16 条与 `092cebb` 基线逐条同源（`app_smoke_test` 1、`l10n_coverage_test` 1、`player_tracks_test` 1、`source_health_e2e_test` 4、`source_health_persistence_test` 3、`source_health_test` 4、`vertical_dock_geometry_test` 2）。
- `flutter analyze lib --no-pub`：**245 issues / 0 error**（与阶段 D 基线同数）。
- APK 序列（供审阅时核对）：

| versionCode | 大小 | SHA256 | 装机时间 |
|---|---|---|---|
| 2057 | 18,810,284 B | `C7037490844CD8A13E41C76EBC14513EC150C92DD118B0FB403A19C06929070D` | 2026-11-20 11:37:11 |
| 2058 | 18,808,528 B | `846213ADCCDD352D6868357465D41934C5D5EBF647BDD7509A5CAC55AAEB5415` | 2026-11-20 11:43:36 |
| 2059 | 18,808,780 B | `C582D56AC21AB111DA134A1597AE92D7AA30DA7CAF712DD5B5A9D7B8F632ED06` | 2026-11-20 11:50:48 |
| 2060 | 18,808,100 B | `DA0A1DA9D0356B35507F14A1456BA29305E09A39B9F8B1A4C5EBF17EEB33C262` | 2026-11-20 12:14:15 |
| **2061（交付）** | **18,810,484 B** | **`FDEBB09E091F01B4C1B349DE94DE0F24DCF69ABB3626E8938052690536C3891C`** | **2026-11-20 12:22:26** |

设备：SM_W9025（`RFCX61NMQQM`），Android 侧 `versionName=0.1.0`，`versionCode` 以 `aapt2 dump badging` 实测为准。

---

## G. 本轮发现的产品缺陷（只记录，未擅自扩大改动）

1. **液态 Dock 的横向命中带吞点击（此前 U1 的真因之一）**
   真机对照：`我的` 页上 `数据与同步` 行在 y≈1040 / y≈1137 连点均无反应，把同一行滚到 y≈717 后**单击即开**；`网盘账号`（y≈813）单击即开。判断为 Dock 覆盖了一段横向带（y∈[≈980, ≈1330]）并截获指针事件，属**产品问题**，不是「自动化点错」。修复需要动 Dock 布局（保护面），本轮未改。
2. **「数据与同步」入口在探针扫站期间不可用**
   页面能弹但整页点击无效（同一时刻连 `外观` 行也点不开）；`logcat` 仍在持续 `PROBE_RECHECK`。探针结束后恢复。
3. **详情页没有 `ScaffoldMessenger`**
   `ScaffoldMessenger.of(context)` 在详情页抛 `Null check operator used on a null value`。已改成 `maybeOf` + 降级日志；但「收藏成功没有 toast」这件事本身还在。
4. **`testConnection` 语义错**（已修，见 §C）。
5. **备份包 `deviceId` 为空**：未写过墓碑的设备导出时 `deviceId` 是空串。不影响导入，但同步侧要靠它区分对端，值得后续补。

## H. 未完成 / 下一轮建议

- D 项、E 项的真机验证（需两台设备 / 需一次真实起播）。
- `If-Match` 412 的真机路径（需要制造「两端都改」的竞态）。
- Dock 命中带与探针期间的输入可用性（保护面，需单独立项）。
- 阶段 E 六项遗留仍为 NOT TESTED，未改写。

---

# 第二批：设备身份 · 墓碑双副本 · WebDAV 冲突 · 备份用户交付 · 缺陷调查（P0–P5）

- 任务来源：用户 m73853「阶段 D 下一批：设备身份、同步冲突与备份交付收口」
- 基线：`HEAD=7b15b7d`（上一批六提交），APK 2061
- 原则同上一批：**只有底层/只有单测不算真机通过**；拿不到就标 BLOCKED / NOT TESTED

## I. 状态总表

| 项 | 代码 | 单测 | 真机（W25） | 判定 |
|---|---|---|---|---|
| P0 稳定设备身份 | 已接（`device.id.v1`，启动即生成，三处同源） | `device_identity_test` 10 passed | 装机 2062 后未单独复验（设备随后进入锁屏） | **PASS**（代码+单测）；真机 NOT TESTED |
| P1 墓碑跨设备正确性 | 已接（导入/同步后重载内存 store） | `tombstone_cross_device_test` 5 passed（两份独立 prefs 副本） | 只有一台设备 → 无法造真实双端 | **PARTIAL**（真实双设备 BLOCKED） |
| P2 WebDAV 真实冲突 | 未改代码（复用上一批 client） | `webdav_conflict_real_http_test` 3 passed（**真实回环 HTTP**，含 412） | 设备侧 412 未复验（锁屏） | **PARTIAL**（单设备真实服务 PASS；双端并发 BLOCKED） |
| P3 备份用户交付（SAF） | 已接（`m3catvod/documents` 通道 + 两个按钮） | `document_export_test` 7 passed | 未复验（锁屏） | **PARTIAL**（代码+单测 PASS；真机 NOT TESTED） |
| P4 进度范围真机项 | 上一批已接 | `playback_position_range_test` 7 passed | 无真实起播源 | **PARTIAL**（保持不变） |
| P5-A 探针期间整页无响应 | 只调查，未改 | 新增回归用例 1 条 | 已复现「点得动」场景 | **NOT REPRODUCED**（假设证伪，见 §5 文档） |
| P5-B Dock 横向命中带 | 只调查，未改 Dock | `navigation_dock_hit_band_test` 1 passed | 已复现「点得动」场景 | **NOT REPRODUCED**（真因是点击落在行缝） |

## J. 本批新增/改动

- 新增 `lib/data/rand_id.dart`（`uuidV4()`，`Random.secure`）、`lib/data/device_identity.dart`（`DeviceIdentity.ensure/peek`、`DeviceIdStore`、`deviceIdProvider`）。
- 改 `lib/data/tombstones.dart`（`deviceId()` 改为 `DeviceIdentity.ensure`）、`lib/data/backup_service.dart`（导出包 `deviceId` 走同一来源）、`lib/main.dart`（启动 `ensure()`）。
- 改 `lib/ui/data/data_hub_view.dart`：`_reloadAfterImport()`（导入/同步后重载收藏/墓碑/历史）、`_exportViaSaf()`、`_importViaSaf()`、`_shortUri()`，备份卡新增「另存到…（系统选择器）」「从系统文件恢复」。
- 新增 Kotlin `android/app/src/main/kotlin/com/m3catvod/DocumentBridge.kt`（SAF `ACTION_CREATE_DOCUMENT` / `ACTION_OPEN_DOCUMENT`）+ `MainActivity.kt` 转接 `onActivityResult`。
- 新增 `lib/data/document_export.dart`（`DocumentExporter`，通道缺席/取消/失败一律 `null`，不伪装成功）。
- 新增测试 26 条：`device_identity_test` 10、`tombstone_cross_device_test` 5、`webdav_conflict_real_http_test` 3、`document_export_test` 7、`navigation_dock_hit_band_test` 1。

## K. 全量与 APK

- `flutter test`：**837 passed / 16 failed**，16 条与 `092cebb` 基线同源（`app_smoke`、`l10n_coverage`、`player_tracks`、`source_health_*` 8、`vertical_dock_geometry` 2 等）。
- `flutter analyze lib --no-pub`：**245 issues / 0 error**（与阶段 D 基线同数）。
- APK **2062**：`18,811,216 B`、SHA256 `FD0F307FC02249C1FE6D9B5502AE41ABB399C94E6D08893012906912FAA327A1`、`versionCode=2062`、装机 `2026-11-20 12:50:38`（SM_W9025 / `RFCX61NMQQM`）。
- 装机后设备进入锁屏（`mWakefulness=Dozing`、`mDreamingLockscreen=true`）。按本批纪律**没有自动解锁、没有盲点**，因此 P0/P3/P2 的设备侧复验一律记 NOT TESTED。

## L. 剩余未完成项（阶段 D 汇总）

1. **P1 真实双设备**：需要第二台设备或用户提供的第二份独立安装环境，才能把「A 删 → B 不复活」从单测升到真机。
2. **P2 真实双端并发**：需要两台设备同时连同一 WebDAV 目录制造 412，本轮只到「真实单设备服务」。
3. **P3 设备侧 SAF**：需要解锁后的设备跑一次「另存到 Download → 从系统文件恢复」。
4. **P4 进度真机项**：需要一条真实可播源（起播 → 退出 → 重进看进度）。
5. **P5 迟延量化**：探针高峰期的输入延迟仍无埋点数据（只有二元观察）。
6. 阶段 E 六项遗留：仍未验证，未改写为 PASS。
