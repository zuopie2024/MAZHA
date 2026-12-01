# P8k：「更多」面板的字幕一行改成真实状态

## 1. 问题

`lib/l10n/player_option_strings.dart` 里躺着三条过期文案：

| key | 中文 |
| --- | --- |
| `player.p34` | 字幕 |
| `player.p35` | 未接入 |
| `player.p36` | 内核无字幕轨接口，需原生 Media3 扩展 |

P8d–P8i 已经把外挂字幕整链做完（解析 → 字幕站 → 流水线 → 图层 → 设置页 → 检索词），
但「更多」面板的能力信息里**根本没有字幕一行**，而这三条「未接入」文案还留着 ——
任何人读 l10n 都会以为字幕没做。信息面与实际能力不一致，就是缺陷。

## 2. 改动

### 2.1 文案（7 语言）

新增两条，替换掉 p35/p36 的说法：

- `player.p77`：`已取到 {count} 条（外挂字幕）` / `Loaded {count} (external)` / …
- `player.p78`：`未开启（设置 → 播放设置 → 自动取字幕）` / `Off (Settings → Playback → Auto subtitles)` / …

（最初写成 p73/p74，撞了仓库里已存在的同名 key，编译器直接报
`The key '"player.p73"' conflicts with another existing key in the map` —— 改成 p77/p78。）

### 2.2 `PlayerMorePanel`

```dart
/// 已取到的外挂字幕条数（P8k）：0 表示这次没开或没取到，面板照实说。
final int subtitleCount;
```

能力信息段最前面加一行：

- `subtitleCount > 0` → `字幕 · 已取到 N 条（外挂字幕）`
- `subtitleCount == 0` → `字幕 · 未开启（设置 → 播放设置 → 自动取字幕）`

`PlayerStage` 打开面板时传 `subtitleCount: widget.subtitleCues?.length ?? 0` ——
用的是**播放页此刻真正持有的 cue 列表**，不是再去问一次网络。

## 3. 测试

`test/p8k_subtitle_status_row_test.dart`（2 条，均为 widget 测试）：

1. `subtitleCount: 0` → 出现「未开启（设置 → 播放设置 → 自动取字幕）」，
   且**不得**再出现「未接入」或「内核无字幕轨接口」；
2. `subtitleCount: 1668` → 出现「已取到 1668 条（外挂字幕）」，未开启文案消失。

字幕行在面板底部，`ListView` 懒构建 → 测试里必须
`tester.scrollUntilVisible(target, 220, scrollable: find.byType(Scrollable).first)` 才找得到
（第一版没滚，直接 `Found 0 widgets with text "字幕"`）。

全量 `flutter test --no-pub` **1372 passed / 18 failed**（18 条与基线同集）；
`flutter analyze lib --no-pub` **0 error / 309 issues**。

## 4. 真机取证（SM-W9025 内屏 1856×2160 / 420dpi，APK 2237）

APK **39,474,686 B** / `SHA256 8B2FB0AC8C593D61C6CF629B51B8CA187C9387CCCA74E143DE869365DA946D37`。

### 4.1 未加载分支

播《婆婆不护短，亲手揭穿丈夫谎言》→ 右上「更多」→ 滚到「能力信息」：

```
字幕    未开启（设置 → 播放设置 → 自动取字幕）
片源主机 127.0.0.1
时长    01:54
画面比  0.56
已缓冲  96%
```

uiautomator 的 `content-desc` 同步可见
`字幕&#10;未开启（设置 → 播放设置 → 自动取字幕）`。
证据：`docs/evidence/upstream_p8/p8k_1_subtitle_row_off_2237.png`。

### 4.2 已加载分支

设置 → 播放设置 → 检索词填 `FBI` → 「应用检索词」→ 回到记录页播同一部片，
日志：

```
SUBTITLE ok kw=FBI lang=英文 cues=720 fallback=false truncated=false
```

再开「更多」→ 能力信息：

```
字幕    已取到 720 条（外挂字幕）
```

面板上的 720 与日志里的 `cues=720` 完全一致 —— 面板报的是播放页真实持有的轨道数。
证据：`docs/evidence/upstream_p8/p8k_2_subtitle_row_loaded_720_2237.png`、
`p8k_3_subtitle_loaded_log_2237.txt`。

## 5. 结论

- **PASS**：两条分支都在真机上取到证据，且数值与设备日志一致。
- **PASS**：过期文案不再出现在 UI；`player.p35/p36` 仍在 l10n 表里但已无引用（保留仅为不破坏既有 key 顺序）。
- **PARTIAL**：面板只报条数，不显示语言/来源。「更多」面板是信息面板，字幕的选择与切换入口在音轨面板（P8j）。
- **NOT TESTED**：面板里改字号/延迟的即时预览（当前改动在设置页，面板不改字幕参数）。
