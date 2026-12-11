# P5-3-4-α-UI 入口矩阵（功能唯一入口）

> 规则：**播放器表面已有明确独立入口的功能，更多面板不再重复出现**（任务书 §6）。
> 「底层能力」不等于「UI 入口」：删入口不删 API（本阶段未删任何底层方法）。

## 1. 功能 → 唯一主入口

| 功能 | 唯一主入口 | 入口类型 | 底层 API | 更多面板 |
|---|---|---|---|---|
| 关闭播放器 | 左上 `RefGlyph.close` | 常驻按钮 | `Navigator.pop` | 不存在 |
| 画面比例 | 右上胶囊（显示当前值）+ 比例键 | 常驻按钮 → 面板 | `PlayerAspectController.select` | **已删除** |
| 更多设置 | 右上齿轮 | 常驻按钮 → 面板 | — | 自我 |
| 后退 10 秒 | 中央左 | 常驻按钮 | `PlayerFacade.seekBy(-10s)` | 不存在 |
| 播放 / 暂停 | 中央主操作 | 常驻按钮 | `PlayerFacade.togglePlay` | 不存在 |
| 前进 10 秒 | 中央右 | 常驻按钮 | `PlayerFacade.seekBy(+10s)` | 不存在 |
| 进度拖动 | 底部进度条 | 常驻控件 | `onSeek` / `onSeekDragChanged` | 不存在 |
| 锁定 | 左下 | 常驻按钮 | `_locked` | 不存在 |
| 字幕 | 底部中间 | 常驻按钮 → 面板 | `SubtitleService.load` / `SubtitleNotifier` | **已删除** |
| 音轨 | 右下 | 常驻按钮 → 面板 | `readPlayerTracks` / `selectAudioTrackById` | **已删除** |
| 选集 | 更多面板「选集」行 | 面板行 | `showPlayerEpisodesPanel` | 唯一（无第二入口） |
| 清晰度（α 底层） | 更多面板「清晰度」行 | 面板行 | `PlayerQualityController` | 唯一 |
| 播放速度 | 更多面板「播放速度」行 | 面板行 | `PlayerFacade.setSpeed` | 唯一 |
| 线路切换 | 更多面板「切换线路」行 | 面板行 | `_switchLine` | 唯一 |
| 刷新会话 | 更多面板行 | 面板行 | `_refreshSession` | 唯一 |
| 重新解析 | 更多面板行 | 面板行 | `_reparse` | 唯一 |
| 音量（系统/手势） | 视频区右侧竖滑 | 手势 | `PlayerGestureLayer` | 不存在（无第二入口） |

## 2. 删除清单（本阶段）

| 位置 | 删除项 | 删除理由 | 底层是否保留 |
|---|---|---|---|
| `ref_more_sheet.dart` | 「画面比例」行 + `RefMoreAction.aspect` | 右上角已成为唯一入口 | 保留（`onAspect` 接线到新面板） |
| `ref_more_sheet.dart` | 「音轨」行 + `RefMoreAction.audio` | 右下角已成为唯一入口 | 保留（`showPlayerAudioPanel`） |
| `ref_more_sheet.dart` | 「字幕」行 + `RefMoreAction.subtitle` | 底部中间已是唯一入口 | 保留 |
| `ref_more_sheet.dart` | `aspectValue` 参数 | 比例值改由胶囊常驻显示 | — |
| `player_view.dart` | `import 'widgets/subtitle_picker.dart'` | 字幕面板已迁入统一体系 | 旧 `SubtitlePicker` 类保留（其 p8n/p8o 测试仍在） |

## 3. 状态源一致性

| 功能 | 面板内选中态 | 播放器表面显示 | 是否同源 |
|---|---|---|---|
| 画面比例 | `ValueListenableBuilder<PlayerAspectMode>` | 胶囊 label 同一 listenable | 是（单一 `PlayerAspectController`） |
| 音轨 | `readPlayerTracks` → `PlayerTracks.audio[i].selected` | 入口图标只表示「有音轨」 | 是（同一个内核快照） |
| 清晰度 | `PlayerQualityController.state` | 更多面板 summary | 是（同一 controller） |
| 字幕 | `currentLanguage` / `currentCueCount` | 入口图标 | 是（`player_view._subtitle`） |

## 4. 守卫（自动化）

- `test/p5_3_4_alpha_ui_test.dart`
  - `C2`：`RefMoreAction` 必须是 `{episodes, quality, speed, switchLine, refreshSession, reparse}` 六项，且值集合相等（多一项/少一项即失败）。
  - `C3`：`ref_player_stage.dart` 不得出现 `RefMoreAction.aspect|audio|subtitle`。
  - `C5`：更多面板文本中不得出现「画面比例 / 音轨 / 字幕 / 锁定」行标题。
  - `C6`：设置面板与字幕面板文件不在本阶段 diff 内（只认入口）。
