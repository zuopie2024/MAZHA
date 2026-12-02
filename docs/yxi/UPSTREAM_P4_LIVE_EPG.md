# P4 直播节目单（XMLTV / gzip）：解析、接线与真机结论

真机订阅的 M3U 头行里带着节目单地址：

```
#EXTM3U x-tvg-url="https://gitee.com/taksssss/tv/raw/main/epg/112114.xml.gz"
```

上一片只把它读进 `LivePlaylist.epg`，界面上没有任何体现。这一片把节目单真正解析出来。

## 1. `lib/catvod/live/epg_parser.dart`

| 符号 | 说明 |
| --- | --- |
| `EpgProgramme{channelId,title,start,stop}` | 一条节目；`contains(at)` 左闭右开（与字幕 cue 同口径） |
| `EpgTable{displayNames, byChannel}` | `channelCount` / `programmeCount` / `programmeAt` / `nextAfter` / `channelIdByName` / `isEmpty` |
| `parseXmltv(String)` | 正则按 `<channel>` / `<programme>` 拆；缺 `stop`、空标题、`stop < start` 的条目直接丢 |
| `parseXmltvTime(String)` | `20261201190000 +0800` → 本机时区的 `DateTime`（带偏移就换算）；不认的写法返回 `null` |
| `looksLikeGzip(bytes)` | 按魔数 `1F 8B` 判断，不看扩展名 |
| `epgFromBytes(bytes)` | gzip 就解压，否则按 UTF-8；解不开返回 `emptyEpg`，不抛 |

实测数据规模（PC 侧同一地址）：gzip 215,666 B → XML 2,544,443 B / 520 频道 / 18,528 条。
2.5 MB 用正则线性扫，比建 DOM 省内存也省依赖。

## 2. 仓库与页面接线

- `CatVodRepository.loadEpg(String url)`：走既有 `_getBytes`（带一次重试 + okhttp UA），
  解析后打一条 `SOURCE_03_C live.epg url=… bytes=… gz=… channels=… programmes=…`；
  取不到只记 `failed=…` 并返回空表 —— 节目单是锦上添花，不能把直播页拖挂。
- `LiveView({loader, epgLoader, onPlay})`：`_start()` 拿到频道后，若 `playlist.epg` 非空，
  `unawaited(_loadEpg(url))` 单独拉，频道先出来、节目名后补。
- 频道 → 节目单 id 的匹配顺序：`tvg-id` → `tvg-name`/频道名 → `EpgTable.channelIdByName`，都不中就 `null`。
- 副标题：命中当前节目就显示节目名，否则维持原来的「单路地址 / N 路地址」。
- 网格上方加一行状态（只在节目单非空时出现）：
  - 有当前节目：`节目单已加载：519 台 / 18238 条`
  - 没有任何频道落在当前时段：`节目单已加载（519 台），但这份数据不含当前时段`

这一行是刻意的：**加载成功与「有节目在播」是两件事**，界面上分开说，不拿过期数据冒充正在播出。

## 3. 测试

`test/p4_epg_parser_test.dart`（11 passed）：频道名与节目解析、坏条目跳过、按开始时间排序、
`programmeAt` 左闭右开与空档返回 null、`nextAfter`、`channelIdByName`、空文本、时区换算、
不认的写法返回 null、gzip 自动解压、裸 XML、非 XML/坏 gzip 返回空表。

`test/p4_live_epg_test.dart`（4 passed）：有节目单时副标题显示当前节目名且不出现地址形态；
节目单对不上时老实显示地址形态、不编节目名；没有 `x-tvg-url` 时一次都不请求；
`tvg-id` 对不上时按台名兜底。

合计 P4 直播相关 `p4_live_parser(11) + p4_live_probe(5) + p4_live_view(5) + p4_live_epg(4) + p4_epg_parser(11) = 36 passed`。

## 4. 真机（APK 2277，SM-W9025 内屏 1856×2160 / 420dpi）

日志：

```
LIVE page load groups=6 channels=188 format=m3u
SOURCE_03_C live.epg url=https://gitee.com/taksssss/tv/raw/main/epg/112114.xml.gz bytes=215666 gz=1 channels=519 programmes=18238
```

界面：「节目单已加载（519 台），但这份数据不含当前时段」，频道瓦片仍是「单路地址」。

原因不在解析：这份节目单里所有 `start` 只有 `20261201` 一天，而设备时间是 2026-12-02 12:45，
当前时段确实没有任何节目。**按设计如实显示**，没有把前一天 19:00 的《新闻联播》硬贴到今天的频道上。

## 5. 结论

| 项 | 结论 |
| --- | --- |
| XMLTV 解析（含 gzip、时区） | PASS（11 条单测，含真机同源数据规模） |
| 直播页节目单加载与状态提示 | PASS（真机日志 + 截图） |
| 当前节目名显示在频道瓦片上 | PARTIAL（单测覆盖；真机样本的节目单过期，没有当刻节目可显示） |
| EPG 无数据/坏数据时不崩、不造假 | PASS（`emptyEpg` + 如实提示） |
| 节目单自动刷新（换天后重拉） | NOT TESTED（进页面拉一次，未做定时刷新） |
