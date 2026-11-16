# DOCX 第 6 项 · 播放器选项面板本地化（74 条统计 / 69 个唯一 key）

基线：`2692892`（第 6 项第一批已封板）

## 1. 清点结果

扫描 `lib/ui/player` 全部 22 个文件，按「选项面板范围」逐条筛出用户可见文案：

| 文件 | 唯一文案 |
| --- | --- |
| `lib/ui/player/panels/player_option_sheets.dart` | 46 |
| `lib/ui/player/controller/player_tracks.dart` | 13 |
| `lib/ui/player/panels/player_track_panel.dart` | 8 |
| `lib/ui/player/controller/player_orientation.dart` | 4 |
| `lib/ui/player/panels/player_episodes_sheet.dart` | 3 |
| `lib/ui/player/panels/player_library_panel.dart` | 3 |
| 合计（去重） | **69** |

74 与 69 的差值来自跨文件重复：`不支持读取` / `读取失败` / `无可用轨道` / `{count} 条` 等在不同文件里重复出现。
选集抽屉两个文件（`player_episodes_sheet.dart`、`player_library_panel.dart`）的 6 条属于抽屉文案，按「不改选集抽屉交互」的边界**只提取文案、不改交互**。

## 2. 已落盘

`lib/l10n/player_option_strings.dart`

- `kPlayerOptionStrings`：**69 条**，key 为稳定的 `player.p01`…`player.p69`，每条含 `zh/en/es/fr/ja/ko/ru` 七语真实翻译。
- 8 条改为占位形式，供 `playerStringf` 替换：

| key | 中文 | 占位 |
| --- | --- | --- |
| `player.p48` | 当前播放内核不支持读取{title} | `{title}` |
| `player.p49` | 读取{title}失败：{error} | `{title}` `{error}` |
| `player.p52` | 切换失败：{error} | `{error}` |
| `player.p60` | {count} 条 | `{count}` |
| `player.p61` | 音轨 {index}（{lang}） | `{index}` `{lang}` |
| `player.p62` | 音轨 {index} | `{index}` |
| `player.p65` | {count} 声道 | `{count}` |
| `player.p66` | 视频轨 {index} | `{index}` |

- `playerString(AppStrings, key)`：先查本表，缺失回退通用表 `AppStrings.id`，不返回空串。
- `playerStringf(AppStrings, key, args)`：`{name}` 逐个替换，**不吞掉原始错误文本**（`PlatformException(...)` 原样进入 `{error}`）。

## 3. 测试

`test/player_option_l10n_test.dart`（5 例）与 `test/l10n_coverage_test.dart`（7 例）合计 **12 passed**：

1. 69 条 key 七语齐全、无空串
2. 目标语言不得整行照抄中文（允许 `player.p29/ja`「音量」、`player.p34/ja`「字幕」、`player.p61|p62` 的 es/fr `Audio` 写法，属语言本身同形）
3. 8 条插值 key 在七语下都保留各自占位符
4. `playerStringf` 七语替换后既不含 `{...}`，也保留 `AUDIO-2` 与 `Unknown track id 42` 这类非中文原始错误
5. 未知 key 回退通用表且非空

`flutter analyze lib --no-pub`：0 error（230 issues 均为既有 warning/info）。

## 4. 接线状态与阻断

**尚未接线**，原因已定位到具体位置（不是翻译问题）：

- `lib/ui/player/controller/player_orientation.dart:19` 是 `enum PlayerOrientationPolicy` 的 `String get label`，枚举里没有 `BuildContext`；
- `lib/ui/player/controller/player_tracks.dart` 的 `audioSummary` / `videoSummary` / 轨道 `label` / 声道名 / 状态文案同样是 **model 层 getter**，且被 `const` 构造与 `const` 列表引用（试改签名后出现 `Methods can't be invoked in constant expressions`）。

正确做法是「把展示文案从 model 上移到调用点」：

1. `player_orientation.dart`：`String label(AppStrings s)`，调用点由面板传入 `AppStrings.of(context)`；
2. `player_tracks.dart`：删除 `audioSummary/videoSummary/status/label` 的 getter，改为面板里的局部函数（`String _summaryOf(PlayerTracks t, AppStrings s)`），`PlayerTrackOption.label` 保留为数据字段（`id`/`lang` 原样），显示名在面板里用 `playerStringf` 现场拼；
3. 面板两文件（`player_option_sheets.dart`、`player_track_panel.dart`）：把 46 + 8 处字面量换成 `playerString(...)`，插值换成 `playerStringf(...)`。

上述改动会触及播放器面板的调用结构，按「不改播放逻辑」的边界，本轮先只落表与测试，接线单独提交，避免把未完成的半套结构留在工作区。

## 5. 下一步（同一批内继续）

1. 按上面的三步接线，改完 `flutter analyze lib --no-pub` 归零 error；
2. 扩 `test/player_option_l10n_test.dart` 增加「四文件源码零中文残留」断言；
3. 出正式 APK，真机验英/法，其余四语如实标 NOT_TESTED；
4. 代码提交与本文档/证据分开提交。
