# P4 · JS 站源端到端（搜索 → 详情 → 播放地址）

上游 FongMi 的 JS 站源走 `com.fongmi.runtime.quickjs` 原生运行时；MAZHA 没有那个模块，
只能在自己的进程内 QuickJS 里跑。这条链此前一步步补到了「能取脚本、能装宿主库、能补网络」，
但一直缺一个能证伪的现场：真实订阅里的四个 JS 站点首页都返回空分类，搜索也是 0 命中，
**分不清是站点没数据还是我们跑不动脚本**。

这一轮搭了一个本地最小站点，把「搜索 → 详情 → 播放地址」三段真机跑通，并顺手修掉一个
会永久卡住用户的真 bug。

## 1. 现场问题：详情页永远「选集 0」

APK 2277 上，JS 站源命中后点进统一详情页：

- 页面显示 `选集 0`、`该作品暂无简介`；
- 日志里**没有任何 `js.detail`** —— 说明详情请求根本没发出去。

原因不在仓储层（`search/category/detail/player` 四条 JS 分流都在），而在详情页：
它只用搜索命中项自带的 `AggregateHit.vod` 渲染，而 JS 站源的 `searchContent` 只给条目、
不给 `vod_play_from / vod_play_url`。原生 CMS 站源的搜索接口通常会把线路一起带回来，
所以这个问题只在 JS 站源（以及少数只给条目的 CMS 源）上暴露。

## 2. 修法：命中项没有线路时补一次站源详情

`lib/ui/detail/unified_detail_view.dart`：

```dart
final Map<String, Vod> _resolvedDetails = <String, Vod>{};
final Set<String> _detailPending = <String>{};

String _detailKeyOf(AggregateHit hit) => '${hit.site.key}|${hit.vod.vodId}';

Vod _vodOf(AggregateHit hit) {
  if (hit.vod.episodeGroups.isNotEmpty) return hit.vod;      // 自带线路，直接用
  return _resolvedDetails[_detailKeyOf(hit)] ?? hit.vod;     // 补到的详情，或原样
}

Vod get _vod => _vodOf(_hit);
```

- `build()` 首行 `_ensureDetail(_hit)`：只在「选中项没有线路」且「这个 `站点|id` 没补过」时
  调一次 `detailProvider`，成功 `setState` 缓存并按 `DETAIL enrich … groups=N` 记日志；
  失败记 `failed=`，页面保持原样（不伪造集数，符合 P5 红线）。
- 这三条日志走 `_logDetail`（`sourceLog` + `sourceLogFlushNow`）：补详情是低频事件，
  走 `sourceLog` 的 200 ms 去抖会让 widget 测试以 `Pending timers` 误报 —— 第一版就是这么红的。
- `_episodesOf(hit)` 改用 `_vodOf(hit).episodeGroups`；全文 24 处 `_primary.vod` 换成 `_vod`，
  于是简介、海报、集数、播放入口都跟着用补到的真实数据。

## 3. 测试

`test/p5d_detail_enrich_test.dart`（3 passed）：

1. 没有线路的命中项会补取详情 → 主按钮从「搜索片源」变为「播放」，并显示详情简介；
2. 补取失败 → 不崩、不造假，仍是「搜索片源」；
3. 命中项本身带线路 → **不重复请求详情**（`calls` 为空）。

坑：诊断日志 `sourceLog` 有 200 ms 去抖定时器，widget 测试里不 pump 掉会报
`Pending timers`，因此每个用例 `pumpAndSettle` 后再 `pump(300ms)`。

## 4. 真机取证（APK 2278 / 2279）

APK 2278 是首版（`sourceLog` 去抖），APK 2279 把补详情的日志改成立即落盘，
两条日志内容一致：`2279` 上复验得到 `js.detail site=demo_js has=true lines=1 fetches=2`
+ `DETAIL enrich site=demo_js vod=1001 groups=1`。

本地自检站点 `C:\pt\jsdemo\`（`server.py` + `spider.js` + `config.json`，见第 6 节），
`adb reverse tcp:8899 tcp:8899` 后把订阅切到 `http://127.0.0.1:8899/config.json`，
搜索关键词 `A`：

| 步骤 | 真机日志 |
| --- | --- |
| 搜索 | `SOURCE_03_C js.search site=demo_js kw.len=1 hits=1 fetches=1` |
| 详情 | `SOURCE_03_C js.detail site=demo_js has=true lines=1 fetches=2` |
| 页面补取 | `DETAIL enrich site=demo_js vod=1001 groups=1` |
| 播放 | `SOURCE_03_C js.play site=demo_js parse=0 url.host=127.0.0.1 header=1 fetches=3` |

界面对应变化：搜索页出现「1 源有结果」与结果卡「自检片 A / 自检 JS 源」；
详情页变成「简介 + 选集 1 + 播放」；点第 1 集进入播放页，标题 `自检片 A / 第1集 · 自检线路`，
播放失败提示「源站没能提供可播放的视频流」（`demo.m3u8` 本来就是不存在的地址，属预期）。

证据：`p4_26_js_site_e2e_log_2278.txt`、`p4_27_js_site_search_hit_2278.png`、
`p4_28_js_site_detail_enriched_2278.png`、`p4_29_js_site_player_opened_2278.png`。

## 5. 结论

| 项 | 结论 |
| --- | --- |
| JS 站源搜索（含网络补取重放） | **PASS**（真机 `hits=1 fetches=1`） |
| JS 站源详情（`detailContent` + 参数 `[[id]]`） | **PASS**（`lines=1 fetches=2`） |
| JS 站源播放地址（`playerContent`） | **PASS**（`parse=0 url.host=127.0.0.1 header=1`） |
| 详情页线路补取（本轮修的漏洞） | **PASS**（无线路→补取→播放可用） |
| 真实公网 JS 站源的可用性 | **NOT TESTED**（本机订阅里四个 JS 源搜索 0 命中，无条目可点） |
| Python 站源 | **NOT TESTED**（内核无 Python 通道，仍是明确缺口） |

## 6. 本地自检站点怎么搭（可复现）

1. `C:\pt\jsdemo\server.py`：`ThreadingHTTPServer` 监听 8899，路由 `/spider.js`、`/config.json`、
   `/api/home`、`/api/search?wd=`、`/api/detail?id=`、`/api/player`、`/healthz`；
2. `spider.js`：CommonJS 导出 `homeContent / searchContent / categoryContent / detailContent /
   playerContent`，全部走宿主 `req()`（这样才走得到 Dart 侧补取重放）；
3. `config.json`：`{"sites":[{"key":"demo_js","name":"自检 JS 源","type":4,
   "api":"http://127.0.0.1:8899/spider.js","searchable":1}]}`；
4. `python server.py` → `adb reverse tcp:8899 tcp:8899` → 订阅页填 `http://127.0.0.1:8899/config.json`。

注意：输入完 URL 用 `adb shell input keyevent 4` 关输入法，不要用 `keyevent 111`（ESC 会把
订阅页弹掉，后续点击会落到「重新授权」上）。
