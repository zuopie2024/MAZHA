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

---

# 第三片：个人中心的「继续观看」入口

## 13. 为什么要单独一块

「观看记录」列表回答「我看过什么」——可以翻、可以删、也能看到已看完的；但个人中心缺一个
「我接着看哪个」的**唯一入口**。列表里混着 7、8 条记录时，用户仍要自己挑。

## 14. 做法

新增 `lib/ui/mine/continue_watching_card.dart`：

```dart
WatchRecord? latestResumable(List<WatchRecord> records);   // 只看 inProgress，取 updatedAt 最新
String formatRemaining(int milliseconds);                   // 还剩 35 分钟 / 1 小时 5 分
class ContinueWatchingCard extends ConsumerWidget { ... }
```

- 过滤口径复用第二片的 `watchStateOf`：**已看完的不出现**（否则点进去是从头开始，与「继续」不符），
  位置 0 或时长未知的也不出现（没有进度就没有「继续」的意义）。
- 卡片内容：海报、作品名、`集名 · 还剩 X 分钟`、细进度条、播放图标；
- 点击走真实的 `PlayerView(siteKey/flag/episodeId/episodeUrl)`，续播由播放器自己读同一个 key；
- `onPlay` 可注入：单测里不拉起播放器（平台通道在测试环境不可用）；
- 没有可续播记录时返回 `SizedBox.shrink()` —— **不占位、不给空态文案**。

接入：`lib/ui/mine/mine_view.dart` 在 `_Hero` 之后、`库` 分区之前插入 `const ContinueWatchingCard()`（+16 间距）。

## 15. 测试

`test/p10_continue_watching_card_test.dart` **7 passed**：

- `latestResumable`：已看完与没进度的都不算、多条取最新、时长未知不参与；
- `formatRemaining`：不到 1 分钟 / 12 分钟 / 1 小时 5 分 / 2 小时；
- 组件：有记录时显示作品名 + `第01集 · 还剩 10 分钟` + 进度条宽度 1/3；无记录时不出现「继续」「还剩」文案；点击把真实记录交给回调。

全量 `flutter test --no-pub`：**1286 passed / 18 failed**（18 条同基线）；`flutter analyze lib` 0 error。

## 16. 真机（APK 2219）

- `我的` 页：Hero 下方出现 `多喜一家人 / 第01集 · 还剩 35 分钟` + 进度条 + 播放图标（`(928,728)`）；
- 点它 → 播放器直接落在 `13:20 / -34:00`、页头 `第01集 · dyttm3u8 · 已看 28%` —— 不是从头播。

产物：APK **2219** `39,345,098 B` / `SHA256 E8232F225BAFAEE2AD3B9452687C6F4A3B47271F763F5F2664DBE3AC22C7D985`
`versionCode=2219` / `lastUpdateTime=2026-12-01 22:20:53`，`adb install -r` Success。

证据：`p10_6_mine_continue_watching_card_2219.png`、`p10_7_continue_card_resumed_13m20s_2219.png`。

## 17. 本片结论

- **PASS**：入口只挑「在看」的一条、剩余时长与进度真实、点击真的续播到原位置；无记录时整块消失。
- **PARTIAL**：海报列对没有 `vodPic` 的记录显示占位灰块（未做「无图则不占位」的自适应）；卡片只给一条，不做左右滑动切换。
- **NOT TESTED**：多设备/多季作品的「下一集提示」未做（需要站源集数真源，属 P5 范畴）。

## 18. 2026-12-03 追加：可播流下的「记录 → 续播」全链复验（APK 2323）

之前的 P10 验证用的都是站源真实片源（时长/进度来自公网 CDN），本轮把本地夹具
`C:\pt\jsdemo` 改成**真的能播**的地址，好在受控环境里反复复现：

- `server.py` 新增 `MEDIA_A = https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8`
  （Apple 公开演示流，10 分钟、多音轨多字幕），`PLAY_A` / `PLAY_B` 都指向它；
- **同一个坑**：详情里给了新地址还不够，玩家实际走的是 JS 钩子 `playerContent` →
  `/api/player`，那里此前硬编码 `http://127.0.0.1:8899/media/demo.m3u8`（本机不存在）。
  日志表现为 `js.play … url.host=127.0.0.1` + `recover kind=unknown`；
  把 `/api/player` 也改成 `MEDIA_A` 后才真正出画面。

真机链路（本地订阅 `http://127.0.0.1:8899/config.json`，`adb reverse tcp:8899`）：

| 步骤 | 结果 | 证据 |
| --- | --- | --- |
| 自检片 A → 播放 | 出画面，左下 `00:27 / -09:32`（流自带 10:00 总时长） | `p10_17_play_stream_00_27_2323.png` |
| 退出 → 记录 | 卡片：`自检片 A / 自检线路A · 第1集 / 来源 127.0.0.1 / 看到 01:20 / 10:00`，右侧 **13%** | `p10_18_history_card_13pct_2323.png` |
| 点该卡 | 直接落到流内 `00:01:45`（不是从头），日志 `history.write … pos=105389 dur=600000` 继续滚动 | `p10_19_resume_from_history_2323.png`、`p10_20_history_write_log_2323.txt` |

日志形态（每 5 秒一条，`pos` 单调递增到 `372983`）说明写入节流在真实播放中工作：

```
SOURCE_03_B history.write site=demo_js vod=url(scheme=https,host=devstreaming-cdn.apple.com,ext=m3u8,len=100)
  flag=自检线路A ep.len=100 pos=352886 dur=600000
```

**结论**：PASS（真实可播流下「播放 → 落记录 → 卡片百分比 → 点击续播」闭环成立）；
本轮不改代码，只补夹具与取证。

**顺带发现（未修，转 P8）**：播放器底部把「音轨」列为可用项（`buildPlayerHudActions(canSwitchAudio: true)`），
`uiautomator` 也确认该胶囊真实存在（`bounds=[326,905][441,994]`，中心 (383,949)），
但本轮两次点它都没有触发 `player.tracks open` 日志 —— 目前**无法判定**是点击时序（控制层正在淡出）
还是入口真的不响应，需要在 P8 里用「先确保控制层常显再点」的方式复验。
