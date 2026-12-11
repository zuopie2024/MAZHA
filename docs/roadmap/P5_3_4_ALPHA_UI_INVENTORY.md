# P5-3-4-α-UI 播放器常驻控件清单（审计）

> 基线：`16abe3a`（`feat(player): implement verified quality selection state`）之后的 `main`。
> 本文件只记录**当前真实存在**的常驻控件，不写历史讨论中的按钮。
> 位置单位：Fold6 内屏 1856×2160（420dpi，2.625×），坐标为 `adb input tap` 实测可用值。

## 1. 控件总表

| # | 控件 | Widget / 文件 | 图标 | 视觉 | 位置（device px） | 回调 | 状态来源 | 面板 |
|---|---|---|---|---|---|---|---|---|
| 1 | 关闭播放器 | `_IconButton` @ `lib/ui/player/stage_v2/ref_player_stage.dart` | `RefGlyph.close` | 48dp 命中 / 24dp 字形 | (89, 73) | `onBack` → `player_view` pop | 无 | — |
| 2 | 画面比例（**本次改为比例入口**） | `_AspectPill` + `_IconButton(RefGlyph.aspect)` | `RefGlyph.aspect` | 胶囊 34dp 高 + 标签 | 胶囊 (1491,73)；键 (1635,73) | `onAspect` → `showPlayerAspectPanel` | `ValueListenable<PlayerAspectMode>` → `aspectLabel` | `player_aspect_panel.dart` |
| 3 | 更多设置 | `_IconButton(RefGlyph.settings)` | `RefGlyph.settings` | 48dp / 24dp | (1767, 73) | `onSettings` → `_openRefMore` | 无 | `ref_more_sheet.dart`（`showPlayerPanel`） |
| 4 | 后退 10 秒 | `_IconButton(RefGlyph.replay10)` | `RefGlyph.replay10` | 48dp / 32dp | (703, 1080) | `onSeekBy(-10)` | `snapshot.position` | — |
| 5 | 播放 / 暂停 | `_PlayPauseMorph` | `RefGlyph.pause` / `play` | 52dp 主操作 + 形状 morph | (929, 1080) | `onPlayPause` → `_togglePlay` | `snapshot.isPlaying` | — |
| 6 | 前进 10 秒 | `_IconButton(RefGlyph.forward10)` | `RefGlyph.forward10` | 48dp / 32dp | (1155, 1080) | `onSeekBy(10)` | `snapshot.position` | — |
| 7 | 已播时间 | `_fmt(preview ?? position)` | 文本 | 12sp | (60, 2050) | 只读 | `snapshot` + `preview` | — |
| 8 | 进度条 + 缓冲段 + 手柄 | `RefProgressBar` @ `stage_v2/ref_progress.dart` | — | 4dp 轨道 / 8dp 手柄 | (200–1600, 2050) | `onSeek` / `onSeekDragChanged` / `onScrubPreview` | `snapshot.position/duration/buffered` | — |
| 9 | 剩余时间 | `_fmt(total - pos)` | 文本 | 12sp | (1700, 2050) | 只读 | 同上 | — |
| 10 | 锁定 | `_IconButton(RefGlyph.lock / unlock)` | 锁 | 48dp / 22dp | (115, 2055) | `onToggleLock` | `locked` | — |
| 11 | 字幕入口 | `_IconButton(RefGlyph.subtitle)` | 字幕框 | 48dp / 24dp | (1593, 2055) | `onSubtitle` → `_openSubtitlePicker` | `subtitleCues` | `player_subtitle_panel.dart` |
| 12 | 音轨入口（**本次由音量改为音轨**） | `_IconButton(RefGlyph.audio)` | 喇叭 | 48dp / 24dp | (1745, 2055) | `onAudio` → `showPlayerAudioPanel` | `readPlayerTracks` | `player_audio_panel.dart` |
| 13 | 片源 Logo（左下，非按钮） | `logo`（`player_view` 传入的 TMDB 图） | — | 宽 = 进度条 / 3 | (60–360, 1930) | 只读 | `PLAYER logo` | — |

> 说明：中央三个按钮的**触控命中区**是 `ExpressiveIconButton` 的 48dp（视觉 52/32dp）；
> 顶栏 y=73 落在系统 status bar 可点区（0–85px）内，实测在非沉浸态会被系统吞掉一次点击，
> 本阶段未改系统栏策略（属于窗口/沉浸范畴，见 §4 遗留）。

## 2. 状态与业务方法（逐个）

| 控件 | 业务方法 | 真实来源 | 失败表现 |
|---|---|---|---|
| 关闭 | `Navigator.pop` | 路由 | — |
| 画面比例 | `PlayerAspectController.select(mode)` → 回读 `ValueListenable` 一致才关闭面板 | `PlayerAspectMode` 四值 | 不一致 → `player.p129` 文案 + 面板保留 |
| 更多设置 | `showPlayerPanel<RefMoreAction>` | — | — |
| 播放/暂停 | `PlayerFacade.togglePlay()` | `snapshot.isPlaying` | 不改本地乐观状态，等快照 |
| ±10 秒 | `PlayerFacade.seekBy(±10s)` | `snapshot.position` | 钳制在 [0, duration] |
| 拖动进度 | `onSeekDragChanged(true/false)` + `onSeek` | `snapshot.buffered` | 松手才 seek |
| 锁定 | `setState(_locked)` | `locked` | 锁定时仅保留解锁入口 |
| 字幕 | `showPlayerSubtitlePanel` | `subtitleCues` / `subtitleLanguage` | 无字幕 → 空状态文案 |
| 音轨 | `readPlayerTracks` → `selectAudioTrackById` → **回读确认** | `PlayerTracks` | 未选中 → `player.p129`，不改选中态 |

## 3. 重复入口审计（入口唯一性）

| 功能 | 常驻入口 | 更多面板 | 结论 |
|---|---|---|---|
| 画面比例 | 右上胶囊 + 比例键 | 已删除 | 唯一 |
| 音轨 | 右下音轨键 | 已删除 | 唯一 |
| 字幕 | 底部中间 | 已删除 | 唯一 |
| 播放/暂停 | 中央 | 从未存在 | 唯一 |
| ±10 秒 | 中央两侧 | 从未存在 | 唯一 |
| 锁定 | 左下 | 从未存在 | 唯一 |
| 选集 | 无（播放器表面只有更多面板入口） | 保留 | 允许多入口 |
| 清晰度 | 无 | 保留「清晰度」行（α 底层能力） | 允许多入口 |
| 播放速度 | 无 | 保留 | 允许多入口 |
| 刷新会话 / 重新解析 | 无 | 保留 | 允许多入口 |

`RefMoreAction` 现值：`{episodes, quality, speed, switchLine, refreshSession, reparse}`（测试 C2 锁死集合）。

## 4. 未闭环（如实记录）

- 外屏 / 半折叠 / 展开横屏：本阶段未取证（设备可折叠但未实际翻折）→ NOT TESTED。
- 浅色主题：播放器控制层固定深色（P5-3-2 已登记为设计决定），未取浅色证据。
- 系统状态栏遮挡顶栏点击：属窗口沉浸策略，未在本阶段改动。
