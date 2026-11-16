# P6 第 6 项 · 播放器选项面板七语言：接线后的排版回归与真机取证

基线：`2692892`（保护范围比对基准）
实现提交：`a505d5a`（翻译表+首轮测试）、`0d53e01`（model 去本地化 + 全量接线）、`7481d5e`（七语排版回归测试）
文档提交：`480cdc4`、`ff1f9da`、本篇

## 1. 本次补的内容

| 项 | 结果 |
| --- | --- |
| model 层去本地化 | `player_tracks.dart` 删除 6 个中文 getter/函数，改由 `PlayerTrackFormat` 注入；`player_orientation.dart` 删除枚举 `label` |
| 文案上移 | 新增 `lib/ui/player/panels/track_text.dart`（7 个 `*Of(...)` 函数，全部走 `playerString/playerStringf`） |
| 调用点接线 | `player_option_sheets.dart` 46 处、`player_track_panel.dart` 8 处、`player_episodes_sheet.dart` 3 处、`player_library_panel.dart` 3 处、`player_bottom_controls.dart` / `player_stage.dart` 的方向标签 |
| key 规模 | 69 条 + 选集抽屉补充 7 条（`player.p70`–`p76`）= **76 条 × 7 语言**，8 条插值 |
| 排版回归 | 新增 `test/player_panel_layout_test.dart`：七语各 pump 一次真实 `PlayerMorePanel`（1080×2340 @2.625），断言无 `overflowed`、无 `{...}` 未替换占位 |

## 2. 测试结果

```
flutter test test/player_panel_layout_test.dart test/player_option_l10n_test.dart --no-pub
→ 00:01 +14: All tests passed!
flutter analyze lib --no-pub
→ 230 issues found, 0 error
```

`PlayerMorePanel` 是 `part of '../player_view.dart'`，测试因此 import `package:m3_catvod/ui/player/player_view.dart`；
`AppStrings.of` 走 `Localizations.of`，测试必须同时给 `supportedLocales` 与三个 delegate，且 `locale` 要用
`supportedLocales.firstWhere((l) => l.languageCode == code)`，否则会静默回退中文而让「七语」测试变成假的。

## 3. 真机取证（SM-W9025 / 1856×2160 / dpr 2.625）

尝试路径与结果：

1. `am start -n com.m3catvod/.MainActivity` → `mCurrentFocus=Window{591c703 u0 com.m3catvod/com.m3catvod.MainActivity}`，应用确实在前台。
2. 按 dock 几何点击「记录」`(1795, 1646)` → 落点被 `hello.litiaotiao.app`（`appop=CREATE_ACCESSIBILITY_OVERLAY`）无障碍悬浮层吞掉/偏移，实际进入「发现」页。
3. 另一次点击 `(1795, 1622)` 之后点首条记录 `(600, 557)`，截图显示屏幕是**系统日历**（「赫赫订婚宴 / 12月18日 周五」），即点击落到了别的 App。
4. `logcat -s flutter:V` 全程无 `PLAYER page create` / `PLAY probe` 行 —— 播放页从未被创建。

现网站源状态（此前已多次取证）：玩偶/夸父/优汐/嘟嘟需网盘扫码；Dm84 跳夸克登录页；AI剧 报
`PlatformException(catvod, 服务异常)`；视界 报 `PlatformException(catvod, 站点未加密)`。即当前设备上**没有可稳定进入播放页的直链源**。

结论：面板七语真机显示 **NOT_TESTED**，原因不是接线缺陷，而是（a）系统无障碍悬浮层拦截 adb 注入点击，
（b）现网站源无法进入可播放线路。代码层由 14 条自动化测试覆盖（七语渲染 + 排版 + 插值 + 零中文残留）。

## 4. 未做与边界

- 未改播放器引擎、解码、音轨/画质切换行为、字幕、倍速、比例、全屏与方向控制、线路切换与续播、选集抽屉交互。
- 未改 `android/`、`pubspec.yaml`、`spider/`（相对 `2692892` diff 0 行）。
- 七语中英/法以外四语无真机证据，一律标 NOT_TESTED，不以单测冒充。
