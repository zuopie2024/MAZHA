# 本地数据、持久化与多端同步对标

## 1. MarcoMovie 实现

| 能力 | 证据 |
|------|------|
| 同步协议 | `CloudSync.java:37` 注释 `Cross-device cloud (WebDAV) and LAN peer-to-peer synchronization engine (marco-movie-sync ...)`；`SCHEMA = "marco-movie-sync"`（:46）、`DEFAULT_FILE = "marco-movie-sync.json"`（:48） |
| 删除墓碑 | `MAX_TOMBSTONES = 300`（:49）、`readTombstonesJson()`（:80）、同步入参含 `tombstonesJson`（:85）、`localTomb` 合并（:285-297） |
| WebDAV 同步 | `syncWebdav(rawUrl, username, pass, merger)`（:240） |
| 订阅公开项同步 | `CloudSync.java:320` 注释：`Public subscription item synchronized across devices in marco-movie-sync v2` |
| 局域网点对点 | `ConfigTransferServer`（配置推送，二维码配对）+ README「同一局域网点对点双向免云盘直连同步」 |
| 历史/收藏 | `WatchHistory.java`、`Favorites.java`、`FavoritesScreen` |
| 私密隔离 | `PrivacySpace.java`、`PrivacyPin.java`（独立私密空间 + PIN） |
| 备份 | README：跨端互通 `marco-movie-backup` 备份文件 |
| 缓存/续播 | `DetailCache`、`VideoSkipStore`、`Prefs` |

## 2. MAZHA 现状

| 能力 | MAZHA | 状态 |
|------|-------|------|
| 观看历史 | `lib/providers/history_providers.dart`（`WatchRecord`，B2 增加 `sourceKey` 归属） | **已具备**（本地） |
| 历史按源过滤 | `lib/providers/history_scope.dart`（`visibleWatchHistoryProvider`，canonical 全局唯一 + 字段匹配） | **已具备**（B2 新增） |
| 收藏 | 与历史同源（记录 flag） | **部分** |
| 删除墓碑 | 无（`grep tombstone` = 0） | **缺失** |
| 多端同步 | 无 CloudSync（仅 2 处注释性命中） | **缺失** |
| 备份/恢复 | 订阅配置可导出？未系统化 | **缺失** |
| 私密空间 | 无 | **缺失** |
| 凭据排除 | `secure_store` 独立键，未纳入任何同步 | **已具备（因为不同步）** |

## 3. 差距与风险

- **P0（数据正确性）**：MAZHA 目前无删除墓碑 → 若将来做同步，删除会被对端「复活」。引入同步前必须先有墓碑模型。
- **P1**：`sourceKey` 归属已就位，可支撑「按源过滤 + 跨设备合并」；但**旧记录 sourceKey 为空**，合并时须按 `siteKey ∈ 源站点集` 判定（已实现）。
- **P1**：WebDAV 同步可直接落地（用户自备坚果云/NAS），不需要服务端；协议自研，参考 v2 的**字段集合**而非代码。
- **不做**：局域网 P2P（成本高、收益低，且与 MAZHA 手机为主的使用形态不匹配）。

## 4. 明确警告

MarcoMovie 的同步把「观看历史 + 收藏 + 删除墓碑 + 可选公开订阅」放在同一 JSON 里；MAZHA 若实现，必须：
1. 凭据（`aliyun.session.v1` 等 Keystore 键）**永不进入**同步载荷；
2. 订阅源 URL 属于用户隐私，默认不同步，需显式勾选；
3. 冲突合并按 `(sourceKey, siteKey, vodId, flag, episodeUrl)` 五元组，不做标题合并。
