# 阶段 D 数据与同步报告

> 基线 `e3cf397`（阶段 C 冻结）。本阶段全部改动只落在 `lib/data/**`（新）、`lib/ui/data/**`（新）、
> `lib/main.dart`、`lib/ui/mine/mine_view.dart`（3 行入口），未触碰播放器、代理、扫码 Drawer、主题与导航。

## 0. 状态总表

| 原子任务 | 代码 | 单测 | 集成 | 真机 | 结论 |
|---|---|---|---|---|---|
| D0 数据身份 + A4-MIGRATION | 完成 | 17 passed（十场景 + QR 七例） | — | **BLOCKED（设备锁屏）** | **PARTIAL** |
| C1 收藏 | 完成 | 5 passed | — | **BLOCKED（设备锁屏）** | **PARTIAL** |
| C2 整包导出导入 | 完成 | 8 passed | — | **BLOCKED（设备锁屏）** | **PARTIAL** |
| C3 本地墓碑 | 完成 | 3 passed | — | **BLOCKED（设备锁屏）** | **PARTIAL** |
| D1 WebDAV 同步 | 完成 | 10 + 13 passed | 无真实服务 | 未测 | **PARTIAL**（服务端只到单测/假服务器） |
| D2 去抖 / 重试 / 断点 | 完成 | 去抖与重试各 1 组 | — | 未测 | **PARTIAL** |
| E1 QR Provider | 接口 + 夸克实现 + 阿里 webView 适配 | 7 passed | — | 未测 | **PARTIAL** |
| E2 UC / 百度接入 | 未开始 | — | — | — | **BLOCKED**（无真实授权） |

**真机一律 BLOCKED 的原因**：APK 2055 装机后设备进入锁屏（`mCurrentFocus=null` → `NotificationShade`），
`KEYCODE_WAKEUP`、`keyevent 82`、`wm dismiss-keyguard`、上滑均未解开，环境里没有该设备的 PIN/图案。
按阶段 C 定的纪律，**不拿单测当真机**、不写未观测到的 PASS，所以 UI 相关项全部标 BLOCKED。

## 1. D0 数据身份与 A4-MIGRATION

规则文档：`docs/MAZHA_PHASE_D_DATA_IDENTITY_SPEC.md`（先写规则、再写代码，符合任务书要求）。

身份形态 `kind:scope:local`：

* 观看记录 / 收藏：`watch:<siteKey>:<vodId>` / `favorite:<siteKey>:<vodId>`（同片多源 = 多身份，不合并）
* 网盘文件：`pan:<provider>:<fid>`（provider 进作用域，防同名 fid 串台）
* 订阅：`subscription:<normalizedUrl>:`（归一化：小写 scheme/host、去 fragment、去尾 `/`）
* 单文件站源：`singleFile:<url>:`；设置：`setting:<key>:`

迁移判定（`lib/data/watch_migration.dart`）：`alreadyOk` / `fill` / `rebind` / `ambiguous` / `unmatched`。
**只按 `siteKey` 匹配，不按片名**；`ambiguous` 与 `unmatched` 一律不写数据；`apply` 只动
`origin`/`originPrev`/`rev`，记录数、`key`、片名不变；计划阶段不动版本号，重复迁移第二次 `changed=false`。

十场景验收全部由 `test/watch_migration_and_qr_test.dart` 断言（见规范文档 §4 表）。

## 2. C1 收藏

`lib/data/favorites.dart`：`Favorite{identity,siteKey,vodId,vodName,vodPic,sourceKey,origin,createdAt,updatedAt,rev}`
—— 稳定身份 + 创建/修改时间 + `rev` 版本位，`sourceKey/origin` 保留来源与地址溯源。

* 重复收藏：`toggle` 幂等（同身份只留一条）
* 同名不同源：`favorite:<siteKey>:<vodId>` 天然不同身份，不误并
* 删订阅后收藏不丢：收藏只存 `sourceKey/origin` 文本，不依赖订阅存在
* 源地址变化仍可追溯：`rebindOrigin()` 只改 `origin`/`sourceKey` 与 `rev`，**不动身份**
* 删除：`remove()` **先写墓碑再删视图**（顺序写死，避免同步时被远端旧数据复活）

UI：`lib/ui/data/data_hub_view.dart` 的收藏卡片（列表 + 删除 + 空态「还没有收藏」），
M3 Expressive 容器（`AppCorner.lg`、`AppTextStyle`、`GlyphIcon`），入口在「我的 → 数据与同步」。

## 3. C2 整包导出导入

`lib/data/backup_package.dart` + `backup_service.dart`。

* 导出内容：订阅地址与当前源、单文件站源、收藏、观看记录（含进度）、外观与播放设置、墓碑、
  迁移与同步元数据（`data_migration.v1`、`sync_device_id.v1`）
* **不导出**（写死在 `excludedSections`）：`quark_cookie`、`aliyun.session.v1`、`aliyun.oauth.v1`、
  `webdav.password`、`keystore.private` —— 单测断言 `data` 区里不出现这些键（`excluded` 清单本身含
  这些字符串，所以断言只看 `data`）
* 完整性：`format=mazha.backup` + `version=1` + 键排序规范化后的 sha256 `checksum`；篡改任一字节即 `checksumMismatch`
* 失败不改原数据：`importPackage` 先写 `<key>.importing` 临时键，全部写成功才逐键换正式值，
  异常则删临时键并返回 `rolledBack`
* 预览：`added / updated / skipped / conflicts / removedByTombstone / hasTombstones / versionCompatible`
* 冲突规则：墓碑优先（被删条目不会被旧包复活）→ `rev` 大者胜 → 同 `rev` 且内容不同记 `conflicts`（不自动覆盖）
* 重复导入不产重复：身份去重（`Favorite.identity` / `WatchRecord.key`）；订阅按归一化 URL 取并集，当前源保本地

## 4. C3 本地墓碑

`lib/data/tombstones.dart`。字段：`identity/kind/deletedAt/deviceId/rev/confirmedBy/synced`。

* 删除先记墓碑再改视图（`FavoritesStore.remove` / `DataHubView` 删除路径）
* 合并：`Tombstone.merge` 取 `rev` 大者、`confirmedBy` 取并集 → **优先级不靠本地时钟**（`deletedAt` 只做展示）
* 旧数据不复活：`BackupMerge.preview/merge` 先按墓碑裁掉再比 `rev`
* 清理：`purgeConfirmed(activeDevices)` 要求「所有参与设备都确认」且 `activeDevices.length > 1`；
  单设备上传成功不算 —— 单测 `清理需要全部设备确认` 覆盖
* 审计信息：`deletedAt`、`deviceId`、`confirmedBy`、`synced` 全部随墓碑持久化并进导出包

八场景中的「离线删除 / 重复删除 / 改删并发 / 旧备份导入 / 未确认重启」由单测覆盖；
「清理后旧设备上线」需要真实两设备，当前只有等效目录副本的语义测试 → 标 PARTIAL。

## 5. D1 WebDAV 同步

`lib/data/webdav_client.dart` + `sync_engine.dart`。

* 客户端：PROPFIND `depth:0` 取 `getetag`/`getcontentlength`、MKCOL（405 视为已存在）、GET、PUT（`If-Match`）
* 分类：`network/auth/notFound/conflict/server/invalid`，只有 `network`/`server` 可重试
* 决策（`SyncPlanner.decide`）：远端空 → `upload`；校验和相同 → `noop`；有墓碑 → `merge`；
  `rev` 比大小 → `download` / `upload`；其余 `merge`。**没有任何「最后写入覆盖」分支**
* 旧数据不覆盖墓碑：下载远端 → `decode` → 合并时先按墓碑裁
* 远端损坏：`decode` 失败 → `corruptRemote`，**绝不上传本地覆盖远端**（单测断言 PUT 次数为 0）
* 密码：`WebdavCredentialStore` 走 `SecureKeyValueStore`（Android Keystore），不进导出包、不进日志
* 冲突检测：`upload(ifMatch: etag)`，412 → `conflict`（不重试）

**限制（必须如实说）**：环境里没有可用的真实 WebDAV 服务，验证只到「假 Dio 适配器 + 端到端内存 prefs」；
七类冲突中的「长期离线后上线」「一删一改」「两端同删」只有决策级单测，**没有真实服务端证据**。

## 6. D2 去抖 / 重试 / 断点

* 去抖：`SyncDebouncer(window: 3s)` —— 3 次变更只执行 1 次（单测）；`dispose()` 后 `schedule()` 不再执行（取消不复活）
* 重试：`SyncRetrier(maxAttempts: 3, baseDelay: 1s)`，退避 `baseDelay × attempt`；`auth`/`conflict` 立即抛（不重试）
* 断点/恢复：`SyncEngine.run()` 每次都重新 `stat()` 取远端 `etag` 再决定上传或下载 —— **不续写旧偏移**
* 未做：真实断网重连与进程重启后的恢复（设备锁屏 + 无真实服务）→ 标 PARTIAL

## 7. E1 QR Provider 接口

`lib/data/pan_qr_provider.dart`：

```dart
abstract class PanQrProvider {
  String get id; String get label; PanQrCapability get capability;
  Future<PanQrChallenge> request();
  Future<PanQrUpdate> poll(PanQrChallenge challenge);
  Future<void> cancel(PanQrChallenge challenge);
  Future<bool> hasCredential();
  Future<void> signOut();
}
```

* 夸克：`capability=nativeQr`，`waiting→pending`、`scanned→scanned`、`confirmed→exchangeTicket→saveCredential→authorized`、
  `expired`/`failed` 如实透传；`cancel` 后 `poll` 立刻返回 `cancelled` 且**不发网络请求**（单测断言 `pollCount==0`）
* 阿里：`capability=webView`，`webLoginUri=https://passport.aliyundrive.com/mini_login.htm`，
  **不伪造原生二维码**（`hasNativePayload=false`），只按安全存储里是否有凭据回答 `authorized/pending`
* 现有夸克扫码 Drawer（`lib/ui/pan/pan_qr_login_*`）**一行未改**；把阿里接到同一容器需要改保护文件，
  按任务书要求：先出设计说明、停下等人工审阅 → 本轮未做，UI 层仍是「夸克原生 + 阿里网页」

## 8. E2 UC / 百度

**BLOCKED，未开始**。原因：两家都需要真实账号扫码/短信授权才能拿到可播放的媒体地址，
本轮既没有可用账号，也不允许用固定测试 URL 冒充 CDN；按任务书「无真实授权与真实媒体地址只能标
BLOCKED/PARTIAL，不得 UI 显示已支持」，因此代码与 UI 都没有宣称支持这两家。

## 9. 测试与静态检查

| 项 | 结果 |
|---|---|
| `flutter test`（全量） | **725 passed / 16 failed**（16 条与 `092cebb` 基线同源：app_smoke、l10n_coverage、player_tracks、source_health_e2e 4、source_health_persistence 3、source_health 4、vertical_dock_geometry 2） |
| 新增测试 | 21（身份/收藏/墓碑/整包）+ 10（WebDAV）+ 13（同步/去抖）+ 17（迁移/QR）+ 1（入口组件）= **62 passed** |
| `flutter analyze lib --no-pub` | **0 error / 245 issues**（阶段 C 为 246，净减 1） |
| `lib/data`、`lib/ui/data` 单独 analyze | No issues found |

## 10. APK 与设备

| 项 | 值 |
|---|---|
| versionCode | 2055 |
| 大小 | 18,757,504 B |
| SHA256 | `6AE6FBA0D5F956776E374A4B9F207698D4F7945F4FA705B24F8A7BE928A8F4BB` |
| 安装时间 | 2026-11-19 13:50:27 |
| 设备 | SM_W9025（`RFCX61NMQQM`） |
| 真机验收 | **BLOCKED**：装机后设备锁屏，无解锁凭据 |

## 11. 未完成 / 需要环境

1. **设备解锁**：`我的 → 数据与同步` 的四个卡片、收藏增删与重启保持、导出文件落盘、迁移预览与结果、
   写入后的 `data_migration.v1` 都需要解锁后才能取证。
2. **真实 WebDAV 服务**：七类冲突里的服务端情形（一删一改、两端同删、长期离线后上线）需要一台
   可写 WebDAV（Nextcloud / 坚果云均可）。
3. **两家新网盘授权**：UC / 百度需要真实账号，否则只能停在 BLOCKED。
4. `ambiguous` / `unmatched` 的逐行人工确认 UI 未做（当前只给计数）。
