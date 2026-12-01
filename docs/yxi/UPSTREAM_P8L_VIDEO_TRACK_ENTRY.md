# P8l：视频轨入口接进「更多」面板

## 1. 为什么入口不在 HUD

`lib/ui/player/controller/player_hud_actions.dart` 开篇就写死：HUD 六项固定顺序、不允许调用方重排。
P8j 已经把第三项（音轨）做成真入口，视频轨没有第二个位置可放 —— 硬塞第七项就是破坏既有规范与测试。
所以视频轨走「更多」面板：面板本来就是「HUD 装不下的东西」的归口处。

## 2. 改动

### 2.1 `player_option_sheets.dart`

- `_MoreResult` 增一个动作：

```dart
const _MoreResult.openVideoTracks() : this._(openVideoTracks: true);
final bool openVideoTracks;
```

- 能力信息段（`player.p41` 之后）加一行 `_ActionRow`：

  | 图标 | 文案 | 右值 |
  | --- | --- | --- |
  | `Icons.video_settings_rounded` | `player.p69` 视频轨 | `tracks.video.isEmpty` → `player.p59` 无可用轨道；否则 `player.p60` 的 `{count}` |

  值来自面板自己读到的 `PlayerTracks`，**不是猜的**；点它 `Navigator.pop(_MoreResult.openVideoTracks())`。

### 2.2 `player_stage.dart`

```dart
Future<void> _openTracks({bool audio = true}) async { … audio: audio … }
```

- 日志带上轨种：`player.tracks open hasController=… kind=audio|video`；
- 字幕状态行只挂在音轨面板（`subtitleSection: audio ? _subtitleStatusSection(context) : null`）；
- 两个布局的 `onOpenAudioTracks: _openTracks` 因为签名变了，改成 `() => unawaited(_openTracks())`；
- `_openMore` 的结果处理链尾部加：

```dart
if (result.openVideoTracks) {
  await _openTracks(audio: false);
}
```

顺序上先处理倍速/循环/自动下一集，再开面板 —— 面板是最后一个动作，不会把前三个结果吞掉。

## 3. 测试

新建 `test/p8l_video_track_entry_test.dart`（3 条）：

1. 没有视频轨 → 行在、值显示「无可用轨道」；
2. 有一条视频轨 → 显示「1 条」，不显示「无可用轨道」；
3. 点这一行 → 面板关闭且 `Navigator.push` 的返回值**非空**（证明真的回传了「打开视频轨」这个动作，不是空点）。

第 3 条用外层 `TextButton` 包一个 `MaterialPageRoute`，把 pop 的返回值接住再断言 —— `_MoreResult` 是私有类型，测试不该、也不需要知道它的类型。

`flutter analyze lib --no-pub` **0 error / 309 issues**；全量 `flutter test --no-pub` **1375 passed / 18 failed**（18 条与基线同集）。

## 4. 真机取证（SM-W9025 内屏 1856×2160 / 420dpi，APK 2238）

APK **2238** `39,476,414 B` / `SHA256 28291F10E15AA9818ACD2C2E6FA2B18ED413F649D95F58B7F244B0164034C348`。

播《婆婆不护短，亲手揭穿丈夫谎言》→ 点画面 → 右上「更多」→ 上滑到能力信息：

```
视频轨      1 条
片源主机    127.0.0.1
时长        01:54
画面比      0.56
已缓冲      100%
```

uiautomator 同步可读：`content-desc="视频轨\n1 条"` `clickable="true"` `enabled="true"` `bounds="[701,1395][1804,1526]"`。
点它 → 打开视频轨面板：

```
清晰度
 ◉ 1920p (1080×1920)
   541 kbps · 30.00 fps · hvc1.1.6.L186
```

设备日志（`files/source_03_b.log`）两次点开都留痕：

```
player.tracks open hasController=true kind=video
player.tracks kind=video count=1 supported=true error=
```

证据：
- `docs/evidence/upstream_p8/p8l_1_more_panel_video_track_row_2238.png`（面板里的「视频轨 · 1 条」）
- `docs/evidence/upstream_p8/p8l_2_video_track_sheet_2238.png`（视频轨面板：1920p + 码率/帧率/编码）
- `docs/evidence/upstream_p8/p8l_3_tracks_open_video_log_2238.txt`（日志原文）

## 5. 结论

- **PASS**：入口真实存在、点开真面板、面板报内核真实轨道（分辨率/码率/帧率/编码）；HUD 六项顺序未被改动。
- **PASS**：代码路径与 P8j 音轨共用同一个 `PlayerTrackSheet`，`audio:false` 只是换轨种，不存在第二套实现。
- **PARTIAL**：样本只有一条视频轨（单码率源），**没有「多条视频轨互切」的真机证据**；切换动作由 `selectVideoTrackById` 承担，当前样本触发不到。
- **NOT TESTED**：面板打开时播放器是否暂停（当前实现不暂停，样本上也没观察到异常）；竖屏 HUD 侧的同名入口（视频轨只在「更多」里，与朝向无关）。
