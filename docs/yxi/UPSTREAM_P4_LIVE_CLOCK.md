# P4 直播页时钟：让「当前节目」跟着时间走

## 1. 现场

真机（APK 2306，`font_scale 1.0`，录屏 / 截图对比）：

- 22:27 打开「我的 → 直播」，央视组的副标题是 `源 1/2 · 精品财经…`、`源 1/2 · 新闻联播`。
- 把页面**停在同一个位置不动**，跨过节目边界（`20:00`–`21:00` 这类整点切换）之后，
  副标题还是原来那一条 —— 页面上的「现在」永远等于打开页面的那一刻。

`lib/ui/live/live_view.dart` 的 `build` 里有这么一行（改动前在第 198 行）：

```dart
final DateTime now = DateTime.now();
```

它后面紧接着 `_epg.programmeAt(id, now)`（瓦片副标题）与 `liveShows` 的统计。
全文件只有 `initState → _start()` 一次数据加载，**没有任何东西会在时间前进后触发重建**，
所以 `now` 只在重建时才被重新取值 —— 而这个页面根本没有后续重建的时机。

## 2. 修法

两件事一起做：给页面一个时钟，并让「现在」可注入（否则跨边界这件事没法写单测）。

```dart
// lib/ui/live/live_view.dart
const LiveView({..., this.clock});

/// 缺省 `DateTime.now`；测试注入可推进的假时钟。
final DateTime Function()? clock;

/// 常开页面的时钟：每 30 秒重建一次，「当前节目」才会在整点/半集边界往前走。
static const Duration tickInterval = Duration(seconds: 30);
```

`_LiveViewState`：

```dart
Timer? _ticker;

DateTime get _now => (widget.clock ?? DateTime.now)();

@override
void initState() {
  super.initState();
  _ticker = Timer.periodic(LiveView.tickInterval, (Timer timer) {
    if (!mounted) {
      timer.cancel();
      return;
    }
    setState(() {});
  });
  _start();
}

@override
void dispose() {
  _ticker?.cancel();
  super.dispose();
}
```

`build` 里的 `DateTime.now()` 换成 `_now`。

为什么是 30 秒而不是 1 分钟：节目边界多在整/半点，30 秒的粒度意味着最坏晚 30 秒翻页，
而 30 秒一次空重建对这台机器是可忽略的开销（页面本身只有 188 个瓦片 + 文本）。

## 3. 测试

`test/p4_live_epg_ticker_test.dart`（3 条，全过）：

| 用例 | 断言 |
| --- | --- |
| 跨过节目边界后副标题自动换成下一个节目 | 假时钟 10:30 → 显示 `A 节目`；改成 11:05 后 `pump(tickInterval)` → `B 节目` 出现、`A 节目` 消失 |
| 离开页面后时钟停掉 | `pumpWidget(SizedBox)` 后再 `pump()`，不留 pending timer（框架会因未取消的 periodic timer 直接报错） |
| 空表与 load 结构本身不依赖时钟 | `EpgTable.programmeAt` 纯函数口径 |

第 1 条是真正的回归护栏：把 `_ticker` 去掉后，`pump(30s)` 不会重建，`B 节目` 不会出现。

## 4. 真机取证

单测只能证明「重建后文案会变」，不能证明「真机上真的有东西在按周期重建」。
所以额外做了一版**临时**诊断构建：

- `tickInterval` 临时改成 5 秒；
- tick 回调里加 `int _tickCount` + `if (_tickCount <= 5) sourceLog('LIVE clock tick n=$_tickCount now=$_now');`。

APK **2307** `40,126,640 B` / `F303601BD20FE96C315DC32F12035068EC1AE62E7D46DFDB72B29C8595F785C6`，
真机日志（`docs/evidence/upstream_p4/p4_44_live_clock_tick_log_2307.txt`）：

```
2026-12-02T22:49:35.394684 LIVE clock tick n=1 now=2026-12-02 22:49:35.394649
2026-12-02T22:49:40.394738 LIVE clock tick n=2 now=2026-12-02 22:49:40.394695
2026-12-02T22:49:45.394670 LIVE clock tick n=3 now=2026-12-02 22:49:45.394639
2026-12-02T22:49:50.394688 LIVE clock tick n=4 now=2026-12-02 22:49:50.394653
2026-12-02T22:49:55.394860 LIVE clock tick n=5 now=2026-12-02 22:49:55.394828
```

5 条间隔精确 5 秒、`now` 同步推进 → 定时器在真机上确实每周期回调一次并重建。

取证后还原：删掉 `_tickCount` 与那行日志、`tickInterval` 回到 30 秒。

APK **2308** `40,126,120 B` / `SHA256 B7B7D4E1A9A0AE97EF5F8D5BC5157672B4B7915F2FBC94EBE22C931232BF81D0`，
真机 `LIVE page load groups=6 channels=188 format=m3u`，
界面 `节目单已加载：526 台 / 18462 条`、`CCTV1 源 1/2`、`CCTV4 源 1/2 · 新闻联播`、
`CCTV6 源 1/2 · 黑衣人（上）`、`CCTV10 源 1/2 · 地理·中国-2…`，日志里不再出现 `LIVE clock tick`
（证据 `p4_45_live_page_after_clock_ticker_2308.png`）。

## 5. 结论

- **PASS**：跨边界换节目（单测 + 真机 tick 日志）、离开页面取消定时器、假时钟可注入、空表不崩。
- **PARTIAL**：真机上没有等到自然跨边界（22:56 那次页面上 `CCTV4 新闻联播` 与 `21:00` 档一致，
  要等下一次整点才有边界可跨）；30 秒粒度意味着最坏晚 30 秒翻页，这是取舍不是缺陷。
- **NOT TESTED**：`font_scale 2.0` 下瓦片副标题换行 + 时钟刷新同帧（上一片只覆盖到 1.5 倍）；
  折叠外屏 <600dp；连续多小时挂着页面的耗电与内存（每 30 秒一次空重建）。

## 6. 产物

| 类型 | 路径 |
| --- | --- |
| 代码 | `lib/ui/live/live_view.dart` |
| 测试 | `test/p4_live_epg_ticker_test.dart` |
| 证据 | `docs/evidence/upstream_p4/p4_44_live_clock_tick_log_2307.txt`、`p4_45_live_page_after_clock_ticker_2308.png` |
| APK | 2307（诊断，作废）/ 2308（最终） |
