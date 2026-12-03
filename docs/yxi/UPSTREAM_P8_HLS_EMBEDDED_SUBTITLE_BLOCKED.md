# P8 · HLS 内嵌字幕：卡在底层库，不是没写

P8 的表里「HLS 内嵌字幕 / 字幕组」这条长期是 **NOT TESTED**。本轮把它查到底，
结论是 **BLOCKED（架构）**：当前播放内核拿不到「清单里自带字幕轨」这件事本身，
再往上写 UI 也只能是假按钮。

## 1. 证据：我们用的是什么内核

`pubspec.yaml:41` → `video_player: ^2.10.0`，`pubspec.lock` 实际解析 **2.14.1**，
Android 实现 **video_player_android 2.12.2**，平台接口 **video_player_platform_interface 6.9.0**。

这套接口只定义了三条轨道能力：

| 接口文件 | 行 | 内容 |
| --- | --- | --- |
| `video_player_platform_interface.dart` | 140 | `Future<List<VideoAudioTrack>> getAudioTracks(int playerId)` |
| 同上 | 171 | `Future<List<VideoTrack>> getVideoTracks(int playerId)` |
| 同上 | 190 | `supportsVideoTrackSelection` 之类的开关 |

**没有** `getTextTracks` / `selectTextTrack` / `TrackGroup` 之类的字幕轨接口
（`video_player_android 2.12.2` 的 `android_video_player.dart:215` 也只有 `getAudioTracks`）。
唯一的「字幕」相关 API 是 `closedCaptionFile:` —— 那是**外部喂文件**，与清单里的
`#EXT-X-MEDIA:TYPE=SUBTITLES` 完全是两条路。

## 2. 代码自己也承认这一点

`lib/ui/player/controller/player_facade.dart:71-73` 的类注释写得很清楚：

> 只暴露当前 `video_player` **已经具备**的能力：initialize / play / pause / seekTo /
> setPlaybackSpeed / setVolume / 画面比例 / dispose / 状态监听。
> 字幕、音轨、弹幕、解码档位等底层不存在的能力**不在这里伪造**。

而 `lib/ui/player/controller/player_tracks.dart` 里 `PlayerTracks` 只有
`audio` / `video` 两个字段（`hasAudio` / `hasVideo` / `canSwitchAudio` / `canSwitchVideo`），
没有任何文本轨承载。

## 3. 所以现在能做什么、不能做什么

| 能力 | 现状 |
| --- | --- |
| 外挂字幕（手填 srt/vtt/ass 直链、站名搜 SubtitleCat） | **已有且真机验证**（见 `UPSTREAM_P8_SUBTITLE_URL.md`） |
| 外挂字幕跨集保持 + 换集重算时间轴 | **已有**（`UPSTREAM_P8_SUBTITLE_CARRY.md`，日志 `SUBTITLE reset reason=episode_change`） |
| 清单内嵌字幕轨（`#EXT-X-MEDIA:TYPE=SUBTITLES`） | **不可达**：内核不暴露文本轨 |

## 4. 要真正做，需要什么（写清楚，不糊）

1. **换内核**：引入 media3 原生播放器（自写 Flutter 插件，暴露 `ExoPlayer.getCurrentTracks()`
   里的 `C.TRACK_TYPE_TEXT` 组 + `TrackSelectionParameters.setPreferredTextLanguage`）；
2. 或 **fork `video_player_android`**，在 `messages.dart`（pigeon）里加
   `getTextTracks` / `selectTextTrack`，并同步改 Android 端 `ExoPlayer` 调用；
3. 两条路都触碰「播放内核」这一层，属于本项目 UPSTREAM FIRST 里明确要求
   **暂停并说明**的架构级改动（会连带影响：`PlayerFacade` 抽象、`PlayerTracks`、
   轨道面板、播放诊断、已交付的 2342/2346 两轮字幕与倍速/比例回归）。

所以本轮**不改代码**，只把这条从「没测」改成有依据的 **BLOCKED**，
并把触发条件写成上面三条 —— 下一次要动它时不必重新调研一遍。

## 5. 旁证：内嵌字幕在真机上的表现（无害）

播 HLS 测试流时（`devstreaming-cdn.apple.com` 的 m3u8），播放器「更多 → 能力信息」里
`视频轨 14 条` 正常列出，`字幕` 一行始终是
「未开启（设置 → 播放设置 → 自动取字幕）」——因为内核只回报音频/视频两族轨道，
文本轨既不在列表里，也没有开关可点。这与上面的接口证据一致。
