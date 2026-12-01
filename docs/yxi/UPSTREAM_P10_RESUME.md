# P10 第一片：详情页续播（「继续观看 · 第N集」）

## 1. 问题

进度一直是按「源 + 线路 + 集」存着的（`PlaybackNotifier` 的 `play_position_*`），但详情页从来不读：
主按钮永远叫「播放」，点下去永远从第 1 集 00:00 开始。用户每次都要自己找回上次那一集、自己拖进度。

## 2. 根因

三处各写一遍 key 拼接：

- `lib/ui/player/player_view.dart` 里 `legacyPositionKey = '${widget.siteKey}|$saveFlag|$saveEpisodeId'`，网盘走 `'quark|$panKey'`；
- 详情页没有 key 逻辑，也没有读 `playbackSettingsProvider`；
- 这两处只要有一处分隔符/顺序不同，就会**静默读不到**（不报错，只是显示 0）。

## 3. 做法

### 3.1 单一 key 实现

新增 `lib/catvod/position_key.dart`：

```dart
String playbackPositionKey({required String siteKey, required String flag, required String episodeUrl});
String legacyPlaybackPositionKey({required String siteKey, required String flag, required String episodeUrl});
```

网盘地址先过 `panCanonicalId` 归到 `'quark|<id>'`，其余拼 `'<siteKey>|<flag>|<episodeUrl>'`。
播放器 `player_view.dart` 改为调用这两个函数，**行为不变**（旧 key 仍能读）。

### 3.2 详情页找「上次看到的那一集」

`lib/ui/detail/unified_detail_view.dart`：

```dart
({int index, Episode episode, EpisodeGroup group, int ms})? _resumeTarget()
```

- 只看 `rememberPosition` 开启时；
- 阈值 `minResumeMs = 10000`（10 秒以内不打扰）；
- 只扫前 3 条线路、每条最多 400 集（避免上百集逐条查 prefs）；
- 取 `positionOf(...)` **最大**的那一集，而不是「最近一次」的时间戳 —— 只看键，不问时间。

### 3.3 主按钮

```dart
final resume = playable ? _resumeTarget() : null;
final playLabel = resume == null
    ? _s(context).id('播放')
    : '继续观看 · 第${resume.index + 1}集';
```

图标从 `Icons.play_arrow_rounded` 换成 `Icons.history_rounded`，语义标签「从上次看到的地方继续」；
点它直接 `playSourceEpisode(...)` 起播那一集，进度由播放器自己读同一个 key 恢复 —— 详情页不传时间，避免两套真相。

## 4. 测试

| 文件 | 条数 | 覆盖 |
| --- | --- | --- |
| `test/p10_position_key_test.dart` | 4 | 普通键格式、网盘归规范键、不同线路不同键、legacy 老格式仍可读 |
| `test/p10_resume_button_test.dart` | 3 | 无进度→「播放」；第 2 集 60s→「继续观看 · 第2集」；4s→不提示 |

续播按钮测试走的是**真实读盘路径**：`SharedPreferences.setMockInitialValues({'play_position_<key>': 60000})` +
`await container.read(playbackSettingsProvider.notifier).load()`（不 load 时 `_prefs` 为 null，`positionOf` 恒 0 —— 这个坑在测试里踩过一次）。

## 5. 真机验证（APK 2215）

- 设备：SM-W9025 内屏 1856×2160 / 420dpi
- 路径：搜索「多喜一家人」→ 详情 → 播放第 1 集 → 看到 **00:45** → 返回详情
- 详情页主按钮变成 **`继续观看 · 第1集`**（语义 `从上次看到的地方继续`，位置 `(400,1431)`）
- 点它 → 播放器直接落在 **01:06**（`第01集 · dyttm3u8 · 已看 2%`），不是 00:00

证据：

- `docs/evidence/upstream_p10/p10_1_detail_resume_button_2215.png`
- `docs/evidence/upstream_p10/p10_2_resumed_at_1m06s_2215.png`

## 6. 产物

- `flutter analyze lib --no-pub`：**0 error**
- `flutter test --no-pub`：**1268 passed / 18 failed**（18 条与基线同集）
- APK **2215**：`39,332,562 B` / `SHA256 675656A73077212E3648045DB6D2A47CDB3A8EC0938DDE92333EA70222B17CF7`
  `versionCode=2215` / `lastUpdateTime=2026-12-01 21:39:03`，`adb install -r` Success

## 7. 如实标注

- **PASS**：详情页读得到进度、文案与图标随进度变化、点按钮真的续播到原位置。
- **PARTIAL**：只对「当前命中项的前 3 条线路」扫描，第 4 条及以后线路的进度不会触发提示（这是有意的成本取舍，不是遗漏）；网盘规范键续播只有单测覆盖（当前订阅无可用网盘直链）。
- **NOT TESTED**：多季作品的「第 2 季第 N 集」文案仍是「第N集」（季信息未进按钮）；跨设备同步、历史页「继续观看」卡片未做。

---

# 第二片：看完判定（进度语义的收尾）

## 8. 问题（真机抓到的）

第一片上线后，历史列表里已经能看到 `100%` 的卡片，但点它**仍然从片尾开始**：
`positionOf()` 只知道「上次存的位置」，不知道「这一集已经看完了」。
真机会话里第 15 集只有 46 秒，点进去直接落在 `00:58 / -00:00`，等于把用户按在片尾。

## 9. 做法

### 9.1 唯一口径：`lib/catvod/watch_progress.dart`

```dart
const double kWatchedThreshold = 0.95;
enum WatchState { unseen, inProgress, finished }
WatchState watchStateOf({required int positionMs, required int durationMs, double threshold = kWatchedThreshold});
int resumeStartFor({required int positionMs, required int durationMs, double threshold = kWatchedThreshold});
```

- 阈值 **95%**：取 100% 会让带片尾曲的剧集永远停在 99%；取 90% 会把最后几分钟的正常观看误判成看完。
- **时长未知一律 `unseen`**（`durationMs <= 0` 没有分母，任何百分比都是编的），续播保留原位置。

### 9.2 三个接线点

1. `PlaybackNotifier.positionOf(key, {durationMs})` → 先 `PlaybackPosition.clamp` 再 `resumeStartFor`：已看完返回 0。
2. `PlayerView` 的 `initialPosition` 现在会从**历史记录**里查这一集的总时长（`record.episodeUrl == saveEpisodeId && record.siteKey == widget.siteKey && record.durationMs > 0`）再读进度 —— 播放器启动时自己没有时长，不查历史就没法判断「看完」。
3. 历史卡：`已看完` 取代「看到 45:12 / 46:35」，不再给「还能接着看」的错觉；百分比数字仍是真实值（100%）。

## 10. 测试

`test/p10_watch_progress_test.dart` **9 passed**：位置 0 / 时长未知 / 一半 / 95% 与 100% / 94% 边界；
`resumeStartFor` 半程保留、看完归零、时长未知保留、自定义阈值。
`test/history_card_test.dart` 新增 2 条：一半显示「看到 05:00 / 10:00」、95% 以上显示「已看完」且不再出现「看到 」。

全量 `flutter test --no-pub`：**1279 passed / 18 failed**（18 条同基线）；`flutter analyze lib` 0 error。

## 11. 真机（APK 2216 → 2217）

| 版本 | 现场 | 结果 |
| --- | --- | --- |
| 2216 | 历史列表 | `为了继承200亿…` 显示 **已看完**（100%），其余仍是「看到 00:45 / 01:54」 |
| 2216 | 点该卡 | **仍落在 00:58 / -00:00**（片尾）→ 证明只改标签不够 |
| 2217 | 点同一张卡 | **从 00:11 / 00:46 开始**，页头仍标「已看完」 |

产物：APK **2217** `39,335,702 B` / `SHA256 53BDFEC5BE901918B0251CA75C10D2306CF38FA0411F406271E473D386804FB3`
`versionCode=2217` / `lastUpdateTime=2026-12-01 22:02:03`，`adb install -r` Success。

证据：`p10_3_history_finished_label_2216.png`、`p10_4_before_fix_resumed_at_tail_2216.png`、`p10_5_after_fix_finished_restarts_2217.png`。

## 12. 本片结论

- **PASS**：看完判定有唯一口径；历史卡标签正确；看完的一集重新播放从 0 开始（真机三帧因果链：标签 → 未修好 → 修好）。
- **PARTIAL**：`durationMs` 依赖历史记录里存过时长；若某集从未拿到总时长，仍按未知处理（保留原位置）。
- **NOT TESTED**：详情页「继续观看」按钮对已看完作品回退成「播放」这一分支只有单测覆盖（真机上该作品的命中项无选集，按钮显示的是「搜索片源」）。
