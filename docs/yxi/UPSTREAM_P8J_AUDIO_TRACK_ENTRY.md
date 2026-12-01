# P8j：音轨切换入口接通（HUD 第三项从死按钮变成真入口）

## 1. 问题（真机可复现）

播放页 HUD 固定六项：选集 / 刷新播放 / **音轨** / 清晰度 / HDR / 画面比例。
其中「音轨」写死 `enabled: false` + `disabledReason: '切换能力待 B3'`，点了只有 tooltip。

但能力其实早就在仓库里：

- `lib/ui/player/controller/player_tracks.dart` 里 `readPlayerTracks(controller, format:)`、
  `selectAudioTrackById(controller, id, {format})`、`selectVideoTrackById(...)` 都是真接口
  （底层是 `video_player` 的 `getAudioTracks()/selectAudioTrack()`）；
- `lib/ui/player/panels/player_track_panel.dart` 的 `PlayerTrackSheet` 是完整面板，
  读真实轨道、点选即切换、失败把原因显示在列表下方；
- 但它 **没有任何调用点** —— 面板存在、模型存在、入口不存在。

所以这一片不是「移植新实现」，是把已有空壳接上：MAZHA 的轨道模型属早期 Batch1 移植成果，
上游 MisaTV 走 ExoPlayer 原生 TrackSelector，两边语义一致（读真实轨道 → 点选切轨），
本片只做入口与状态接线，不改轨道层。

## 2. 改动

### 2.1 `lib/ui/player/controller/player_hud_actions.dart`

```dart
List<PlayerHudAction> buildPlayerHudActions({
  required bool canPickEpisode,
  required bool canRefresh,
  bool canSwitchAudio = false,   // 新增
  String? audioLabel,
  String? qualityLabel,
  String aspectLabel = '适应',
})
```

音轨项：

```dart
PlayerHudAction(
  id: PlayerHudActionId.audioTrack,
  label: audio,
  enabled: canSwitchAudio,
  disabledReason: canSwitchAudio ? null : kHudReasonAwaitB3,
),
```

默认值仍是 `false`：不传就等于旧行为（恒禁用带原因），不给任何调用方意外。

### 2.2 两个布局

`player_portrait_layout.dart` / `player_landscape_layout.dart` 各加

```dart
/// 音轨面板入口（P8j）：为空时 HUD 的「音轨」保持禁用并显示原因。
final VoidCallback? onOpenAudioTracks;
```

`_onHudAction` 里原来三项一起 `break;`，现在拆开：

```dart
case PlayerHudActionId.audioTrack:
  onOpenAudioTracks?.call();
case PlayerHudActionId.quality:
case PlayerHudActionId.hdr:
  break;
```

`buildPlayerHudActions(...)` 传 `canSwitchAudio: onOpenAudioTracks != null`。

### 2.3 `lib/ui/player/widgets/player_stage.dart`

- 两个布局实例各加 `onOpenAudioTracks: _openTracks,`；
- 新增 `_openTracks()`：收控制层 → 推侧面板 → 面板自己读内核真实轨道；
  进面板前打一条 `SOURCE_03_B player.tracks open hasController=…`；
- 新增 `_subtitleStatusSection(context)`：填进 `PlayerTrackSheet.subtitleSection`
  （P8i 预留的挂载点终于接上），只说事实：
  - 有轨道：`字幕：已加载 N 条（按片名从字幕站取一次）`
  - 无轨道：`字幕：未加载（设置 → 播放设置 → 自动取字幕，可填外文检索词）`

## 3. 测试

新建 `test/p8j_audio_track_entry_test.dart`（6 条）：

1. 默认（不传 `canSwitchAudio`）音轨仍禁用并给出原因；
2. 能打开面板时可用且 `disabledReason == null`；
3. 仍恰好 6 条、顺序不变（选集第一，音轨第三）；
4. 清晰度与 HDR 仍禁用 —— 开了音轨不等于把它们一起放开；
5. 全表不变式：可用项不带原因、禁用项必带原因；
6. 图标仍只给画面比例一项。

`test/p8j_audio_track_entry_test.dart` + `test/player_hud_actions_test.dart` 合计
**18 passed**；全量 `flutter test --no-pub` **1370 passed / 18 failed**（18 条为仓库既存失败，
与基线 `C:\pt\p0\base_fail.txt` 同集）；`flutter analyze lib --no-pub` **0 error / 309 issues**。

## 4. 真机取证（SM-W9025 内屏 1856×2160 / 420dpi，APK 2236）

1. 记录页播《山中有只狐》第 7 集（AI 源，可正常起播）；
2. 点画面出控制层 → 点 HUD 第三项（设备坐标 `(371,953)`）；
3. 面板推入：**`音轨 1` · `und · 单声道 · 64 kbps`**，下方一条
   **`字幕：未加载（设置 → 播放设置 → 自动取字幕，可填外文检索词）`**；
4. 设备日志同步出现两行：

```
SOURCE_03_B player.tracks open hasController=true
SOURCE_03_B player.tracks kind=audio count=1 supported=true error=
```

证据：

- `docs/evidence/upstream_p8/p8j_1_audio_track_panel_with_subtitle_status_2236.png`
- `docs/evidence/upstream_p8/p8j_2_tracks_open_log_2236.txt`

## 5. 结论

- **PASS**：HUD 音轨项在真实会话里可点、能打开面板、面板显示内核真实轨道（1 条，
  语言 und / 单声道 / 64 kbps），字幕状态行同时可见；日志与截图互证。
- **PASS**：禁用语义未被破坏（未传 `canSwitchAudio` 时仍是「切换能力待 B3」+ 原因）。
- **PARTIAL**：本次样本只有一条音轨，**没有「两条音轨之间真实切换」的证据**
  （单声道 AI 短剧没有多音轨；需要一部双轨片源才能验证 `selectAudioTrackById` 的选中态变化）。
- **NOT TESTED**：视频轨面板（`audio: false`）仍无入口 —— 与音轨同一套面板，
  但 HUD 没有第二个位置，等「更多」面板给出口再做。
