# Batch 2 收尾：末集边界修复 · 刷新/重新解析 · 错误恢复入口

- 执行日期：2026-11-09
- 任务性质：Batch 2 收尾（不是新功能）
- 执行前基线：`main @ a05f8de`（Batch 2 代码 `4b6262d`、文档 `a05f8de`），工作区 clean，设备 `RFCX61NMQQM` 在线，APK `D943042B…CD12`
- 最终 APK：`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`，16,959,239 B，SHA-256 `05C2E585C44EFF73F66A2F7A5A4B420119DD9FB7A9C443DE95E4FAB1CB8314FA`

## 一、问题根因

### 1. 末集边界（hasNext 在最后一集仍为 true）

巴士动漫的 `vod_play_url` 是**最新在前**（`185#184#…`）的降序列表。`PlaybackSequencer` 直接按列表下标判断前后，于是：

- 当前集 185 位于 `episodes[0]`，`index + 1` 指向 `episodes[1]`（= 184）→ `hasNext=true`，播放结束时日志为 `behavior=playNext ... hasNext=true`；
- 用户看到「下一集」可以点，点下去却回到更老的集。

### 2. 重新解析只刷新了地址，没有重建会话

`_reparse()` 原先只做 `ref.invalidate(playerProvider(query))`。真机日志显示：

```
13:55:07.494873 SOURCE_03_B player.reparse
13:55:07.926778 SOURCE_03_B media.resolve site=Dm84 flag=线路1 parse=1 hdr=0 url.host=hhjx.hhplayer.com url.len=159
（此后没有任何 media3.prepare / media3.ready）
```

即地址重新取了，但 `PlayerStage` 的 key 未变、会话未重建，播放器还挂在旧会话上。

### 3. 页面级错误页缺恢复入口

`player_view.dart` 中 `url.isEmpty` 分支（`该源要求解析器：N` / `这条线路没有直链`）只渲染文案与返回箭头，没有恢复按钮。

## 二、修改文件与范围

| 文件 | 改动 |
| --- | --- |
| `lib/ui/player/controller/playback_sequencer.dart` | 新增 `playOrder()`：用首尾集名开头的序号判断一次方向，把「最新在前」的列表归一化为播放顺序；`indexOf/previousEpisode/nextEpisode` 全部改在播放顺序上定位，边界只看位置 |
| `lib/ui/player/player_view.dart` | `_reparse()` 改为 `await ref.refresh(provider.future)` 后再 `_sessionEpoch++`；新增 `_reparsing` 防连点；新增 `player.reparse ok/failed` 日志；`url.isEmpty` 分支按错误类型给 `重新解析` / `返回换线路` 两个不同入口 |
| `test/playback_sequencer_order_test.dart` | 新增 11 例：升序/降序/01 形式/1,2,10/不连续/特别篇/首末边界/定位失败/线路不存在/无列表 |

未改：`pubspec.yaml`、Media3 依赖与缓冲参数、Quark 授权/转存/直链、`pan_identity.dart`、Batch 1 的音轨/视频轨/音量与错误文案、Fold/W25。

## 三、关键实现

```dart
static List<Episode> playOrder(List<EpisodeGroup> groups, String flag) {
  final List<Episode> episodes = episodesOf(groups, flag);
  if (episodes.length < 2) return episodes;
  final int? first = _leadingNumber(episodes.first.name);
  final int? last = _leadingNumber(episodes.last.name);
  if (first == null || last == null || first <= last) return episodes;
  return List<Episode>.of(episodes.reversed);
}
```

- 序号只用来**判断一次方向**，不参与边界判定；边界完全由归一化后的位置决定（第一项无上一集、最后一项无下一集）。
- 名字没有序号（特别篇 / 花絮）时保持站点原顺序，不猜。
- 当前集不在列表里时返回 null，不退回第一/最后一集。

## 四、单测与静态分析

- `flutter test test/playback_sequencer_order_test.dart test/playback_sequencer_test.dart test/player_more_panel_test.dart test/player_tracks_test.dart test/playback_error_text_test.dart` → **43 / 43 passed，0 failed**。
- `flutter analyze lib` → **169 issues / 0 error**（与 Batch 2 基线一致）。

## 五、真机证据

固定测试源 `🚌巴士 | 动漫 / Dm84`，测试片《全民末日：我！病毒王者》`site=Dm84 vod=5194.html flag=线路1`（185 集，单集约 02:05）。

### 5.1 末集边界（修复后）

```
13:51:53.458561 SOURCE_03_B player.end behavior=stayAtEnd loop=false autoNext=true hasNext=false
```

对照修复前（同日 12:45）：

```
12:45:47.769929 SOURCE_03_B player.end behavior=playNext loop=false autoNext=true hasNext=true
```

面板同步为：`上一集 切到上一集`、`下一集 已是最后一集`（置灰），片段信息区显示 `185 · 线路1 · 已看完`，结束态停在 `播放结束 / 重播`。→ **PASS**

### 5.2 刷新播放

```
13:53:01.588573 SOURCE_03_B player.session.refresh epoch=0
13:53:01.911043 SOURCE_03_B media3.prepare ok host=ltshwy.gtimg.com hdr=0
13:53:01.911118 SOURCE_03_B media3.ready pos=0 dur=125845
```

同一 `vod=5194.html`、同一 `flag=线路1`、同一集（`ep.len=18`），未触发任何授权流程、未新增历史键。→ **PASS**

### 5.3 重新解析

修复前的真机结果（缺陷证据）：`player.reparse` + 新 `media.resolve(url.len=159)` 之后**没有**新的 `media3.prepare`。

修复后已加入 `await ref.refresh(...)` + `_sessionEpoch++` + `player.reparse ok url.len=…` 日志，包已安装；**本轮的修复后真机复测未完成**（设备多次误入其它应用、站点详情页反复超时）。→ **PARTIAL**

### 5.4 页面级错误恢复入口

代码已按错误类型分流：`该源要求解析器：N` → `重新解析`（走真实重取地址 + 重建会话）；`这条线路没有直链` → `返回换线路`（不提供无意义的重试）。真机未复现该页面并点击验证。→ **NOT_TESTED**

## 六、验收矩阵

| 验收项 | 结果 |
| --- | --- |
| 最后一集边界 | **PASS**（`hasNext=false` + 面板「已是最后一集」） |
| 非连续集号边界 | **PASS（单测）**，真机未构造该场景 |
| 刷新播放 | **PASS**（日志：新 prepare + 身份不变） |
| 重新解析 | **PARTIAL**（修复前真机证实缺陷，修复后未复测） |
| 页面级错误恢复 | **NOT_TESTED** |
| 不可恢复错误处理 | **NOT_TESTED** |
| Quark 授权保护 | **NOT_TESTED**（本轮未触碰，`我的 → 夸克网盘` 仍为未登录态） |
| Quark 身份保护 | **NOT_TESTED** |
| Batch 1 回归 | **NOT_TESTED**（相关文件未改动，单测 43/43 覆盖轨道与错误文案） |
| Fold/W25 回归 | **NOT_TESTED** |

## 七、限制与后续

1. 巴士动漫本轮多次出现详情页 30–60 s 骨架屏、站点无响应；期间设备还会被动跳到其它应用，导致多次取证中断。
2. 重新解析的「修复后」复测需要在站点可用时重做一次：期望看到 `player.reparse ok url.len=…` 紧跟新的 `media3.prepare ok`。
3. 页面级错误页的 `重新解析` 按钮复测需要先构造 `content.jx` 非空且解析失败的场景（关网络后点重新解析可稳定复现）。
4. 站源选择不持久，重装 APK 后需重新切到 `Dm84`。

## 八、交付信息

- 代码提交：`fix(player): 末集边界按播放顺序判定；重新解析后重建会话；页面级错误按类型给恢复入口`
- 文档提交：`docs(player): Batch 2 收尾报告`
- 工作区：提交后 clean
