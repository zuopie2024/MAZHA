# P4 直播页（LiveView）：把订阅里的 M3U/TXT 变成能点的频道

对应上游：`C:\pt\up\FongMi\app\src\main\java\com\fongmi\android\tv\api\parser\LiveParser.java`（GPL-3.0）。
解析器本体已在 `docs/yxi/UPSTREAM_P4_LIVE_PLAYLIST.md` 交付；本篇只讲**页面**与**真机播放**。

## 1. 为什么播放器一行都不用改

- `lib/catvod/catvod_repository.dart:1008` 的 `player()` 对 `http(s)` 形式的 `id` 直接走
  `_directMediaContent(id)`（`:1050`），HLS 会被代理层按 `why=hls-rewrite` 重写分段地址；
- `_dispatch` 不校验 `siteKey` 是否真的存在于订阅里。

所以直播只要把**频道地址**当 `episodeId` 传进去即可：`siteKey: 'live'`、`flag: 分组名`、
`episodeId/episodeUrl: 频道地址`、`vodName/episodeName: 频道名`。播放器、代理、失败分类全部复用。

## 2. 页面结构（`lib/ui/live/live_view.dart`）

| 区块 | 实现 | 说明 |
| --- | --- | --- |
| 数据来源 | `subscriptionProvider` 的 `lives.first` → `repository.loadLive` | 订阅里没写 `lives` 时给「还没有直播源」空态 |
| 分组 | 横向 `ChoiceChip`，文案 `名称 频道数` | 空分组名显示「未分组」 |
| 过滤 | `TextField`（hint「过滤频道名」） | 本地过滤，不发请求 |
| 频道 | `GridView` + `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 168, mainAxisExtent: 56)` | 副标题显示「单路地址 / 多路地址」 |
| 底部让位 | `padding` 底部加 `context.bottomInset` | P11 浮条让位规则 |
| 点播 | `onPlay` 注入优先，否则 `PlayerView(siteKey: 'live', …)` | 测试用注入，真机走默认 |

可注入点：`LiveView({this.loader, this.onPlay})` —— 与 `site_runtime_view.dart` 的
`routeProbe/jsProbe/liveProbe` 同一套「测试不碰网络」写法。

## 3. 入口

`lib/ui/live/live_entry.dart` 的 `LiveEntry` 挂在 `lib/ui/mine/mine_view.dart` 的
`const WatchlistEntry()` 之后。单独成文件的原因与 `data_hub_entry.dart` 相同：`mine_view.dart`
有「源码不得残留中文字面量」的守卫。

## 4. 测试

`test/p4_live_view_test.dart`（5 passed，`MaterialApp` 必须显式给
`localizationsDelegates: GlobalMaterialLocalizations.delegates`）：

1. 分组渲染与切组；
2. 过滤：进入 `CCTV-2` 后只剩它 —— 断言必须
   `find.descendant(of: find.byType(GridView), matching: find.text('CCTV-2'))`，
   否则过滤框里的同一串字也会被 finder 命中（首跑即因为这个红）；
3. 清空过滤后恢复；
4. 点频道把 `group/channel/url` 交给回调；
5. 订阅没有直播源时给出可操作提示；
6. 解析不出频道时说明字节数与形态，不谎称有频道。

合计 `p4_live_parser(11) + p4_live_probe(5) + p4_live_view(5) = 21 passed`；
全量 **1481 passed / 18 failed**（与基线同集）；`flutter analyze lib` 0 error。

## 5. 真机验证（APK 2273，SM-W9025 内屏 1856×2160 / 420dpi）

- 我的 → 直播行（`追剧` 与 `偏好` 之间）→ `LIVE page load groups=6 channels=188 format=m3u`；
- 页面：分组 chips `央视频道 45 / 卫视频道 28 / 晴彩频道 8 / 咪视界 80 / 历年春晚 16 / 轮播 11`，
  过滤框，频道网格（`CCTV1 / CCTV2 / CCTV4亚洲 / CCTV5+ …`）；
- 点 `CCTV1` → 播放页出现真实画面（左上角 CCTV1 台标），标题 `CCTV1`，副标题 `CCTV1 · 央视频道`；
- 日志：`SOURCE_03_C media.direct kind=hls host=173.208.212.130 len=-1 hdr=0 proxy=on range=unknown exp=none refresh=panAuthorization why=hls-rewrite`，
  随后 `SOURCE_03_D proxy.state stage=enter ready=true`。

APK 2273：`40,051,448 B` / `SHA256 D8F6B5CA830958636D005BCF78C7BC9C4E393519A78B65329D93FB2194AAE55A`。

## 6. 第一版真机暴露的真问题：直播把「继续观看」占满了

第一版（APK 2273）播完 CCTV1 回到「我的」，顶部出现一张
`CCTV1 · 还剩 1 分钟` 的续播卡，观看记录里也多了一条 —— 直播没有「续播」语义，
被写进 VOD 历史纯属副作用。

修法（APK 2274）：`PlayerView` 增 `this.isLive = false` + `final bool isLive;`，
`onPositionChanged` 里把 `savePosition` 与 `watchHistoryProvider.upsert`
一起放进 `if (!widget.isLive) { … }`；`LiveView` 推播放器时传 `isLive: true`。

真机复验（先「记录 → 清空」把历史清成 `还没有观看记录`）：

- 播 CCTV1（`LIVE play group=央视频道 channel=CCTV1 urls=1`）与 CCTV15
  （`… channel=CCTV15 urls=1`）各十几秒；
- 回「记录」：仍是 `还没有观看记录 / 看过的片子会自动出现在这里`；
- 回「我的」顶部：没有续播卡。

证据：`p4_21_live_play_log_2274.txt`、`p4_22_history_empty_after_live_2274.png`、
`p4_23_mine_top_no_continue_after_live_2274.png`。

## 7. 结论

| 项 | 结论 |
| --- | --- |
| 频道清单真实可点（188 个 / 6 个分组） | PASS |
| 点频道能起播（直链走既有 HLS 代理） | PASS |
| 分组切换 / 过滤 | PASS（单测覆盖，真机点过 CCTV1） |
| 多路地址频道（一个频道多条线路） | PARTIAL（测试里有，真机样本全是单路） |
| 台标 / 节目单展示 | NOT TESTED（解析层已带 `logo/epg`，页面未渲染） |
| 回看（catchup）/ DRM | NOT TESTED（上游策略字段未移植） |
