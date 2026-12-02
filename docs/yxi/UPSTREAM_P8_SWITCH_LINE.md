# P8 线路恢复：失败卡上补出「换一条线路」

## 1. 现场

真机（APK 2312，本地夹具给同一作品两条线路 `自检线路A$$$自检线路B`，两条都是不存在的
`http://127.0.0.1:8899/media/a*.m3u8`，必然失败）：

- 播放页顶栏写 `第1集 · 自检线路A`；
- 画面中央的失败卡：「播放失败 / 源站没能提供可播放的视频流，**换一条线路试试** /
  诊断：Video player had error iy: Source error」；
- 按钮只有 **重新解析** 与 **重试** —— 文案让用户换线路，界面上却没有这个入口。

日志（同一时刻）：

```
SOURCE_03_C js.play site=demo_js parse=0 url.host=127.0.0.1 header=1 fetches=4
SOURCE_03_D recover kind=unknown action=askUser auto=false flag=自检线路A fails=1 next=自检线路B reason=无法归类的失败，不编造原因
```

`RecoveryPlanner().plan(...)` 在 `unknown` / 解码器错误 / 预算用尽 / 用户手动钉住线路时
返回 `RecoveryAction.askUser`——这是**正确的**（不编造原因、不自动乱跳），但「交给用户」
的那一步缺一个可点的动作。上游 FongMi 的 `VodPlaybackController`
（`C:\pt\up\TV\app\src\main\java\com\fongmi\android\tv\playback\vod\VodPlaybackController.java`）
用 `VodFallbackPolicy` + `SourceReliabilityStore` 做多源回退；整套策略太大，本轮只补**手动入口**。

## 2. 落地

### 2.1 纯函数：`lib/ui/player/controller/next_line.dart`

```dart
EpisodeGroup? nextEpisodeGroup(List<EpisodeGroup> groups, {required String currentFlag});
Episode? episodeInGroupAt(EpisodeGroup group, {required String episodeName, int? currentIndex});
```

- 少于 2 条线路、或除当前线路外没有非空线路 → `null`；当前 `flag` 不在列表时从第 1 条开始；
- 集对齐：先按集名精确匹配，再按当前集下标，越界退回第 1 集；**不按 URL 猜**（换线路后 URL 必然不同）。

### 2.2 失败卡上的第三个动作

- `lib/ui/player/widgets/player_error_view.dart`：新增 `tertiaryActionLabel` / `onTertiaryAction`，
  排在「重新解析 / 重试」前面；三个动作任一存在就渲染。
- 两处渲染路径都要传（**这是本轮的关键坑**）：
  - `lib/ui/player/widgets/player_stage.dart`（舞台层 `_stageStack`，L1196 起的 `PlayerErrorView`）；
  - `lib/ui/player/widgets/player_status_overlay.dart`（`PlayerStatusOverlay` 的 `PlayerPhase.failed` 分支）
    + `lib/ui/player/layouts/player_portrait_layout.dart` / `player_landscape_layout.dart` 透传。
- `lib/ui/player/player_view.dart`：

```dart
bool get _hasOtherLine => nextEpisodeGroup(
      widget.vod?.episodeGroups ?? const <EpisodeGroup>[],
      currentFlag: _flag,
    ) != null;

void _switchToNextLine() { ... _manualFlag = null; _switchTo(target.flag, episode, manual: true);
  sourceLog('SOURCE_03_D line.manual from=$_flag to=${target.flag} ep=${episode.name}'); }
```

`PlayerStage(... onSwitchLine: _hasOtherLine ? _switchToNextLine : null ...)`。

## 3. 为什么第一版在真机上没生效（排查记录）

APK 2312 的失败卡仍然只有两个按钮，而日志里 `next=自检线路B` 明明存在。
排查顺序与结论：

1. 确认改动真的进了包：`player_view.dart` 改于 00:10:58，`app-release.apk` 构建于 00:20:56 → 在包里；
2. 确认只有一个 `PlayerStage` 构造点：`grep onSwitchLine` 只有 `player_view.dart:958` 一处传入，
   `player_stage.dart:1204` 一处使用 → 接线没断；
3. 加临时日志（APK 2313）：

```
SOURCE_03_D switchline.probe groups=2 flag=自检线路A hasOther=true next=自检线路B
```

`hasOther=true` 却没按钮 → **按钮不在那条渲染路径上**。竖屏播放页的失败卡由
`PlayerStatusOverlay` 渲染（`player_portrait_layout.dart:356` 构造），它当时只接了
`onRetry` / `onReparse`，舞台层那份改动在真机上根本没被用到。

4. 补 `PlayerStatusOverlay` + 两个布局的透传 → APK 2314 真机出按钮。

**教训**：同一个失败态在仓库里有两套渲染实现（舞台层 / 状态层），
只改「看起来是那个」的一处，widget 测试全绿、真机毫无变化。改动这类共享状态要
`grep` 一遍同类 widget 的构造点，再用一次临时日志确认**实际**走的是哪条。

## 4. 验证

| 用例 | 结果 |
|---|---|
| `test/p8_next_line_test.dart`（nextEpisodeGroup 循环 / 单线路 / 空线路；episodeInGroupAt 名称、下标、越界） | 8 passed |
| `test/p8_error_switch_line_test.dart`（`PlayerErrorView` 三动作、无 `onSwitchLine` 时不渲染；**`PlayerStatusOverlay` 失败态三动作、回调只触发自己**） | 4 passed |
| `flutter analyze lib --no-pub` | 0 error |

真机（APK **2315** `40,135,840 B` / `SHA256 9FE2C560B2F5438E20DB46F398E9CCC5965C1BADDCE9047E22E4FC1B720E5741`，
订阅指向本地夹具、`adb reverse tcp:8899` 已建立）：

| 步骤 | 结果 |
|---|---|
| 播放 `自检片 A` 第 1 集（线路 A 必然失败） | 失败卡出现 **换一条线路 / 重新解析 / 重试** 三个动作（`p8_6_error_three_actions_2315.png`） |
| 点「换一条线路」 | 顶栏变 `第1集 · 自检线路B`，日志 `line.manual from=自检线路A to=自检线路B ep=第1集`（`p8_7`、`p8_8`） |
| 在 B 上再点一次 | 回到 `自检线路A`，集号仍是第 1 集（A→B→A 可循环） |
| 线路 B 也失败时 | `recover … flag=自检线路B fails=1 next=- reason=恢复窗口（20 秒）已过，停止自动恢复` —— 自动恢复按预算停手，但手动入口仍在（两条都试过之后仍可来回切） |

修前对照 `p8_5_error_missing_switch_line_2312.png`；日志 `p8_8_line_manual_log_2315.txt`。

## 5. 结论

- **PASS**：失败卡上有「换一条线路」，能真切到另一条线、集号按集名/下标对齐（保持第 1 集），A↔B 可循环；两条线路都不通时不会伪造成功。
- **PARTIAL**：只在本地双线路夹具上验证（真实站源多线路、集数不同的组合未覆盖）；自动恢复仍按 `RecoveryPlanner` 预算停手，没有移植上游 `SourceReliabilityStore` 的线路可靠性打分。
- **NOT TESTED**：观看记录里「换线路后进度是否跟着走」（本轮只看集号对齐）。

## 6. 2026-12-03 追加：横屏 B 态也验证过了

上一节把「折叠横屏 B 态」列为 NOT TESTED。本轮补上：横屏全屏（`2160×1856`，竖屏点右下全屏键进入）
时失败卡同样渲染 **换一条线路 / 重新解析 / 重试**，点击后日志
`2026-12-03T01:03:40.915055 SOURCE_03_D line.manual from=自检线路A to=自检线路B ep=第1集`，
界面回到竖屏并显示 `第1集 · 自检线路B`。

- 证据：`p8_9_error_three_actions_landscape_2315.png`（横屏卡三动作）、
  `p8_10_line_switched_from_landscape_2315.png`（切换后 `自检线路B`）、
  `p8_11_landscape_switch_log_2315.txt`（`line.manual` 原文）。
- 机制：横屏走 `_cinematicStage → PlayerLandscapeLayout`，它把 `onSwitchLine` 透传给同一个
  `PlayerStatusOverlay`；因此两条渲染路径（竖屏 `PlayerPortraitLayout` / 横屏 `PlayerLandscapeLayout`）
  共用一份失败卡，不会再出现「一处改了、另一处没改」。
- APK 仍是 **2315**（`40,135,840 B` / `9FE2C560B2F5438E20DB46F398E9CCC5965C1BADDCE9047E22E4FC1B720E5741`），
  本轮只补取证，没有改动代码。

## 7. 2026-12-03 追加：直播失败不再叫人「换一条线路」

同一轮真机顺带发现：一个打不开的直播频道（`睛彩广场舞`）失败卡写着
「源站没能提供可播放的视频流，**换一条线路试试**」，但直播既没有线路、
也没有换源入口 —— 文案在指一条不存在的路。

- 修法：`lib/ui/player/controller/playback_error_text.dart` 的
  `describePlaybackError(String raw, {bool live = false})` 增 `live` 参数，
  六处「…换一条线路试试」改为 `${_retryHint(live: live)}`：
  `live` 为真给「换个频道或稍后再试」，否则仍是「换一条线路试试」。
- 透传链：`PlayerErrorView.live` → `player_stage.dart`（舞台层，`live: widget.isLive`）
  → `PlayerStatusOverlay.isLive` → `player_portrait_layout.dart` / `player_landscape_layout.dart`（`isLive: isLive`）。
- 测试 `test/p8_live_error_hint_test.dart` **4 passed**（点播保留原句、直播改写、404 分支也改、
  状态层渲染出「换个频道」且没有「换一条线路」）。
- 真机（APK **2316** `40,136,572 B` / `SHA256 484AD5BDAEA98CE1453ACFE3E55BEA3ADB4D2BEC744764387A4748E266381D1E`）：

| 现场 | 结果 |
|---|---|
| 晴彩频道 → 晴彩广场舞（打不开） | 失败卡写「源站没能提供可播放的视频流，**换个频道或稍后再试**」，只有 重新解析 / 重试；没有「换一条线路」（直播没有线路） |
| 日志 | `SOURCE_03_D recover kind=unknown action=askUser auto=false flag=睛彩频道 fails=1 next=-` |

  证据 `p8_12_live_error_hint_2316.png`、`p8_13_live_recover_log_2316.txt`。
- **PASS**：点播与直播的失败文案分开，直播不再指向不存在的「换线路」入口。
- **PARTIAL**：直播失败目前仍只有「重试 / 重新解析」，没有「换下一个频道」这类跨频道跳转（要动频道列表状态，另立一片）。

## 8. 2026-12-03 追加：直播失败给「下一个频道」真入口

§7 留的 PARTIAL（直播失败只有重试/重新解析）本轮补上：

- `lib/ui/live/live_view.dart`：
  - `_play` 改为 `unawaited(_openPlayer(group, channel, url))`；
  - 新增 `List<LiveChannel> _visibleChannels(LiveGroup group)`（按搜索框 `_filter` 过滤，与界面顺序一致）与
    `LiveChannel? _nextChannelAfter(LiveGroup group, LiveChannel channel)`（按 `name` + `urls.first` 定位，
    **最后一条返回 null，不循环、不编造**）；
  - `Future<void> _openPlayer(...)` 用 `Navigator.push<bool>(MaterialPageRoute<bool>(...))`，
    把 `hasNextChannel: next != null` 交给播放器；播放器返回 `true` 时记
    `LIVE play.next from=… to=… of=…` 并接着播下一个。
- `lib/ui/player/player_view.dart`：增 `final bool hasNextChannel;`（默认 false）；
  舞台调用处加 `onNextChannel: widget.isLive && widget.hasNextChannel ? () => Navigator.of(context).maybePop(true) : null`。
- `player_stage.dart`：增 `onNextChannel`；失败卡第三个动作改成
  `tertiaryActionLabel: onSwitchLine != null ? '换一条线路' : (onNextChannel == null ? null : '下一个频道')`，
  `onTertiaryAction: onSwitchLine ?? onNextChannel`；两处布局传 `onSwitchLine: widget.onSwitchLine ?? widget.onNextChannel`
  与 `switchLineLabel: onSwitchLine != null ? '换一条线路' : '下一个频道'`。
- `player_status_overlay.dart` 与两个布局：新增 `switchLineLabel`（默认「换一条线路」）并透传，
  使同一个第三动作在点播/直播下显示不同文案。
- 测试 `test/p8_next_channel_label_test.dart` **2 passed**（直播显示「下一个频道」且点击只触发它；点播默认仍是「换一条线路」），
  与 `p8_live_error_hint_test.dart`(4)、`p8_error_switch_line_test.dart`(4) 合跑 10 passed。

真机（晴彩频道，8 个频道全部打不开，APK **2318** `40,140,052 B` /
`SHA256 24A74876008D38E11D88D6C2376AB9DADE2C431B2966E8E17D0264E2ECB76750`）：

| 点第几次「下一个频道」 | 日志 | 界面 |
|---|---|---|
| 1 | `from=睛彩广场舞 to=睛彩广场舞`（源 1/2 → 源 2/2） | 播下一个，仍失败，卡上仍有「下一个频道」 |
| 2 | `from=睛彩广场舞 to=睛彩竞技` | 换到竞技 源 1/2 |
| 3 | `from=睛彩竞技 to=睛彩竞技` | 竞技 源 2/2 |
| 4~6 | `→ 睛彩篮球 → 睛彩篮球 → 睛彩青少` | 顺序与列表一致 |
| 7 | `from=睛彩青少 to=睛彩青少`（组内最后一条） | 再失败时 **没有**「下一个频道」，只剩 重新解析 / 重试 |

证据：`p8_14_live_next_channel_button_2318.png`、`p8_15_live_last_channel_no_next_2318.png`、
`p8_16_live_next_channel_log_2318.txt`。

**PASS**：直播失败有真入口，按界面顺序逐个试，走到组内最后一条自动收起（不循环、不伪造成功）。
**PARTIAL**：只有单组内推进（不跨分组）；`晴彩频道` 整组都不通时得连点，没有「跳过已知失败频道」的记忆。
**踩坑**：APK **2317** 打出来按钮仍不出现——`player_stage.dart` 只把 `onSwitchLine` 传给布局，
`onNextChannel` 没往下走；改成 `onSwitchLine ?? onNextChannel` 后 2318 才生效（同上一轮「两套渲染路径」的坑）。


