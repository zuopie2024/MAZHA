# SOURCE-03-C-R1 审计报告：夸克资源身份模型（只读，R1-0 / R1-1）

- 基线：`0444d92`（`main`，工作区 clean）
- 设备：SM-W9025，`RFCX61NMQQM device`
- 本轮只读，未改任何生产代码。

## 一、R1-0 环境

| 项 | 结果 |
| --- | --- |
| HEAD | `0444d92` |
| 分支 | `main` |
| 工作区 | clean（`git status --short` 空） |
| 设备 | 在线 |

## 二、身份流转图（现状）

```
[入口 A：玩偶哥哥详情]
  CatVodRepository.detail → _expandPanShare        lib/catvod/catvod_repository.dart:708
    → QuarkWebApi.shareToken / listShare           同上 :725-727
    → Episode(url: 'quark://<pwdId>/<fid>')        :732 / :749
  PlayerView(siteKey: 站点 key, flag: '轉存原畫#01', episodeId: 上述 url)
    → 历史 key = 玩偶|/voddetail/<id>.html|轉存原畫#01|quark://<pwdId>/<fid>

[入口 B：我的 → 夸克网盘（自有盘）]
  QuarkDriveView._play(f)                          lib/ui/pan/quark_drive_view.dart:127-138
    → PlayerView(siteKey: 'quark', flag: 'own', episodeId: 'quarkown://<fid>')   :130-132
    → 历史 key = quark|quarkown://<fid>|own|quarkown://<fid>
```

同一个夸克文件因此产生**两条互不相干的身份**，且 `siteKey`、`flag`、`vodId`、`episodeUrl` 四个字段全都不同。

## 三、键的组成（两套存储）

| 存储 | 键 | 代码位置 |
| --- | --- | --- |
| 观看历史 | `'$siteKey|$vodId|$flag|$episodeUrl'` | `lib/providers/history_providers.dart:42` |
| 播放位置（续播） | `'${widget.siteKey}|$saveFlag|$saveEpisodeId'` | `lib/ui/player/player_view.dart:201` |

写入侧：

- `player_view.dart:197` `final saveEpisodeId = _episodeId;`
- `player_view.dart:199` `final saveVodId = widget.vod?.vodId ?? _episodeId;` ← 网盘入口没有 `vod`，于是 `vodId` 退化成 URL 本身
- `player_view.dart:279-292` 组 `WatchRecord`
- `player_stage.dart:305-337` 只做 `pos/dur` 变化判断与写入限流；`history.skip reason=pos-zero` 闸门仍在

读取侧（续播）：

- `player_view.dart:262-264` `initialPosition: playbackSettingsProvider.positionOf(savePositionKey)`
- 即续播**只认位置键**，不认 `WatchRecord`；两套键任一不一致都会回 0

## 四、关键结论

### 1. `quarkown://` 无法反推 `pwdId`

原生列目录走 `GET /file?method=list&parent_fid=<fid>`（`QuarkTvAuth.kt` `listDir`），返回字段只有 `fid / file_name / size / isdir / updated_at …`，**没有 `pwd_id`**。

因此任务书里 `provider + shareId + fileId` 的三段式，在「从自有盘进入」这一侧**缺 shareId，且无法凭空补造**。

### 2. `fid` 本身足以唯一标识文件

`fid` 是夸克文件级唯一 ID；`pwdId` 只用于「再次转存/定位分享内文件」，不参与「这是哪个文件」的判定。

所以可用的规范身份是 **`quark:file:<fid>`**（provider + fileId），`pwdId` 作为**可选的来源信息**保存，不进入唯一键。

### 3. 生产端不需要改

`CatVodRepository.player()` 需要 `quark://<pwdId>/<fid>` 才能走转存，`quarkown://<fid>` 才能走自有盘直取。**规范身份只用于历史/位置键，不改变播放入参** —— 这样不触碰已 PASS 的解析、转存、定位逻辑。

### 4. 旧记录兼容

现有库里的旧键（`quark://…`、`quarkown://…` 两套）必须原样可读：

- 读取时先查规范键 `quark:file:<fid>`；
- 未命中再回退旧键（`siteKey|vodId|flag|url` 原样拼）；
- 命中旧键则**原样续播**，并在下一次写入时升级为规范键（渐进式，不批量迁移、不删记录）。

## 五、建议的最小修复方案（待批准，尚未实施）

改动范围（预估 3 个文件、约 40 行）：

1. 新增 `lib/catvod/pan_identity.dart`
   - `String? panFileKey(String url)` → `quark://<pwdId>/<fid>` 与 `quarkown://<fid>` 都返回 `quark:file:<fid>`，非夸克 URL 返回 `null`
2. `lib/ui/player/player_view.dart`
   - `savePositionKey`：若 `saveEpisodeId` 是夸克资源 → 用 `quark|file:<fid>` 作键；否则维持现状
   - `WatchRecord.episodeUrl` 与 `vodId`：写入时用规范身份（`vodId` 保留展示用的 vod 标识，不改 UI 展示）
   - 读取：先规范键、再旧键回退
3. `lib/providers/history_providers.dart`
   - 读取路径增加「规范键 ↔ 旧键」回退查找；`upsert` 保持现有 `pos=0 && dur=0` 兜底不动

明确不做：不改 `_expandPanShare` / `saveSharePlayByFid` / 直链获取；不迁移、不清空历史；不改 `WatchRecord` 的 JSON 结构（只改键的取值方式）。

## 六、验收计划（P1）

同一部影片、同一集、同一文件：

1. 详情页进入 → 播到 ≥60 s → 退出
2. 网盘页进入同一文件 → 期望续播同一进度
3. 回详情页再进 → 期望仍同一进度
4. 冷启动（force-stop）后进详情页 → 期望仍同一进度
5. 历史列表**只应有一条**该集记录（或两条但进度一致、且不再新增第三条）

## 七、需要你确认的三点

1. **规范键是否接受 `quark:file:<fid>`（不含 shareId）**？——因为 `quarkown://` 侧拿不到 `pwdId`，三段式无法落地。
2. 规范键的 `siteKey` 维度：网盘入口当前是 `quark`、详情入口是站点 key（`玩偶`）。建议夸克资源一律用固定 `quark` 维度，否则同一文件仍会分叉。
3. 旧记录**只做读回退、不迁移**是否可以接受（历史列表里可能长期同时存在新旧键）。

按顺序，等你确认后我再做 R1-2（P1 最小修复 + 单测 + 真机 A/B/C/D/E）。
