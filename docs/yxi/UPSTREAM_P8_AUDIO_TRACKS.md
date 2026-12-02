# P8 音轨面板：从「点了没反应」到「真读到三条轨、真切换」（APK 2323）

## 1. 现场：点「音轨」没有反应

播放器底部六个胶囊（选集 / 刷新播放 / 音轨 / 清晰度 / HDR / 画面比例），
点「音轨」两次，日志里**一条 `player.tracks open` 都没有**：

```
$ adb logcat | grep 'player.tracks'
（空）
```

而同一时刻 `uiautomator dump` 明明读到了这颗胶囊：

```
音轨  bounds=[326,905][441,994]     中心 (383,949)
选集  bounds=[63,905][179,994]
刷新  bounds=[194,905][310,994]
```

坐标就在我点的地方。于是先怀疑两件事：**像素到回调断了**，或者**点击时序**。

## 2. 先把「像素到回调」钉死（新增单测）

`test/p8j_audio_hud_tap_test.dart` **3 passed**：

| 用例 | 断言 |
| --- | --- |
| 音轨可用（`canSwitchAudio: true`） | 点音轨图标 → `onAction` 收到且仅收到 `PlayerHudActionId.audioTrack` |
| 音轨禁用（`canSwitchAudio: false`） | 点同一位置 → `onAction` **一次都不被调** |
| 同一排点「选集」 | 只收到 `pickEpisode`，不串到音轨 |

写测试踩到的两个坑（都记下来，避免后人重踩）：

- `PlayerHudBar` 是 `part of '../player_view.dart'` 的 part 文件，
  测试必须 `import 'package:m3_catvod/ui/player/player_view.dart';`，直接 import 那个 part 会
  报一堆 `The method 'SizedBox' isn't defined for the type 'PlayerHudBar'`；
- `PlayerTokens` 在 `lib/ui/player/player_theme.dart`（不是 `tokens/player_tokens.dart`）；
- 仓库里 `InkWell` 来自 `package:material_ui/material_ui.dart`，
  测试用 `flutter/material.dart` 的 `Scaffold` 会因为「No Material widget found」整片红；
  要用 `material_ui` 的 `MaterialApp` + 显式 `Material(type: MaterialType.transparency)`。

结论：**可用项一定调到，禁用项一定调不到** —— 问题只能出在点击时序。

## 3. 真机复验：把「显示控制层」和「点胶囊」压进同一次输入

之前失败的动作是分两步做（先点画面让控制层出来，等 2 秒，再点胶囊），
中间控制层按自动隐藏计时器收起来了，第二下点就成了「把控制层重新点出来」。

改成一条命令内连打：

```
adb shell "input touchscreen tap 900 400; sleep 0.4; input touchscreen tap 383 949"
```

面板立刻出来了，日志也齐了：

```
SOURCE_03_B player.tracks open hasController=true kind=audio
SOURCE_03_B player.tracks kind=audio count=3 supported=true error=
SOURCE_03_B player.tracks.select kind=audio id.len=3 ok=true err=
```

面板里是**内核读到的三条真实音轨**（不是我们编的列表）：

| 轨道 | 语言 | 声道 | 编码 | 状态 |
| --- | --- | --- | --- | --- |
| English | en | 立体声 | mp4a.40.2 | 选中（切换后） |
| English | en | 6 声道 | ac-3 | 原默认 |
| English | en | 6 声道 | ec-3 | 未选 |

点第一条 → 圆点移到第一条、AC-3 落选，`player.tracks.select … ok=true`。
证据：`p8_17_audio_track_panel_2323.png`、`p8_18_audio_track_selected_2323.png`、
`p8_19_audio_track_log_2323.txt`。

## 4. 字幕：这里是真限制，不粉饰

同一面板底部写的是：

> 字幕：未加载（设置 → 播放设置 → 自动取字幕，可填外文检索词）

也就是说**内嵌字幕轨没有被列出来**：`video_player` 这条链路只暴露音轨，
HLS master 里的 `SUBTITLES` 组拿不到；我们只能走「外部字幕检索 + 下载挂载」那条路。
这不是「点了没反应」，是内核能力边界，因此保持如实显示，不做假开关。

## 5. 结论

- **PASS**：音轨入口可用 → 面板列出内核真实轨道（3 条、带语言/声道/编码）→ 选择后真的切换（`ok=true`）、选中态跟随。
- **PASS（回归）**：禁用态不响应点击（单测钉死），不为不可用能力造反馈。
- **PARTIAL**：控制层自动隐藏期间点胶囊会被当成「唤出控制层」——面板不会开；本轮通过「同一次输入内连点」验证了功能本身，但用户仍可能遇到这一下点空，属于交互细节，未改隐藏时长。
- **PARTIAL**：内嵌字幕轨未列出（`video_player` 不暴露），只支持外部字幕检索与手动挂载。
- **NOT TESTED**：横屏全屏下的音轨面板（布局另一套）；切换音轨后长时间播放的稳定性。
