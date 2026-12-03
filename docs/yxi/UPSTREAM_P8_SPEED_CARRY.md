# P8 · 倍速与画面比例跨集不保持（换集整块重建舞台）

## 1. 现场

真机（APK 2342，公网 51 站订阅）看 AI 短剧《七零猎神：赶山狩猎宠妻女》（217 集，单集 1 分钟左右）：
在「更多」面板把倍速设成 1.5×，看完一集自动跳下一集后**回到 1.0×**；
画面比例（适应/16:9/填充…）同理，换集之后回到「适应」。

每集只有一分钟，这个缺陷的体感尤其明显：一集要重按一次倍速。

## 2. 根因

`lib/ui/player/player_view.dart` 里给舞台的 key 是

```dart
key: ValueKey('$saveFlag|$saveEpisodeId|$_sessionEpoch'),
```

换集时 `flag/episodeId` 变了 → 整个 `PlayerStage` **连同 `VideoPlayerFacade` 一起重建**。
倍速、画面比例都是「舞台内部状态」，重建即归零；外层 `PlayerView` 完全不知道用户设过什么。

```dart
// 修前：只在舞台内部生效
Future<void> _setSpeed(double speed) async {
  await _facade.setPlaybackSpeed(speed);
  ...
}
```

## 3. 修法：值记在外层，重建后喂回去

`lib/ui/player/widgets/player_stage.dart` 新增四个构造参数：

| 参数 | 作用 |
|---|---|
| `initialSpeed`（默认 1.0） | 舞台初始化完成后按这个值下发 |
| `initialAspectIndex`（默认 0） | 同上，`0` 表示「适应」，不需要下发 |
| `onSpeedChanged` | 用户在本舞台改了倍速时回报外层 |
| `onAspectChanged` | 同上，画面比例 |

初始化回调改成 async（否则 `await` 报 `await_in_wrong_context`）：

```dart
_facade.initialize().then((_) async {
  ...
  if ((widget.initialSpeed - 1.0).abs() > 0.01) {
    await _facade.setPlaybackSpeed(widget.initialSpeed);
    debugPrint('PLAYER speed restore want=${widget.initialSpeed} '
        'got=${_facade.snapshot.value.playbackSpeed}');
  }
  if (widget.initialAspectIndex != 0) {
    await _facade.setAspectMode(_aspectOfIndex(widget.initialAspectIndex));
    debugPrint('PLAYER aspect restore want=${widget.initialAspectIndex} '
        'got=${_facade.aspectMode.value.name}');
  }
});
```

`_setSpeed` 在**回读校验通过**之后才上报（没生效的倍速不该被记住）：

```dart
final bool ok = (got - speed).abs() < 0.01;
debugPrint('PLAYER speed want=$speed got=$got ok=$ok');
if (ok) {
  widget.onSpeedChanged?.call(speed);
}
```

`_setAspect` 末尾 `widget.onAspectChanged?.call(index);`。
外层 `PlayerView` 只存两个字段（紧跟 `_subtitleCarry` 之后）：

```dart
double _preferredSpeed = 1.0;
int _preferredAspectIndex = 0;
```

## 4. 真机验证（APK 2343）

`40,188,316 B` / `SHA256 3AC7C865030931BDDBB8137CAEE1F565B81DD1950A371F6479B4990401E6D432`

| 步骤 | 结果 |
|---|---|
| 更多面板点 `1.5x` | `PLAYER speed want=1.5 got=1.5 ok=true` |
| 第 2 集播完自动跳第 3 集 | 新舞台先 `state[after-init] … speed=1.0` |
| 16 ms 后 | `PLAYER speed restore want=1.5 got=1.5` |
| 继续看第 4 集 | 状态行持续 `speed=1.5`；「更多」面板里 **1.5x 高亮** |

证据：`p8_28_speed_kept_across_episodes_2343.png`（第 4 集，更多面板 1.5x 高亮）、
`p8_29_speed_panel_default_1x_2343.png`（修前同一面板停在 1.0x 的样子）、
`p8_30_speed_restore_log_2343.txt`（三段日志原文）。

## 5. 结论

- **PASS**：倍速在换集（含自动下一集）后保持，面板回显一致；`aspectMode` 走同一条
  `initialAspectIndex` + `onAspectChanged` 通路。
- **PASS（画面比例，2026-12-03 补验）**：在第 2 集把画面切成 16:9 后选集切到第 1 集，
  舞台重建时恢复：`PLAYER aspect want=ratio16x9 got=ratio16x9` →
  `PLAYER aspect restore want=1 got=ratio16x9` → 之后每 2 秒的 `PLAYER state` 都是
  `aspectMode=ratio16x9`，画面确实是 16:9 letterbox。证据
  `p8_31_aspect_16x9_after_episode_switch_2346.png`、`p8_32_aspect_restore_log_2346.txt`。
  （上一轮把它记成 PARTIAL，原因是盲点 HUD 胶囊一直点到视频层；这一轮先按像素扫描定位
  HUD 行真实纵坐标 955，再用「点视频 + 0.25s 后点胶囊」两连击才稳定命中。）
- **NOT TESTED**：音量（`VideoPlayerFacade.setVolume`）跨集保持——不在本轮改动范围；
  切换到**另一条线路**时倍速是否保持（key 里含 `flag`，会重建，本轮未走这条路径）；
  直播（`isLive`）下的倍速面板行为。
- 没有新增单元测试：`PlayerStage` 内部直接 new `VideoPlayerFacade`，没有注入点，
  纯函数层面也没有可断言的判定（只有「存值 → 回灌」两步）；因此本篇以真机日志为准，
  这一点如实记录，不假装有测试覆盖。

## 5.1 补验：画面比例跨集（APK 2346）

| 步骤 | 日志 | 画面 |
| --- | --- | --- |
| 第 2 集点 HUD「画面比例」 | `PLAYER aspect want=ratio16x9 got=ratio16x9` | 切成 16:9 |
| 选集 → 第 1 集 | `PLAYER aspect restore want=1 got=ratio16x9` | 仍是 16:9（上下黑边） |
| 重建后持续状态 | `PLAYER state … aspectMode=ratio16x9` | 未回落到 auto |

HUD 位置这次是量出来的：预览比例换算后胶囊那一行在设备 y≈955，六个胶囊中心 x 依次为
115 / 251 / 388 / 517 / 647 / **759（画面比例）** / 1730（全屏）。点视频把控制层唤出后
必须在 0.25s 内点中，否则会先淡出。

仍未覆盖：音量跨集、换**线路**（key 含 flag）时的倍速/比例、直播倍速。

## 6. 踩坑

1. `initialize().then((_) { … })` 里写 `await` 会报
   `error - The await expression can only be used in an async function … await_in_wrong_context`，
   必须把回调改成 `async`。
2. 「更多」面板里的速度行**不是**等距：截图上 1.0x/1.25x 与 1.5x 之间有更大的空隙，
   按单一间距推算会点到空白处（点了没反应、面板也不会关）。可靠做法是对整张截图做
   像素扫描找出每一行文字的真实纵坐标（本轮实测：0.5x=506、0.75x=627、1.25x=869、
   1.5x=989、2.0x=1111、3.0x=1232，单位是设备像素），并且**点行的左侧**（x≈900）
   比点中间（x≈1247）更稳。
3. 详情页「播放」按钮也是热点：`uiautomator dump` 读到真实矩形
   `(53,1271)-(629,1397)`，中心 **(341,1334)**；按预览比例换算成 y≈1411/1488 会连续点空。
