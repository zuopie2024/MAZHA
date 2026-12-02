# P8 收口：直播播放器的时间读数

## 1. 现场（真机 2301，CCTV3）

左下角写着 `00:00 / -00:30`。

- `duration` 不是节目的真实时长，而是 **HLS 播放列表的滑动窗口**（这份源约 30 秒）。
- 底栏把它当点播算「剩余 = 总时长 − 已播」，于是每次都得到负数或 0。
- 同一个错误也会出现在竖屏收起控制层时的紧凑读数、横屏底栏右侧、拖动预览气泡里 —— 四处共用一个 `_formatDuration`。

更根本的问题：**直播没有「剩余时长」这个概念**，任何用 `duration` 推出来的剩余值都是编的。

## 2. 修法

### 2.1 抽出一个可测的时间文案层

新建 `lib/ui/player/widgets/player_time_label.dart`（普通 library，能被单测直接 import —— part 文件不行）：

| 函数 | 语义 |
| --- | --- |
| `String formatPlayerDuration(Duration)` | 负数归零；`mm:ss`；跨小时 `h:mm:ss` |
| `bool playerHasKnownDuration(Duration)` | 只认 `> Duration.zero` |
| `String playerTimeLabel({position, duration, required bool isLive})` | 直播 → `直播 mm:ss`；时长不可信 → 只写已播；否则 `已播 / -剩余`（剩余钳到 0） |

### 2.2 `isLive` 一路穿到三个布局

`PlayerView.isLive`（P4 直播页早就在传）→ `PlayerStage(isLive:)` → `PlayerLandscapeLayout` / `PlayerPortraitLayout` / `PlayerBottomControls` / `PlayerCinematicBottomBar`。

直播时：

- `PlayerBottomControls` **不画进度条**（`if (!isLive) _M3ProgressBar(...)`）——滑动窗口画出来是一条永远在跳的假进度。
- 横屏底栏右侧的 `-剩余`、竖屏底栏右侧的 `-剩余` 全部 `if (!isLive)`；
- 左侧读数改走 `playerTimeLabel(...)`，得到 `直播 00:07`。

`_formatDuration` 保留为 `formatPlayerDuration` 的转发，避免 part 里十几处调用点全改一遍。

## 3. 测试

`test/p8_live_time_label_test.dart` **7 passed**：

| 用例 | 断言 |
| --- | --- |
| 补零 / 跨小时 | `00:05`、`03:07`、`1:02:03` |
| 负数归零 | `Duration(seconds: -30)` → `00:00` |
| 点播已知 | `01:07 / -44:23` |
| 直播（滑动窗口 30s） | `直播 12:03`，且**不含** `-` |
| 点播刚起播 | `00:02`（不编总时长） |
| 位置超过时长 | `02:00 / -00:00`（钳到 0） |
| `playerHasKnownDuration` | 0 / 负数 false，1s true |

全量 `flutter test --no-pub`：**1540 passed / 18 failed**（18 条与基线同集）；`flutter analyze lib --no-pub` 0 error。

## 4. 真机（SM-W9025，1856×2160）

| 版本 | 位置 | 读数 |
| --- | --- | --- |
| 2301（修前） | 竖屏收起控制层，CCTV3 | `00:00 / -00:30` |
| 2304（修后） | 同上，CCTV1 | `直播 00:07` |
| 2304 | 同上一段时间后 | `直播 00:00`（HLS 切段后窗口重置，仍是正数） |

APK：

| 版本 | 字节 | SHA256 |
| --- | --- | --- |
| 2304 | 40,122,168 | `6F50D8D072A3EAEE5DF2DC4FE542EA833F1A055AADDCE60B6862EF2E75626948` |
| （被丢弃的 2303） | 40,121,324 | `55E79B19E287A67738B2024CF747F4C1DF4360CCBA0DAF154BAF1673908BF202` |

2303 装上去仍显示旧文案：`isLive` 只传到了 `PlayerBottomControls`，两个布局的构造点没传 → 布局里默认 `false`。补上后 2304 正常。

## 5. 结论

- **PASS**：直播时间读数只写「直播 + 已播」，不再出现负数剩余；进度条在直播下不画；点播文案口径不变。
- **PARTIAL**：直播未做「时移 / 回看」开关（当前源不带 catchup，强行做等于编数据）；横屏直播本次未逐帧确认（同一 `isLive` 分支，单测覆盖文案函数）。
- **NOT TESTED**：跨节目切换（EPG 换节目时窗口重置的表现）；长时间播放后窗口滚动到边界的行为；带 `#EXT-X-PROGRAM-DATE-TIME` 的真实时间轴源。

## 6. 该抄却没抄的

上游 FongMi 的直播播放器不给进度条和剩余时间，因为它把「有没有可信总时长」当成播放器的一等状态；MAZHA 之前把所有源都当点播，才有了这行负数。
