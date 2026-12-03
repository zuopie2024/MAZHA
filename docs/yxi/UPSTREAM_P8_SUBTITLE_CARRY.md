# P8 · 换集时字幕必须重算：清掉上一集的 cue，手选的那条要记住

## 1. 现场（APK 2341/2342，本地夹具 + 手填字幕）

夹具 `C:\pt\jsdemo\server.py` 的 `自检片 A`，三集都是苹果 bipbop 那条 10 分钟示例流；
第 1 集播放中，用播放器「更多 → 字幕来源 → 字幕直链」填
`http://127.0.0.1:8899/sub/demo.srt`（120 条 cue，每 5 秒一条，正文写着第几秒）。

修前行为（`_switchTo` 完全没碰 `_subtitle` / `_subtitleTried`）：

| 步骤 | 期望 | 实际 |
|---|---|---|
| 第 1 集 01:19，字幕显示「手填字幕 第 17 条（80 秒）」 | 对得上 | 对得上 |
| 选集 → 第 2 集 | 新一集从 0 开始，字幕应从「第 1 条」重来 | 画面回到 00:00，字幕却还按**上一集**的进度继续（用 80 秒那条覆盖新一集的前 5 秒），随后整段位置全错 |
| 若第 1 集当初没取到字幕（`subtitle-no-result`） | 新一集应重新尝试一次 | `_subtitleTried = true` 一直没复位，**新一集再也不去取字幕** |

## 2. 修法

判定抽到 `lib/ui/player/controller/subtitle_carry.dart`（纯逻辑，可单测）：

```dart
class SubtitleCarry {
  SubtitleOffer? _manual;
  SubtitleOffer? get manual => _manual;
  bool get hasManual => _manual != null;
  void remember(SubtitleOffer offer) => _manual = offer;

  /// 同一集内换线路（url 不变）不清字幕 —— 同一集的 cue 仍然对得上。
  bool isEpisodeChange({required String? previousUrl, required String nextUrl}) =>
      previousUrl != nextUrl;

  /// 换集后要重新加载哪一条：优先用户手选的那条，否则 null（交给自动检索）。
  SubtitleOffer? offerForReload() => _manual;
}
```

接线（`lib/ui/player/player_view.dart`）：

1. `_switchTo` 进门先算
   `final bool episodeChanged = _subtitleCarry.isEpisodeChange(previousUrl: _episodeUrl, nextUrl: episode.url);`
   `setState` 里 `if (episodeChanged) { _subtitle = null; _subtitleTried = false; }`，
   `setState` 之后记
   `SUBTITLE reset reason=episode_change ep=${logDescribeRef(episode.url)} manual=${hasManual ? 'kept' : 'auto'}`
   并 `unawaited(_loadSubtitle())`。
2. `_loadSubtitle()` 在 `_subtitleTried = true;` 之后先看手选那条：
   有就 `_applySubtitleOffer(manual, silent: true)` 直接复用，否则才按片名检索。
3. `_applySubtitleOffer(offer, {bool silent = false})`：记住 `_subtitleCarry.remember(offer)`，
   日志追加 `silent=$silent`；`silent` 时不弹「已切换字幕」——否则每换一集都弹一次。

> 只用 `_subtitle = null` 不够：`_subtitleTried` 是"这一集已经试过了"的闸门，
> 不复位等于新一集永远没有字幕机会。两件事必须一起清。

## 3. 夹具的一个坑（P8 侧记一笔）

原来 `PLAY_A` 三集共用同一个 `MEDIA_A` 地址，`/api/player` 也固定返回它 ——
于是「切集」在 App 里 `episode.url` 没变，被判成同一集，新逻辑测不出来。
改成每集带 `?ep=N`：

```python
PLAY_A = "#".join(["第%d集$%s?ep=%d" % (i, MEDIA_A, i) for i in range(1, 4)])
...
url = (query.get("id") or [MEDIA_A])[0] or MEDIA_A   # /api/player 原样回这一集的地址
```

真站源本来每集地址都不同，所以这不是"为了测通而改夹具"，而是让夹具更接近真实。

## 4. 测试

`test/p8_subtitle_carry_test.dart` **6 passed**：

| 用例 | 断言 |
|---|---|
| 同一集换线路（url 不变） | `isEpisodeChange` 为 false |
| 换到另一集（url 变） | true |
| 首集（prev 为 null） | true |
| 没挑过字幕 | `offerForReload()` 为 null（交给自动检索） |
| 挑过之后换集 | 拿回同一条 offer，url / language 原样 |
| 再手选一条 | 覆盖上一条 |

## 5. 真机复核（APK 2342）

`40,184,920 B` / `SHA256 CF8E3B22DF7B4A6B13480674F5A70B1E2C479685838AE44C80D9B68CCDF6520D`

| 步骤 | 结果 | 证据 |
|---|---|---|
| 第 1 集 01:19 手填字幕后 | 画面显示「手填字幕 第 17 条（80 秒）」 | `p8_25_ep1_subtitle_cue_80s_2342.png` |
| 选集 → 第 2 集（`?ep=2`） | 新一集从 00:13 起，字幕变「第 3 条（10 秒）」——时间轴跟着新一集重算 | `p8_26_ep2_subtitle_restarts_2342.png` |
| 日志 | `SUBTITLE reset reason=episode_change ep=url(scheme=https,host=devstreaming-cdn.apple.com,ext=m3u8,len=105) manual=kept` → 62 ms 后 `SUBTITLE manual lang=外挂 cues=120 … silent=true` | `p8_27_subtitle_reset_log_2342.txt` |

## 6. 结论

- **PASS**：换集清旧 cue、手选字幕跨集复用、换集后不再静默丢掉取字幕的机会；
  同一集内换线路不清字幕（cue 仍然对得上）。
- **PARTIAL**：手选字幕按 URL 原样复用 —— 如果同一部剧每集字幕是**不同文件**，
  这里不会自动换文件（仍是用户手选的那条）；字幕站本身也不提供"按集"检索。
- **NOT TESTED**：HLS 内嵌字幕组（`video_player` 不暴露 `SUBTITLES`，列不出来）；
  `.ass` / `.vtt` 在换集复用路径上的真机验证（本轮只用了 `.srt`）。
