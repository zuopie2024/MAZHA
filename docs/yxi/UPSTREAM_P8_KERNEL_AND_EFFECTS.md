# P8 收口：双播放内核与音效的上游事实核对

P8 的目标里有「双播放内核（ExoPlayer/Media3 + MPV）、字幕、音轨、音效、失败分类、线路恢复」。
字幕（P8d–P8m）、音轨（P8j/P8l）、失败分类与线路恢复（P8a/b/c）已经交付并真机验证；
「双内核」与「音效」两项，先把上游事实摆清楚，再下结论 —— 不把不存在的能力硬造出来。

## 1. 上游并没有 Android 端的第二内核

`C:\pt\up\MisaTV\lib\core\platform\player_engine_io.dart`（全文 17 行）：

```dart
import 'package:flutter/foundation.dart';
import 'package:fvp/fvp.dart' as fvp;

/// 在桌面端用 fvp 接管 video_player，获得 HLS / MKV / FLV 等格式支持。
///
/// Android 继续使用官方 ExoPlayer 实现，不覆盖。
void setupPlayerEngine() {
  if (defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS) {
    fvp.registerWith(options: {'platforms': ['windows', 'linux', 'macos']});
  }
}
```

- 依赖侧：`C:\pt\up\MisaTV\pubspec.yaml:26 video_player: ^2.14.1`、`:27 fvp: ^0.39.1`；
  没有 `media_kit`、没有 `mpv` 相关依赖。
- 结论：**上游在 Android 上就是官方 `video_player`（Media3 ExoPlayer）一条内核**，
  `fvp`（libmpv）只在 windows / linux / macOS 上接管。
- MAZHA 侧：`pubspec.yaml:41 video_player: ^2.10.0`，本来就是 Android-only，
  播放器封装在 `lib/ui/player/controller/player_facade.dart` 的 `PlayerFacade` / `VideoPlayerFacade`。

→ 「Android 双内核（ExoPlayer + MPV）」在上游**没有可移植的实现**。
照需求硬加一个 MPV 内核等于新写一套播放器，不属于「移植上游成熟实现」，
所以这一项按 **NOT APPLICABLE（上游无此能力）** 记录，而不是标 PASS。

## 2. 上游也没有「音效」功能

在 `C:\pt\up\MisaTV\lib` 全量 grep `equalizer|AudioEffect|audioEffect|音效`，命中只有两处字符串匹配：

- `lib/services/matching/episode_normalizer.dart`：把 `杜比音效` 当作画质噪声词从片名里剔除；
- `lib/services/subtitle/pick_entry.dart`：注释里说 SDH 字幕「带音效描述」要降权。

没有任何均衡器 / 音效预设 / 空间音频的实现或 UI。

→ 「音效」同样 **NOT APPLICABLE**；MAZHA 现有的音量、倍速、音轨切换已经是这条链上的全部真实能力。

## 3. 因此 P8 的真实交付边界

| 子项 | 状态 | 依据 |
| --- | --- | --- |
| 自动换线 / 低速换路判定 | PASS（纯逻辑 + 24 单测） | `00eac91` / `7d9589c` |
| 护栏接进播放页（真实采样、forceProxy 重取） | PASS（真机日志 `PLAYER guard bind`） | `2ea9c8a` |
| 失败分类与恢复预算 | PASS（复用仓库既有 `playback_recovery.dart`，删掉重复造层） | `2ea9c8a` |
| 字幕解析 / 字幕站 / 流水线 / 图层 / 设置 / 面板内调速 | PASS（15+13+10+6+22+8 单测，真机叠加已取证） | `15ad8f5`…`3c501c5` |
| 音轨 / 视频轨入口 | PASS（面板报真实轨道，真机取证） | `6aeb986` / `945d691` |
| Android 双内核（ExoPlayer + MPV） | NOT APPLICABLE（上游无实现） | 本文第 1 节 |
| 音效 | NOT APPLICABLE（上游无实现） | 本文第 2 节 |

## 4. 结论

P8 阶段可以按「可移植部分全部交付」收口：
**能搬的都搬了、都接了、都真机验证过；上游没有的两项如实标 NOT APPLICABLE，不编造实现。**
如果后续确实需要 Android 侧第二内核，那是新功能开发（引入 libmpv/`media_kit`、
重做渲染与音轨/字幕通道），不属于 UPSTREAM FIRST 的范围，需单独立项。
